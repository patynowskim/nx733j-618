#!/bin/bash
# build_nx733j_mods.sh: Build NX733J-unique modules from zte-src (6.6) against op13-palazik-618 (6.18).
# Keeps both op13-palazik-618 and zte-src untouched; copies module sources into /home/mp/kernel-work/nx733j-618/work/.
set -e
OP13=/home/mp/kernel-work/ref/op13-palazik-618
ZTE=/home/mp/kernel-work/zte-src/src/kernel_platform/msm-kernel
AUDIO_SRC=/home/mp/kernel-work/zte-src/src/vendor/qcom/opensource/audio-kernel
NX=/home/mp/kernel-work/nx733j-618
W=$NX/work
OUTM=$NX/out/mods
LOG=$NX/out/logs
PATCHES=$NX/patches

export PATH=/home/mp/kernel-work/bin:$PATH
. "$OP13/scripts/env.sh"

[ -f "$O/Module.symvers" ] && [ -f "$S/Module.symvers" ] || { echo "Missing OP13 out/gki or src/soc Module.symvers"; exit 1; }

ONLY="${1:-}"
[ -z "$ONLY" ] && rm -rf "$W" "$OUTM" "$LOG"
mkdir -p "$W/inc/vendor" "$W/src" "$OUTM" "$LOG" "$PATCHES"

# Combined autoconf: OP13 SoC autoconf + NX733J lotus/sun board flags (without ZLOG telemetry).
CONF=$W/nx733j-autoconf.h
soc_autoconf "$CONF"
cat >> "$CONF" << 'EOF'
#define CONFIG_ZTE_BOOT_CODE 1
#define CONFIG_VENDOR_SOC_QCOM_SRC 1
#define CONFIG_VENDOR_IMEM_INFO_MODULE 1
#define CONFIG_VENDOR_KERNEL_MODULE_PARAM_MODULE 1
#define CONFIG_POWER_VENDOR_COMMON 1
#define CONFIG_VENDOR_ZTE_MISC_MODULE 1
#define CONFIG_VENDOR_CHARGER_POLICY_SERVICE_MODULE 1
#define CONFIG_ZTE_POWER_SUPPLY_MODULE 1
#define CONFIG_VENDOR_PMLOG_MODULE 1
#define CONFIG_VENDOR_PMLOG_PLATFORM 8550
#define CONFIG_VENDOR_ZLOG_RESET_REASON_MODULE 1
#define CONFIG_VENDOR_RAMDISK_ZLOG_REASON_MODULE 1
#define CONFIG_VENDOR_STATS_INFO_MODULE 1
#define CONFIG_NUBIA_SENSORS_SENS_EN_MODULE 1
#define CONFIG_VENDOR_ZTE_IFAS_INNER_MODULE 1
#define CONFIG_ZTE_RPCOM_MODULE 1
#define CONFIG_ZTE_IR_MODULE 1
#define CONFIG_AWINIC_HAPTIC_HV_MODULE 1
#define CONFIG_NFC_ST54J 1
#define CONFIG_NFC_ST54J_ESE_MODULE 1
#define CONFIG_SND_SMARTPA_AW882XX 1
#define CONFIG_TOUCHSCREEN_BOARD_NAME "lotus"
#define CONFIG_TOUCHSCREEN_GOODIX_BRL_THP 1
#define CONFIG_TOUCHSCREEN_DRM_PANEL_NOTIFIER 1
#define CONFIG_TOUCHSCREEN_UFP_MAC 1
#define CONFIG_DRM 1
#define CONFIG_DRM_PANEL 1
EOF

# Stage vendor + audio + soc includes cleanly
rm -rf "$W/inc/vendor" "$W/inc/audio" "$W/inc/soc_qcom"
mkdir -p "$W/inc/vendor"
cp -a "$ZTE/include/vendor/." "$W/inc/vendor/"
ln -sfn "$AUDIO_SRC/include" "$W/inc/audio"
# Also symlink soc/qcom/panel_event_notifier.h / qti_power_supply.h if needed from op13 src/soc
mkdir -p "$W/inc/linux/power"
[ -f "$ZTE/include/linux/power/qti_battery_charger.h" ] && ln -sfn "$ZTE/include/linux/power/qti_battery_charger.h" "$W/inc/linux/power/qti_battery_charger.h" || true

# Base symvers: SoC + vendormods (NEVER pass $O/Module.symvers; kbuild reads vmlinux symvers automatically!)
SYMS="$S/Module.symvers"
if [ -d "$OP13/out/vendor" ]; then
    for sv in $(find "$OP13/out/vendor" -name 'Module.symvers' 2>/dev/null); do
        SYMS="$SYMS $sv"
    done
fi
for sv in $(find "$W/src" -name 'Module.symvers' 2>/dev/null); do
    SYMS="$SYMS $sv"
done

# Module table: name | kind(dir/file) | src_path | objs | extra_cflags | deps
MODS=(
    "kmparam|dir|$ZTE/drivers/vendor/soc/qcom/kmparam|kmparam.o||"
    "zte_imem_info|dir|$ZTE/drivers/vendor/soc/qcom/imem_info|zte_imem_info.o||"
    "zte_ramdisk_reboot|file|$ZTE/drivers/soc/qcom/zte_ramdisk_reboot.c|zte_ramdisk_reboot.o||"
    "zte_stats_info|dir|$ZTE/drivers/vendor/soc/qcom/stats_info|zte_stats_info.o||"
    "ifas_inner|dir|$ZTE/drivers/vendor/soc/qcom/ifas_inner|ifas_inner_main.o||"
    "zte_rpcom|dir|$ZTE/drivers/vendor/soc/qcom/zte_rpcom|zte_rpcom.o||"
    "pm_debug|dir|$ZTE/drivers/vendor/soc/qcom/pmlog|pm_debugging.o pm_subsystems_sleep.o|-DCONFIG_VENDOR_PMLOG_PLATFORM=8550|"
    "zte_power_supply|dir|$ZTE/drivers/vendor/common/power/zte_supply|zte_power_supply_core.o zte_power_supply_sysfs.o||"
    "zte_misc|dir|$ZTE/drivers/vendor/common/power/misc|zte_misc.o||"
    "charger_policy_service|dir|$ZTE/drivers/vendor/common/power/charger_policy|charger_policy_service.o||zte_power_supply zte_misc"
    "zte_reboot_ext|file|$ZTE/drivers/remoteproc/zte_reboot_ext.c|zte_reboot_ext.o||"
    "zte_ir|file|$ZTE/drivers/media/rc/zte_ir.c|zte_ir.o||"
    "zte_sensor|dir|$ZTE/drivers/nubia/sensors_sensitivity|sensors_sensitivity.o||"
    "zte_fingerprint|dir|$ZTE/drivers/input/fingerprint/goodix|gf_spi.o platform.o netlink.o|-I$ZTE/drivers/vendor/common/zlog/zlog_common|"
    "aw9620x|dir|$ZTE/drivers/vendor/common/aw96205|aw9620x.o||"
    "st54jnfc|dir|$ZTE/drivers/nfc/st54j|st21nfc.o||"
    "st54jese|dir|$ZTE/drivers/nfc/st54j|st54spi.o||"
    "haptic|dir|$ZTE/drivers/misc/haptic_hv|aw869x.o aw869xx.o aw8671x.o aw8692x.o haptic_hv.o||"
    "smartpa_stat_dlkm|dir|$AUDIO_SRC/dsp/sound|smartpa_stat.o|-I$AUDIO_SRC/include -I$AUDIO_SRC/include/uapi/audio|"
    "aw882xx_dlkm|dir|$AUDIO_SRC/dsp/aw882xx|aw882xx.o aw882xx_bin_parse.o aw882xx_calib.o aw882xx_device.o aw882xx_dsp.o aw882xx_init.o aw882xx_monitor.o aw882xx_spin.o|-I$AUDIO_SRC/include -I$AUDIO_SRC/include/uapi/audio|"
    "zte_tpd|dir|$ZTE/drivers/vendor/common/touchscreen_v2|ztp_core.o ztp_report_algo.o ztp_state_change.o ztp_ufp.o goodix_berlin_driver_THP/goodix_thp.o goodix_berlin_driver_THP/goodix_thp_spi.o goodix_berlin_driver_THP/goodix_common_interface.o|-I$ZTE/drivers/vendor/common/zlog/zlog_common -I$W/src/zte_tpd -I$W/src/zte_tpd/goodix_berlin_driver_THP|"
    "qti_battery_charger|file|$ZTE/drivers/power/supply/qti_battery_charger.c|qti_battery_charger.o|-I$S/drivers/power/supply|zte_power_supply zte_misc"
)

ok=0; bad=0
for entry in "${MODS[@]}"; do
    IFS='|' read -r name kind src_path objs defs deps <<< "$entry"
    [ -n "$ONLY" ] && [ "$ONLY" != "$name" ] && continue

    D="$W/src/$name"
    rm -rf "$D" && mkdir -p "$D"
    if [ "$kind" = "dir" ]; then
        cp -a "$src_path/." "$D/"
    else
        cp -a "$src_path" "$D/"
    fi

    # Normalize CRLF line endings so regex fixers match cleanly
    find "$D" -type f \( -name '*.c' -o -name '*.h' \) -exec sed -i 's/\r$//' {} +

    # Apply generic 6.6 -> 6.18 fixup sweeps from OP13 + NX733J per-module 6.18 fixes
    python3 -I "$OP13/scripts/vendor_fix618.py" "$D" > "$LOG/$name.fix.log" 2>&1 || true
    python3 -I "$REF/k618_fix618.py" "$D" >> "$LOG/$name.fix.log" 2>&1 || true
    python3 -I "$NX/nx733j_fix618.py" "$name" "$D" "$W/inc" >> "$LOG/$name.fix.log" 2>&1 || true

    # Apply per-module patch if exists
    if [ -f "$PATCHES/$name.patch" ]; then
        patch -d "$D" -p1 < "$PATCHES/$name.patch" >> "$LOG/$name.fix.log" 2>&1
    fi

    # Clean old build artifacts/Makefiles so our Kbuild rules cleanly
    rm -f "$D/Makefile" "$D/Kbuild"

    {
        echo "obj-m += $name.o"
        if [ "$objs" != "$name.o" ]; then
            echo "$name-y := $objs"
        fi
        echo "ccflags-y := -I\$(src) $defs"
    } > "$D/Kbuild"

    set +e
    "${KMAKE[@]}" M="$D" modules -j"$J" KBUILD_EXTRA_SYMBOLS="$SYMS" \
        NOSTDINC_FLAGS="-nostdinc -I$W/inc -I$S/include" \
        KCFLAGS="-Wno-error -include $CONF" > "$LOG/$name.log" 2>&1
    rc=$?
    set -e

    if [ $rc -ne 0 ] || [ ! -f "$D/$name.ko" ]; then
        echo "[FAIL] $name (rc=$rc)"
        grep -E ': (fatal )?error: |^ERROR: modpost|WARNING: modpost: .*undefined' "$LOG/$name.log" | sed -E "s|$D/||g" | head -8 || tail -10 "$LOG/$name.log"
        bad=$((bad + 1))
    else
        echo "[ OK ] $name ($(stat -c %s "$D/$name.ko") bytes)"
        ok=$((ok + 1))
        [ -f "$D/Module.symvers" ] && SYMS="$SYMS $D/Module.symvers"
        cp -f "$D/$name.ko" "$OUTM/"
    fi
done

echo "=== SUMMARY: ok=$ok bad=$bad ==="
[ "$bad" -eq 0 ]
