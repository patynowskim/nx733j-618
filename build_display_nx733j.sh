#!/bin/bash
# build_display_nx733j.sh: Build NX733J's 6.6 display-drivers (with zte_disp + nubiadp) on 6.18.
set -e
OP13=/home/mp/kernel-work/ref/op13-palazik-618
ZTE_DISP=/home/mp/kernel-work/zte-src/src/vendor/qcom/opensource/display-drivers
NX=/home/mp/kernel-work/nx733j-618
B=$NX/work/display
D=$B/display-drivers
LOG=$NX/out/logs
OUTM=$NX/out/mods
TP=$OP13/src/vendor/qcom/opensource

export PATH=/home/mp/kernel-work/bin:$PATH
. "$OP13/scripts/env.sh"

rm -rf "$B" && mkdir -p "$B" "$LOG" "$OUTM"
cp -a "$ZTE_DISP" "$D"
find "$D" -type f \( -name '*.c' -o -name '*.h' \) -exec sed -i 's/\r$//' {} +
python3 -I "$OP13/scripts/vendor_fix618.py" "$D" > "$LOG/msm_drm.fix.log" 2>&1 || true
python3 -I "$REF/k618_fix618.py" "$D" >> "$LOG/msm_drm.fix.log" 2>&1 || true
python3 -I "$OP13/scripts/tp_fix.py" "$REF" "$B" >> "$LOG/msm_drm.fix.log" 2>&1 || true
python3 -I "$NX/disp_nx733j_fix.py" "$D" >> "$LOG/msm_drm.fix.log" 2>&1

for r in "$TP"/*; do
    [ "$(basename "$r")" = display-drivers ] || ln -sfn "$r" "$B/$(basename "$r")"
done

MMINC="$TP/synx-kernel/msm/synx $TP/synx-kernel/include $TP/synx-kernel/include/uapi
       $TP/synx-kernel/include/uapi/synx/media $TP/mm-drivers/hw_fence/include
       $TP/mm-drivers/hfi_core/inc $TP/mm-drivers/msm_ext_display/include
       $TP/mm-drivers/sync_fence/include $TP/securemsm-kernel/hdcp
       $TP/securemsm-kernel $TP/securemsm-kernel/include $TP/securemsm-kernel/include/linux
       $TP/dsp-kernel/include"
EI=; for i in $MMINC; do EI="$EI -I$i"; done
TPCONF=$OP13/out/tp-autoconf.h
SYMS="$S/Module.symvers $(ls "$OP13"/out/tp-log/*.symvers 2>/dev/null | grep -v '/display\.symvers$' | tr '\n' ' ')"

set +e
"${KMAKE[@]}" M="$D" modules -j"$J" KERNEL_SRC="$C" KERNEL_ROOT="$C" \
    CONFIG_ARCH_SUN=y KBUILD_EXTRA_SYMBOLS="$SYMS" \
    NOSTDINC_FLAGS="-nostdinc -I$S/include -I$S/include/uapi$EI" \
    KCFLAGS="-Wno-error -include $TPCONF" DISPLAY_ROOT="$D" CONFIG_DRM_MSM=m > "$LOG/msm_drm.log" 2>&1
rc=$?
set -e

if [ $rc -ne 0 ] || [ ! -f "$D/msm/msm_drm.ko" ]; then
    echo "[FAIL] nx733j msm_drm (rc=$rc)"
    grep -E ': (fatal )?error: |^ERROR: modpost|No rule to make target' "$LOG/msm_drm.log" | sed -E "s|$D/||g" | head -25 || tail -20 "$LOG/msm_drm.log"
    exit 1
fi
cp -f "$D/msm/msm_drm.ko" "$OUTM/msm_drm.ko"
echo "[ OK ] nx733j msm_drm.ko ($(stat -c %s "$OUTM/msm_drm.ko") bytes)"
