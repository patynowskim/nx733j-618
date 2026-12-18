#!/usr/bin/env bash
# Fast delta verification (~25s): boot, crashes, SearchUiService, Pixel clocks/launcher/wallpaper/sounds/weather/OpenEUICC.
set -euo pipefail
A=${ADB:-$(command -v adb 2>/dev/null || true)}
[ -x "${A:-}" ] || A=/nix/store/4xbrjr4gck1i44cfsa7s5l8v16crwpp0-android-tools-37.0.0p1/bin/adb
[ -x "${A:-}" ] || A=/home/mp/lineage-24.0/out/host/linux-x86/bin/adb
[ -x "${A:-}" ] || A=/home/mp/lineage-23.2/prebuilts/runtime/adb
OUT=${1:-/home/mp/nubia-rom-work/test-24}
mkdir -p "$OUT/shots"
R="$OUT/report.txt"; : > "$R"
log(){ echo "$*" | tee -a "$R"; }
sh(){ "$A" shell "$@" 2>&1 | tr -d '\r'; }
shot(){ "$A" shell "screencap -p /data/local/tmp/q_shot.png" && "$A" pull /data/local/tmp/q_shot.png "$OUT/shots/$1.png" >/dev/null 2>&1 && "$A" shell "rm -f /data/local/tmp/q_shot.png" >/dev/null 2>&1 || true; }
focus(){ sh "dumpsys window | grep -m1 mCurrentFocus" | sed 's/.*u0 //;s/}.*//'; }

[ "$("$A" shell getprop ro.debuggable 2>/dev/null | tr -d '\r')" = "1" ] && { "$A" root >/dev/null 2>&1 || true; sleep 1; }
sh "svc power stayon usb; settings put system screen_off_timeout 1800000; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; service call statusbar 2 >/dev/null 2>&1; am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS" >/dev/null

log "=== BOOT & SERVICES"
log "slot: $(sh getprop ro.boot.slot_suffix) boot_completed: $(sh getprop sys.boot_completed)"
log "ringtone/notif/alarm: $(sh getprop ro.config.ringtone) / $(sh getprop ro.config.notification_sound) / $(sh getprop ro.config.alarm_alert)"
log "pixel audio counts (ring/notif/alarm/ui): $(sh 'ls /product/media/audio/ringtones/*.ogg 2>/dev/null | wc -l') / $(sh 'ls /product/media/audio/notifications/*.ogg 2>/dev/null | wc -l') / $(sh 'ls /product/media/audio/alarms/*.ogg 2>/dev/null | wc -l') / $(sh 'ls /product/media/audio/ui/*.ogg 2>/dev/null | wc -l')"
log "search_ui/smartspace services: $(sh "dumpsys -l | grep -E 'search_ui|smartspace|wallpaper_effects' | tr '\n' ' '")"

log "=== PIXEL CLOCKS & PACKAGES"
log "clocks pkgs: $(sh "pm list packages | grep -c 'com.android.systemui.clocks.'")/7"
log "HOME role: $(sh cmd role get-role-holders android.app.role.HOME)"
log "wallpaper/pixel pkgs: $(sh "pm list packages | grep -E 'com\.google\.android\.apps\.(wallpaper|nexuslauncher|weather|customization\.pixel|aiwallpapers|emojiwallpaper|magicportrait)|com\.google\.android\.(deskclock|soundpicker|markup|wallpaper\.effects)|com\.google\.pixel\.livewallpaper|hotwordenrollment' | sort | tr '\n' ' '")"
log "openeuicc launcher icon: $(sh "pm query-activities -a android.intent.action.MAIN -c android.intent.category.LAUNCHER | grep -c openeuicc || true")"
log "nbhighlights pkg: $(sh "pm list packages | grep -c nubia.gamehighlights || true")"

log "=== VISUAL CHECKS"
sh "input keyevent KEYCODE_HOME" >/dev/null; sleep 2; shot home; log "home: $(focus)"
sh "am force-stop com.google.android.apps.wallpaper; am start -n com.google.android.apps.wallpaper/com.android.wallpaper.picker.customization.ui.CustomizationPickerActivity2 >/dev/null 2>&1 || am start -n com.google.android.apps.wallpaper/com.android.customization.picker.CustomizationPickerActivity >/dev/null"; sleep 2
sh "input swipe 600 2200 600 1650 300; sleep 1; input tap 500 1720" >/dev/null; sleep 2; shot wp_clock; log "wp_clock: $(focus)"
sh "am start -a android.intent.action.RINGTONE_PICKER --ei android.intent.extra.ringtone.TYPE 1 >/dev/null"; sleep 2
sh "input tap 600 1350" >/dev/null; sleep 2; shot soundpicker; log "soundpicker: $(focus)"
sh "pm grant com.google.android.apps.weather android.permission.ACCESS_COARSE_LOCATION 2>/dev/null || true; pm grant com.google.android.apps.weather android.permission.ACCESS_FINE_LOCATION 2>/dev/null || true; am start -n com.google.android.apps.weather/.home.HomeActivity >/dev/null 2>&1 || monkey -p com.google.android.apps.weather -c android.intent.category.LAUNCHER 1 >/dev/null"; sleep 3; shot weather; log "weather: $(focus)"
sh "am start -a android.settings.WIRELESS_SETTINGS >/dev/null"; sleep 2; shot settings_network; log "settings_network: $(focus)"
sh "am start -n com.android.settings/.Settings\\\$SystemDashboardActivity >/dev/null; sleep 2; input swipe 600 2200 600 800 300; sleep 1" >/dev/null; shot settings_system; log "settings_system: $(focus)"
sh "input keyevent KEYCODE_HOME" >/dev/null

log "=== CRASHES"
sh "logcat -d -b crash | grep 'Process: ' | sed -E 's/.*Process: ([^,]+),.*/\1/' | sort | uniq -c | sort -rn" | tee -a "$R"
log "=== DONE -> $OUT"
