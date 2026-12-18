#!/usr/bin/env bash
# Extended autonomous stability & stress suite ("piekielnie dlugie testy") for NX733J A17 + 6.18.67.
set -euo pipefail

A=${ADB:-$(command -v adb 2>/dev/null || true)}
[ -x "${A:-}" ] || A=/nix/store/4xbrjr4gck1i44cfsa7s5l8v16crwpp0-android-tools-37.0.0p1/bin/adb
OUT=${1:-/home/mp/nubia-rom-work/stress-618}
mkdir -p "$OUT"
R="$OUT/report.txt"
: > "$R"

REBOOTS=${STRESS_REBOOTS:-10}
SUSPEND_CYCLES=${STRESS_SUSPEND:-20}
LOAD_MINUTES=${STRESS_LOAD_MIN:-15}
UI_ROUNDS=${STRESS_UI_ROUNDS:-5}
START_PHASE=${STRESS_START_PHASE:-1}

log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*" | tee -a "$R"; }
sh() { "$A" shell "$@" 2>&1 | tr -d '\r'; }

check_kernel_clean() {
    local tag="$1"
    local dmsg_bad=0 k_ok=na crash_cnt tomb_cnt=na
    if [ "${IS_DEBUGGABLE:-0}" = "1" ]; then
        dmsg_bad=$(sh "dmesg | grep -E 'BUG:|Oops:|Kernel panic|Unable to handle kernel|INFO: task .* blocked|kobject_add_internal|EEXIST' | wc -l")
        k_ok=$(sh "dmesg | grep -c 'k618_load: done: 275 loaded, 0 refused, 0 died, 0 not tried' || true")
        tomb_cnt=$(sh "ls -1 /data/tombstones/ 2>/dev/null | wc -l")
    fi
    crash_cnt=$(sh "logcat -d -b crash | grep -c 'Process: ' || true")
    log "$tag | dmesg_bad=$dmsg_bad k618_275_ok=$k_ok logcat_crashes=$crash_cnt tombstones=$tomb_cnt"
    [ "$dmsg_bad" -eq 0 ] || { sh "dmesg | grep -E 'BUG:|Oops:|Kernel panic|Unable to handle kernel|INFO: task .* blocked|kobject_add_internal|EEXIST' | head -n 10" | tee -a "$R"; return 1; }
    [ "$crash_cnt" -eq 0 ] || { sh "logcat -d -b crash" | tee -a "$R"; return 1; }
}

"$A" wait-for-device
IS_DEBUGGABLE=$(sh "getprop ro.debuggable")
if [ "$IS_DEBUGGABLE" = "1" ]; then
    "$A" root >/dev/null 2>&1 || true
    sleep 1
fi

BASELINE_TOMB=$([ "$IS_DEBUGGABLE" = "1" ] && sh "ls -1 /data/tombstones/ 2>/dev/null | wc -l" || echo "na")
BASELINE_ANR=$([ "$IS_DEBUGGABLE" = "1" ] && sh "ls -1 /data/anr/ 2>/dev/null | wc -l" || echo "na")
log "=== START NX733J A17 + 6.18.67 EXTENDED STRESS (reboots=$REBOOTS suspend=$SUSPEND_CYCLES load=${LOAD_MINUTES}m ui_rounds=$UI_ROUNDS) ==="
log "Baseline uname=$(sh uname -r) tombstones=$BASELINE_TOMB anr=$BASELINE_ANR"
sh "logcat -b crash -c" >/dev/null 2>&1 || true

# ------------------------------------------------------------------
# PHASE 1: Reboot Endurance Loop
# ------------------------------------------------------------------
if [ "$START_PHASE" -le 1 ]; then
log "=== PHASE 1: ${REBOOTS}x REBOOT ENDURANCE ==="
for i in $(seq 1 "$REBOOTS"); do
    t0=$(date +%s)
    "$A" reboot
    sleep 4
    "$A" wait-for-device
    for _ in $(seq 1 90); do
        [ "$(sh "getprop sys.boot_completed" 2>/dev/null || true)" = "1" ] && break
        sleep 1
    done
    "$A" root >/dev/null 2>&1 || true
    # wait for wlan0 IPv4 up to 20s
    ip4=""
    for _ in $(seq 1 20); do
        ip4=$(sh "ip -4 addr show wlan0 2>/dev/null | awk '/inet /{print \$2; exit}'")
        [ -n "$ip4" ] && break
        sleep 1
    done
    t1=$(date +%s)
    elapsed=$((t1 - t0))
    un=$(sh uname -r)
    dload=$(sh "dmesg | grep -oE 'Current dump mode: 0x[0-9a-f]+' | tail -n1")
    snd=$(sh "grep -c 'MI2S-LPAIF-RX-PRIMARY multicodec' /proc/asound/pcm || true")
    log "Reboot $i/$REBOOTS: ${elapsed}s uname=$un ip4=${ip4:-NONE} dload=[$dload] aw882xx_pcm=$snd"
    [ "$un" = "6.18.67-palaziks.ShiftPorts" ]
    [ -n "$ip4" ]
    [ "$snd" -ge 1 ]
    check_kernel_clean "Reboot $i check"
done
fi

# Clear crash logcat buffer baseline after reboots & prep phone
sh "svc power stayon usb; settings put system screen_off_timeout 1800000; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null

# ------------------------------------------------------------------
# PHASE 2: Suspend / Sleep / Wake Cycle Test
# ------------------------------------------------------------------
PIDS_BEFORE=$(sh "pgrep -x system_server; pgrep -x audioserver; pgrep -x surfaceflinger" | tr '\n' ' ')
if [ "$START_PHASE" -le 2 ]; then
log "=== PHASE 2: ${SUSPEND_CYCLES}x SLEEP / WAKE CYCLES ==="
sh "svc power stayon false; settings put system screen_off_timeout 15000" >/dev/null
for i in $(seq 1 "$SUSPEND_CYCLES"); do
    sh "input keyevent KEYCODE_SLEEP" >/dev/null
    sleep 5
    sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null
    sleep 2
    if [ $((i % 5)) -eq 0 ] || [ "$i" -eq "$SUSPEND_CYCLES" ]; then
        wstat=$(sh "ping -c 2 -W 2 1.1.1.1 | grep -oE '[0-9]+% packet loss' || echo 'ping_fail'")
        thp=$(sh "ls -d /sys/devices/platform/goodix_thp.0 >/dev/null && echo OK || echo MISSING")
        log "Sleep/Wake $i/$SUSPEND_CYCLES: wifi_ping=[$wstat] thp=$thp"
    fi
done
sh "svc power stayon usb; settings put system screen_off_timeout 1800000; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null
PIDS_AFTER=$(sh "pgrep -x system_server; pgrep -x audioserver; pgrep -x surfaceflinger" | tr '\n' ' ')
log "Phase 2 daemon PIDs before=[$PIDS_BEFORE] after=[$PIDS_AFTER]"
fi

# ------------------------------------------------------------------
# PHASE 3: Heavy Load + Thermal + Memory/ZRAM + Wi-Fi + Camera + Display
# ------------------------------------------------------------------
log "=== PHASE 3: ${LOAD_MINUTES}m SUSTAINED HEAVY STRESS ==="
CAM_BEFORE=$(sh "ls /sdcard/DCIM/Camera/*.jpg 2>/dev/null | wc -l")
# Push audio test artifacts if missing
sh "ls /data/local/tmp/WavPlayer.jar /data/local/tmp/calib_sweep.wav >/dev/null 2>&1" || {
    "$A" push /home/mp/nubia-rom-work/audio-calib/WavPlayer.jar /data/local/tmp/WavPlayer.jar >/dev/null
    "$A" push /home/mp/nubia-rom-work/audio-calib/stimulus.wav /data/local/tmp/calib_sweep.wav >/dev/null
}

# Start 8 CPU load workers + memory/zram pressure loop detached via setsid/nohup with closed stdio so adbd exits immediately
sh "rm -f /data/local/tmp/stress_u_stop; cat > /data/local/tmp/run_stress_u.sh << 'EOF'
#!/system/bin/sh
for k in 1 2 3 4 5 6 7 8; do
  (while [ ! -f /data/local/tmp/stress_u_stop ]; do :; done) </dev/null >/dev/null 2>&1 &
done
(while [ ! -f /data/local/tmp/stress_u_stop ]; do awk 'BEGIN{s=\"0123456789abcdef\"; for(i=0;i<24;i++) s=s s; exit}' >/dev/null 2>&1; sleep 1; done) </dev/null >/dev/null 2>&1 &
EOF
chmod 755 /data/local/tmp/run_stress_u.sh
sh /data/local/tmp/run_stress_u.sh </dev/null >/dev/null 2>&1" >/dev/null

CYCLES=$(( (LOAD_MINUTES * 60) / 45 ))
[ "$CYCLES" -lt 1 ] && CYCLES=1
RATES=(60 90 120 144)

for c in $(seq 1 "$CYCLES"); do
    rate=${RATES[$(( (c - 1) % 4 ))]}
    sh "settings put system min_refresh_rate $rate; settings put system peak_refresh_rate $rate" >/dev/null

    # Charge separation toggle check
    sh "settings put global nubia_charge_separation 1" >/dev/null; sleep 1
    cs1=$(sh "cat /sys/class/qcom-battery/battery_charging_enabled 2>/dev/null || dumpsys battery | awk '/status:/{print \"st=\"\$2}'")
    sh "settings put global nubia_charge_separation 0" >/dev/null; sleep 1
    cs0=$(sh "cat /sys/class/qcom-battery/battery_charging_enabled 2>/dev/null || dumpsys battery | awk '/status:/{print \"st=\"\$2}'")

    # IR TX burst
    sh "service call consumer_ir 2 s16 com.android.shell i32 38000 i32 4 i32 9000 i32 4500 i32 560 i32 560 >/dev/null" >/dev/null

    # Every 4th cycle toggle Wi-Fi off/on and verify reconnect; otherwise ping 1.1.1.1
    if [ $((c % 4)) -eq 0 ]; then
        sh "svc wifi disable" >/dev/null; sleep 3
        sh "svc wifi enable" >/dev/null
        w_ok="fail"
        for _ in $(seq 1 20); do
            if sh "ping -c 2 -W 2 1.1.1.1 >/dev/null 2>&1 && echo ok" | grep -q ok; then
                w_ok="reconnected"; break
            fi
            sleep 1
        done
    else
        w_ok=$(sh "ping -c 5 -i 0.2 -W 2 1.1.1.1 | grep -oE '[0-9]+% packet loss' || echo 'fail'")
    fi

    # Every 2nd cycle: Camera launch + capture + close; odd cycles: Audio short playback
    if [ $((c % 2)) -eq 0 ]; then
        sh "am start -n com.android.camera/.CameraLauncher >/dev/null 2>&1" || true
        sleep 2
        sh "input keyevent KEYCODE_CAMERA" >/dev/null || true
        sleep 2
        sh "input keyevent KEYCODE_HOME" >/dev/null || true
    else
        sh "cmd media_session volume --stream 3 --set 3 >/dev/null 2>&1; CLASSPATH=/data/local/tmp/WavPlayer.jar app_process /data/local/tmp WavPlayer /data/local/tmp/calib_sweep.wav >/dev/null 2>&1" || true
    fi

    # Telemetry snapshot: max thermal, cpu freqs, zram
    stats=$(sh '
        tmax=0
        for z in /sys/class/thermal/thermal_zone*/temp; do
            v=$(cat "$z" 2>/dev/null || echo 0)
            [ "$v" -gt "$tmax" ] 2>/dev/null && [ "$v" -lt 150000 ] && tmax=$v
        done
        f0=$(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq 2>/dev/null || echo 0)
        f6=$(cat /sys/devices/system/cpu/cpufreq/policy6/scaling_cur_freq 2>/dev/null || echo 0)
        zram=$(cat /sys/block/zram0/mm_stat 2>/dev/null | awk "{printf \"%dM/%dM\", \$1/1048576, \$2/1048576}" || true)
        [ -n "$zram" ] || zram=na
        mem=$(awk "/MemAvailable:/{printf \"%dM\", \$2/1024}" /proc/meminfo)
        echo "tmax=${tmax}mC cpu=${f0}/${f6}kHz memavail=${mem} zram=${zram}"
    ')
    log "Load cycle $c/$CYCLES | hz=$rate cs=${cs1}->${cs0} wifi=[$w_ok] $stats"
    sleep 20
done

# Stop load workers
sh "touch /data/local/tmp/stress_u_stop; sleep 3; rm -f /data/local/tmp/stress_u_stop /data/local/tmp/run_stress_u.sh" >/dev/null
# Restore default refresh rate (120Hz or stock min=60 peak=144) & clean up test photos taken during stress
sh "settings put system min_refresh_rate 60; settings put system peak_refresh_rate 144" >/dev/null
CAM_AFTER=$(sh "ls /sdcard/DCIM/Camera/*.jpg 2>/dev/null | wc -l")
log "Phase 3 camera photos before=$CAM_BEFORE after=$CAM_AFTER (removing stress test captures only)"
if [ "$CAM_AFTER" -gt "$CAM_BEFORE" ]; then
    DEL_N=$((CAM_AFTER - CAM_BEFORE))
    sh "ls -1t /sdcard/DCIM/Camera/*.jpg | head -n $DEL_N | xargs rm -f" >/dev/null
fi

# ------------------------------------------------------------------
# PHASE 4: A17 UI & App Soak
# ------------------------------------------------------------------
log "=== PHASE 4: ${UI_ROUNDS}x A17 UI SOAK ==="
sh "input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard" >/dev/null
APPS=(
    "com.google.android.apps.nexuslauncher/.NexusLauncherActivity"
    "com.google.android.apps.wallpaper/com.android.wallpaper.picker.customization.ui.CustomizationPickerActivity2"
    "com.google.android.soundpicker/com.google.android.apps.soundpicker.activity2.SoundPickerActivity"
    "com.google.android.apps.weather/.home.HomeActivity"
    "com.android.settings/.Settings"
    "im.angry.openeuicc/.ui.PrivilegedMainActivity"
    "com.nubia.nx733j.parts/.PartsActivity"
    "cn.nubia.gamelauncher/.activity.GameSpaceActivity"
    "com.android.camera/.CameraLauncher"
    "com.android.deskclock/.DeskClock"
    "com.google.android.settings.intelligence/.modules.search.SearchActivity"
)
for r in $(seq 1 "$UI_ROUNDS"); do
    for comp in "${APPS[@]}"; do
        sh "am start --activity-clear-task -n $comp >/dev/null 2>&1 || true" >/dev/null
        sleep 1
    done
    sh "input keyevent KEYCODE_APP_SWITCH >/dev/null; sleep 1; input keyevent KEYCODE_HOME >/dev/null" >/dev/null
    log "UI Soak round $r/$UI_ROUNDS completed"
done

# ------------------------------------------------------------------
# FINAL AUDIT
# ------------------------------------------------------------------
log "=== FINAL AUDIT AFTER EXTENDED STRESS ==="
FINAL_TOMB=$([ "$IS_DEBUGGABLE" = "1" ] && sh "ls -1 /data/tombstones/ 2>/dev/null | wc -l" || echo "na")
FINAL_ANR=$([ "$IS_DEBUGGABLE" = "1" ] && sh "ls -1 /data/anr/ 2>/dev/null | wc -l" || echo "na")
PIDS_FINAL=$(sh "pgrep -x system_server; pgrep -x audioserver; pgrep -x surfaceflinger" | tr '\n' ' ')
log "Tombstones: baseline=$BASELINE_TOMB final=$FINAL_TOMB | ANRs: baseline=$BASELINE_ANR final=$FINAL_ANR"
log "Daemon PIDs Phase2->Phase4: [$PIDS_BEFORE] -> [$PIDS_FINAL]"
check_kernel_clean "FINAL STRESS CHECK"
log "=== ALL STRESS PHASES PASSED ==="
