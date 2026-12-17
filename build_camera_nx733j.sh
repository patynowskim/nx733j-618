#!/bin/bash
# build_camera_nx733j.sh: Build NX733J's 6.6 camera-kernel (with zte_io + cam_adj_aperture) on 6.18.
set -e
OP13=/home/mp/kernel-work/ref/op13-palazik-618
ZTE_CAM=/home/mp/kernel-work/zte-src/src/vendor/qcom/opensource/camera-kernel
NX=/home/mp/kernel-work/nx733j-618
B=$NX/work/camera
D=$B/camera-kernel
LOG=$NX/out/logs
OUTM=$NX/out/mods
TP=$OP13/src/vendor/qcom/opensource

export PATH=/home/mp/kernel-work/bin:$PATH
. "$OP13/scripts/env.sh"

rm -rf "$B" && mkdir -p "$B" "$LOG" "$OUTM"
cp -a "$ZTE_CAM" "$D"
python3 -I "$OP13/scripts/tp_fix.py" "$REF" "$B" > "$LOG/camera.fix.log" 2>&1 || true
# cam_isp_context.{c,h} hit a half-matched Xiaomi k618_early_rup edit; restore vanilla ZTE copy before generic sweeps
cp -af "$ZTE_CAM/drivers/cam_isp/cam_isp_context.c" "$D/drivers/cam_isp/cam_isp_context.c"
cp -af "$ZTE_CAM/drivers/cam_isp/cam_isp_context.h" "$D/drivers/cam_isp/cam_isp_context.h"
find "$D" -type f \( -name '*.c' -o -name '*.h' \) -exec sed -i 's/\r$//' {} +
python3 -I "$OP13/scripts/vendor_fix618.py" "$D" >> "$LOG/camera.fix.log" 2>&1 || true
python3 -I "$REF/k618_fix618.py" "$D" >> "$LOG/camera.fix.log" 2>&1 || true

for r in "$TP"/*; do
    [ "$(basename "$r")" = camera-kernel ] || ln -sfn "$r" "$B/$(basename "$r")"
done

cat > "$B/cam-autoconf.h" << 'EOF'
#include "/home/mp/kernel-work/ref/op13-palazik-618/out/tp-autoconf.h"
#define CAMERA_COMPILE_TIME "nx733j"
#define CAMERA_COMPILE_BY "nx733j"
#define CAMERA_COMPILE_HOST "nx733j"
#define CONFIG_SPECTRA_ISP 1
#define CONFIG_SPECTRA_ICP 1
#define CONFIG_SPECTRA_JPEG 1
#define CONFIG_SPECTRA_SENSOR 1
#define CONFIG_SPECTRA_USE_CLK_CRM_API 1
#define CONFIG_SPECTRA_USE_RPMH_DRV_API 1
#define CONFIG_SPECTRA_LLCC_STALING 1
#define CONFIG_TARGET_SYNX_ENABLE 1
#define CONFIG_MSM_MMRM 1
#define CONFIG_INTERCONNECT_QCOM 1
#define CONFIG_DYNAMIC_FD_PORT_CONFIG 1
#define CONFIG_SPECTRA_SECURE_DYN_PORT_CFG 1
#define CONFIG_SPECTRA_SECURE_CAMNOC_REG_UPDATE 1
EOF

SYMS="$S/Module.symvers $(ls "$OP13"/out/tp-log/*.symvers 2>/dev/null | grep -v '/camera\.symvers$' | tr '\n' ' ') \
$(find "$OP13/out/vendor" "$OP13/out/soc-late" -name Module.symvers 2>/dev/null | grep -v '/camera/' | tr '\n' ' ')"

# Add vi530x ToF sensor objects (included in camera_modules.bzl, missing from legacy Kbuild)
grep -q 'vi530x_module.o' "$D/Kbuild" || cat >> "$D/Kbuild" << 'EOF'
camera-y += vi530x/vi530x_api.o vi530x/vi530x_firmware.o vi530x/vi530x_module.o vi530x/vi530x_platform.o
EOF

EI="-I$D/drivers/cam_sensor_module/zte_io -I$D/drivers/cam_sensor_module/cam_adj_aperture -I$D/vi530x \
    -I$B/synx-kernel/include/uapi/synx -I$B/synx-kernel/include/uapi/synx/media -I$B/synx-kernel/msm/synx \
    -I$B/securemsm-kernel -I$B/securemsm-kernel/include -I$B/securemsm-kernel/include/linux \
    -I$B/securemsm-kernel/include/uapi -I$B/securemsm-kernel/include/uapi/linux \
    -I$B/securemsm-kernel/linux -I$B/securemsm-kernel/smmu-proxy \
    -I$B/mmrm-driver/include"

set +e
"${KMAKE[@]}" M="$D" modules -j"$J" KERNEL_SRC="$C" KERNEL_ROOT="$C" \
    CAMERA_KERNEL_ROOT="$D" TARGET_SYNX_ENABLE=y \
    CONFIG_SPECTRA_ISP=y CONFIG_SPECTRA_ICP=y CONFIG_SPECTRA_JPEG=y CONFIG_SPECTRA_SENSOR=y \
    CONFIG_ARCH_SUN=y KBUILD_EXTRA_SYMBOLS="$SYMS" \
    NOSTDINC_FLAGS="-nostdinc -I$S/include -I$S/include/uapi $EI" \
    KCFLAGS="-Wno-error -include $B/cam-autoconf.h" > "$LOG/camera.log" 2>&1
rc=$?
set -e

if [ $rc -ne 0 ] || [ ! -f "$D/camera.ko" ]; then
    echo "[FAIL] nx733j camera (rc=$rc)"
    grep -E ': (fatal )?error: |^ERROR: modpost|No rule to make target' "$LOG/camera.log" | sed -E "s|$D/||g" | head -25 || tail -20 "$LOG/camera.log"
    exit 1
fi
cp -f "$D/camera.ko" "$OUTM/camera.ko"
echo "[ OK ] nx733j camera.ko ($(stat -c %s "$OUTM/camera.ko") bytes)"
