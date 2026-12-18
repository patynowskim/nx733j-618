#!/usr/bin/env bash
# End-to-end functional ADB test suite for NX733J (ported Pixel + stock/hardware features).
# Must NOT rely solely on UI screenshots; verifies real state changes, sysfs nodes, intents, and crashes.
set -euo pipefail
A=${ADB:-$(command -v adb 2>/dev/null || true)}
[ -x "${A:-}" ] || A=/nix/store/4xbrjr4gck1i44cfsa7s5l8v16crwpp0-android-tools-37.0.0p1/bin/adb
[ -x "${A:-}" ] || A=/home/mp/lineage-24.0/out/host/linux-x86/bin/adb
[ -x "${A:-}" ] || A=/home/mp/lineage-23.2/prebuilts/runtime/adb
OUT=${1:-/home/mp/nubia-rom-work/test-25}
mkdir -p "$OUT"
R="$OUT/report.txt"; : > "$R"
log(){ echo "$*" | tee -a "$R"; }
sh(){ "$A" shell "$@" 2>&1 | tr -d '\r'; }
focus(){ sh "dumpsys window | grep -m1 mCurrentFocus" | sed 's/.*u0 //;s/}.*//'; }
dump_ui(){ local f="$1"; sh "uiautomator dump /data/local/tmp/tf_${f}.xml" >/dev/null && "$A" pull "/data/local/tmp/tf_${f}.xml" "$OUT/t_${f}.xml" >/dev/null 2>&1 && sh "rm -f /data/local/tmp/tf_${f}.xml" >/dev/null || true; }

[ "$("$A" shell getprop ro.debuggable 2>/dev/null | tr -d '\r')" = "1" ] && { "$A" root >/dev/null 2>&1 || true; sleep 1; }
sh "svc power stayon usb; settings put system screen_off_timeout 1800000; settings put system accelerometer_rotation 0; settings put system user_rotation 0; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS" >/dev/null
sh "logcat -c" >/dev/null

log "=== 1. BOOT & BASELINE ==="
log "slot=$(sh getprop ro.boot.slot_suffix) boot_completed=$(sh getprop sys.boot_completed)"
log "fingerprint=$(sh getprop ro.build.fingerprint)"
log "bind_mounts=$(sh "mount | grep -c /data/local/tmp || true")"
log "HOME_role=$(sh cmd role get-role-holders android.app.role.HOME)"
log "floatassist_pkgs=$(sh "pm list packages | grep -c zte.floatassist || true")"
log "nbhighlights_pkgs=$(sh "pm list packages | grep -c nubia.gamehighlights || true")"
log "nowplaying_files=$(sh "ls /product/etc/firmware/music_detector.* /product/etc/ambient/matcher_tah.leveldb 2>/dev/null | wc -l")"
log "pixel_pkgs=$(sh "pm list packages | grep -E 'com\.google\.android\.(settings\.intelligence|soundpicker|deskclock|as|apps\.pixel\.nowplaying|apps\.magicportrait|apps\.wallpaper|apps\.nexuslauncher)' | sort | tr '\n' ' '")"

log "=== 2. SETTINGS -> SOUND -> PHONE RINGTONE (END-TO-END) ==="
BEFORE_RING=$(sh "settings get system ringtone")
log "ringtone_before=$BEFORE_RING"
sh "am start --activity-clear-task -a android.settings.SOUND_SETTINGS" >/dev/null; sleep 2
sh "input swipe 600 1800 600 800 300"; sleep 1
dump_ui snd
RING_XY=$(python3 -c '
import xml.etree.ElementTree as ET, re
root = ET.parse("'"$OUT"'/t_snd.xml").getroot()
for n in root.iter("node"):
    if n.attrib.get("text") == "Phone ringtone":
        m = list(map(int, re.findall(r"\d+", n.attrib["bounds"])))
        print((m[0]+m[2])//2, (m[1]+m[3])//2); break
' 2>/dev/null || true)
if [ -n "$RING_XY" ]; then
  sh "input tap $RING_XY"; sleep 2
  log "after_ringtone_tap_focus=$(focus)"
  dump_ui sp1
  # Try opening "Pixel Sounds" or first collection item
  COL_XY=$(python3 -c '
import xml.etree.ElementTree as ET, re
root = ET.parse("'"$OUT"'/t_sp1.xml").getroot()
for n in root.iter("node"):
    if n.attrib.get("text") in ("Pixel Sounds", "Sounds", "Default ringtone", "My Sounds"):
        m = list(map(int, re.findall(r"\d+", n.attrib["bounds"])))
        if n.attrib.get("text") == "Pixel Sounds":
            print((m[0]+m[2])//2, (m[1]+m[3])//2); break
' 2>/dev/null || true)
  [ -z "$COL_XY" ] && COL_XY="600 1000"
  sh "input tap $COL_XY"; sleep 2
  dump_ui sp2
  ITEM_SAVE=$(python3 -c '
import xml.etree.ElementTree as ET, re
root = ET.parse("'"$OUT"'/t_sp2.xml").getroot()
ix=iy=sx=sy=0
for n in root.iter("node"):
    t = n.attrib.get("text","")
    m = list(map(int, re.findall(r"\d+", n.attrib.get("bounds","[0,0][0,0]"))))
    if not ix and "RadioButton" in n.attrib.get("class","") and m[3]>500:
        ix, iy = (m[0]+m[2])//2, (m[1]+m[3])//2
    if t == "Save":
        sx, sy = (m[0]+m[2])//2, (m[1]+m[3])//2
print(ix, iy, sx, sy)
' 2>/dev/null || true)
  read IX IY SX SY <<< "$ITEM_SAVE"
  if [ "${IX:-0}" -gt 0 ]; then
    # pick second radio item if possible (~200px lower) so value changes
    sh "input tap $IX $((IY+200))"; sleep 1
    if [ "${SX:-0}" -gt 0 ]; then sh "input tap $SX $SY"; sleep 2; fi
  fi
fi
AFTER_RING=$(sh "settings get system ringtone")
log "ringtone_after=$AFTER_RING"
sh "input keyevent KEYCODE_HOME" >/dev/null

log "=== 3. SETTINGS -> NETWORK & INTERNET -> OPENEUIICC (END-TO-END) ==="
sh "am start --activity-clear-task -a android.settings.WIRELESS_SETTINGS" >/dev/null; sleep 2
dump_ui net
EUICC_XY=$(python3 -c '
import xml.etree.ElementTree as ET, re
root = ET.parse("'"$OUT"'/t_net.xml").getroot()
for n in root.iter("node"):
    if "OpenEUICC" in n.attrib.get("text",""):
        m = list(map(int, re.findall(r"\d+", n.attrib["bounds"])))
        print((m[0]+m[2])//2, (m[1]+m[3])//2); break
' 2>/dev/null || true)
if [ -n "$EUICC_XY" ]; then
  sh "input tap $EUICC_XY"; sleep 3
  log "after_openeuicc_tap_focus=$(focus)"
fi
sh "input keyevent KEYCODE_HOME" >/dev/null

log "=== 4. SETTINGS -> SYSTEM CHECK (NO SIDEBAR / NO GAME CLIPS) ==="
sh "am start --activity-clear-task -n com.android.settings/.Settings\\\$SystemDashboardActivity" >/dev/null; sleep 2
sh "input swipe 600 2000 600 800 300"; sleep 1
dump_ui sys
log "sidebar_text_hits=$(grep -ci 'sidebar' "$OUT/t_sys.xml" || true) game_clips_hits=$(grep -ciE 'highlights|clips' "$OUT/t_sys.xml" || true)"

log "=== 5. NOW PLAYING ==="
sh "am start --activity-clear-task -a com.google.intelligence.sense.NOW_PLAYING_SETTINGS >/dev/null 2>&1 || am start --activity-clear-task -n com.google.android.as/com.google.intelligence.sense.ambientmusic.AmbientMusicSettingsActivity >/dev/null 2>&1 || true"; sleep 2
dump_ui np
NP_INFO=$(python3 -c '
import xml.etree.ElementTree as ET, re
root = ET.parse("'"$OUT"'/t_np.xml").getroot()
sw = None; texts = []
for n in root.iter("node"):
    if n.attrib.get("text"): texts.append(n.attrib["text"] + "(en=" + n.attrib.get("enabled","") + ")")
    if "Switch" in n.attrib.get("class",""):
        m = list(map(int, re.findall(r"\d+", n.attrib["bounds"])))
        sw = (n.attrib.get("enabled"), n.attrib.get("checked"), (m[0]+m[2])//2, (m[1]+m[3])//2)
print("switch=", sw, "texts=", texts[:6])
' 2>/dev/null || true)
log "now_playing_ui: $NP_INFO"
sh "input keyevent KEYCODE_HOME" >/dev/null

log "=== 6. LIVE EFFECTS (MAGIC PORTRAIT) END-TO-END ==="
sh "am start --activity-clear-task -n com.google.android.apps.wallpaper/com.android.wallpaper.picker.customization.ui.CustomizationPickerActivity2 >/dev/null 2>&1 || am start --activity-clear-task -n com.google.android.apps.wallpaper/com.android.customization.picker.CustomizationPickerActivity >/dev/null"; sleep 2
sh "input swipe 600 2000 600 900 300"; sleep 1
sh "input tap 600 1370"; sleep 2
sh "input tap 500 1550"; sleep 2
sh "input tap 350 580"; sleep 2
sh "input tap 200 700"; sleep 5
log "magic_portrait_focus=$(focus)"
sh "input tap 1055 235"; sleep 3
sh "input tap 1050 180"; sleep 2
sh "input tap 600 2200"; sleep 3
log "wallpaper_service=$(sh "dumpsys wallpaper | grep -m1 mWallpaperComponent")"
sh "input keyevent KEYCODE_HOME" >/dev/null

log "=== 7. PIXEL CLOCK SWITCH (END-TO-END) ==="
sh "settings put secure lock_screen_custom_clock_face '{\"clockId\":\"DIGITAL_CLOCK_INFLATE\"}'" >/dev/null
sh "am start --activity-clear-task -n com.google.android.apps.wallpaper/com.android.wallpaper.picker.customization.ui.CustomizationPickerActivity2 >/dev/null 2>&1 || am start --activity-clear-task -n com.google.android.apps.wallpaper/com.android.customization.picker.CustomizationPickerActivity >/dev/null"; sleep 2
sh "input swipe 600 2000 600 900 300"; sleep 1
sh "input tap 400 1600"; sleep 1
sh "input tap 600 2150"; sleep 1
sh "input tap 1050 180"; sleep 2
log "clock_after_switch=$(sh settings get secure lock_screen_custom_clock_face)"
sh "input keyevent KEYCODE_HOME" >/dev/null

log "=== 8. STOCK & HARDWARE FUNCTIONAL TESTS ==="
# Charging & DT2W verification (sysfs on userdebug, dumpsys/settings fallback on user)
sh "settings put global nubia_charge_separation 1" >/dev/null; sleep 2
S1=$(sh "cat /sys/class/qcom-battery/battery_charging_enabled 2>/dev/null || dumpsys battery | awk '/status:/{print \"st=\"\$2}'")
sh "settings put global nubia_charge_separation 0" >/dev/null; sleep 2
S0=$(sh "cat /sys/class/qcom-battery/battery_charging_enabled 2>/dev/null || dumpsys battery | awk '/status:/{print \"st=\"\$2}'")
log "charge_separation: 1->$S1 0->$S0"

sh "settings put secure double_tap_to_wake 0" >/dev/null; sleep 1
D0=$(sh "cat /proc/touchscreen/wake_gesture 2>/dev/null || settings get secure double_tap_to_wake")
sh "settings put secure double_tap_to_wake 1" >/dev/null; sleep 1
D1=$(sh "cat /proc/touchscreen/wake_gesture 2>/dev/null || settings get secure double_tap_to_wake")
log "dt2w: 0->$D0 1->$D1"

# ConsumerIR real transmit
IR_TX=$(sh "service call consumer_ir 2 s16 com.android.shell i32 38000 i32 4 i32 9000 i32 4500 i32 560 i32 560")
log "ir_tx_result=$IR_TX"

# NubiaCamera photo capture + verify new jpg file
CAM_BEFORE=$(sh "ls /sdcard/DCIM/Camera/*.jpg 2>/dev/null | wc -l")
sh "am start --activity-clear-task -n com.android.camera/.CameraLauncher" >/dev/null; sleep 3
sh "input keyevent KEYCODE_CAMERA" >/dev/null; sleep 3
CAM_AFTER=$(sh "ls /sdcard/DCIM/Camera/*.jpg 2>/dev/null | wc -l")
log "camera_focus=$(focus) photos_before=$CAM_BEFORE photos_after=$CAM_AFTER"
sh "input keyevent KEYCODE_HOME" >/dev/null

# DTS, GameSpace, NubiaParts, DeskClock, SettingsIntelligence Search
for item in \
  "dts:com.dts.dtsxultra/.activities.MainActivity" \
  "gamespace:cn.nubia.gamelauncher/.activity.GameSpaceActivity" \
  "parts:com.nubia.nx733j.parts/.PartsActivity" \
  "deskclock:com.android.deskclock/.DeskClock" \
  "settings_search:com.google.android.settings.intelligence/.modules.search.SearchActivity"; do
  k=${item%%:*}; c=${item#*:}
  sh "am start --activity-clear-task -n $c" >/dev/null 2>&1 || true; sleep 2
  log "launch_$k=$(focus)"
done
sh "input keyevent KEYCODE_HOME" >/dev/null

log "=== 9. CRASHES ==="
sh "logcat -d -b crash | grep 'Process: ' | sed -E 's/.*Process: ([^,]+),.*/\1/' | sort | uniq -c | sort -rn" | tee -a "$R"
log "=== DONE ==="
