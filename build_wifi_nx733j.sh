#!/bin/bash
# build_wifi_nx733j.sh: Rebuild qca_cld3_peach_v2.ko for NX733J so it loads
# wlan/qca_cld/peach_v2/WCNSS_qcom_cfg.ini (instead of OPLUS's flat wlan/WCNSS_qcom_cfg.ini).
set -eo pipefail
OP13=/home/mp/kernel-work/ref/op13-palazik-618
NX=/home/mp/kernel-work/nx733j-618
export PATH=/home/mp/kernel-work/bin:$PATH
. "$OP13/scripts/env.sh"

W=$OP13/out/vendor
P1=$W/op13
SRC_QCA=$P1/tree/vendor/qcom/opensource/wlan/qcacld-3.0
DST_QCA=$NX/work/qcacld-3.0
MO=$NX/work/obj-qcacld-peach-v2

[ -d "$SRC_QCA" ] || { echo "Missing $SRC_QCA"; exit 1; }
rm -rf "$DST_QCA" "$MO"
cp -a "$SRC_QCA" "$DST_QCA"
ln -sfn "$P1/tree/vendor/qcom/opensource/wlan/fw-api" "$DST_QCA/api"
ln -sfn "$P1/tree/vendor/qcom/opensource/wlan/qca-wifi-host-cmn" "$DST_QCA/cmn"
sed -i "s|$SRC_QCA|$DST_QCA|g" "$DST_QCA"/Kbuild*
mkdir -p "$MO"

# Patch only WLAN_INI_FILE so NX733J uses wlan/qca_cld/peach_v2/WCNSS_qcom_cfg.ini
python3 - <<'PY'
p = "/home/mp/kernel-work/nx733j-618/work/qcacld-3.0/core/hdd/inc/wlan_hdd_misc.h"
s = open(p).read()
old = '#ifdef MSM_PLATFORM\n#ifndef OPLUS_BUG_STABILITY'
new = '#ifdef MSM_PLATFORM\n#if 1 /* nx733j: stock path wlan/qca_cld/<MULTI_IF_NAME>/WCNSS_qcom_cfg.ini */'
assert old in s, "anchor not found"
open(p, "w").write(s.replace(old, new, 1))
PY

SYMS="$S/Module.symvers $(find "$OP13/out/walt" "$P1/obj" -name Module.symvers \
    ! -path '*/qca_cld3_*' 2>/dev/null | tr '\n' ' ')"

"${KMAKE[@]}" -j"$J" M="$DST_QCA" MO="$MO" OPMOD="qca_cld3_peach_v2" modules \
    KBUILD_EXTRA_SYMBOLS="$SYMS" \
    NOSTDINC_FLAGS="-nostdinc -I$P1/inc -I$S/include -I$S/include/uapi -idirafter $W/inc8750 -idirafter $C -idirafter $S" \
    KCFLAGS="-Wno-error -include $W/soc-autoconf.h" \
    > "$NX/work/build-wifi.log" 2>&1 || { tail -40 "$NX/work/build-wifi.log"; exit 1; }

KO=$MO/qca_cld3_peach_v2.ko
[ -f "$KO" ] || { echo "Missing $KO"; exit 1; }
cp -f "$KO" "$NX/out/stage-nx733j/qca_cld3_peach_v2.ko"
python3 - <<'PY'
import re
b = open("/home/mp/kernel-work/nx733j-618/out/stage-nx733j/qca_cld3_peach_v2.ko", "rb").read()
hits = [m.decode() for m in re.findall(b"[ -~]{4,120}", b) if b"WCNSS_qcom_cfg" in m or b"wlan_mac.bin" in m]
print("qca_cld3_peach_v2 paths:", hits)
assert "wlan/qca_cld/peach_v2/WCNSS_qcom_cfg.ini" in hits
PY
echo "build_wifi_nx733j: OK -> $NX/out/stage-nx733j/qca_cld3_peach_v2.ko"
