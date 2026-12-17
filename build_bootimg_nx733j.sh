#!/bin/bash
# build_bootimg_nx733j.sh: Build a testable 6.18.67 boot image for NX733J (lotus) using op13's GKI
# and NX733J's 398-module closure (out/stage-nx733j + k618_load/k618_umh). Leaves op13/out/gki clean afterwards.
# Fix pipefail so k618_stage_crc catches any mismatch immediately
set -eo pipefail
OP13=/home/mp/kernel-work/ref/op13-palazik-618
NX=/home/mp/kernel-work/nx733j-618
ST=$NX/device/stock
B=$NX/out/boot
T=$B/stage
BOOT_PART=100663296

export PATH=/home/mp/kernel-work/bin:$PATH
. "$OP13/scripts/env.sh"

REL=$(cat "$O/include/config/kernel.release")
[ -f "$O/Module.symvers" ] && [ -d "$NX/out/stage-nx733j" ] || { echo "Missing GKI or stage-nx733j"; exit 1; }

# Stage stock lists from NX733J device tree
NX_STOCK=/home/mp/lineage-24.0/device/nubia/nx733j/stock
mkdir -p "$ST"
cp -f "$NX_STOCK/modules.load.boot" "$ST/first_stage.load"
cp -f "$NX_STOCK/modules.load.recovery" "$ST/first_stage.load.recovery"
cp -f "$NX_STOCK/modules.load.vendor" "$ST/vendor_dlkm.load"
cp -f "$NX_STOCK/modules.load.system" "$ST/system_dlkm.load"
cp -f "$NX_STOCK/ramdisk-load-metadata/modules.blocklist" "$ST/modules.blocklist"

LOGGER=${NX733J_LOGGER:-0}
BASE="printk.devkmsg=on log_buf_len=16M sysctl.kernel.panic_on_oops=0 panic=5 initcall_blacklist=qcom_geni_serial_init android_arch_task_struct_size=1024 sched_proxy_exec=0 erofs.reserved_pages=64 restrict_cma_redirect=false sysctl.kernel.sched_util_clamp_min_rt_default=0 kasan=off hardened_usercopy=off"
if [ "$LOGGER" = 1 ]; then
    RAMOOPS="op13_ramoops=0x200000@0xe4a00000 ramoops.mem_address=0xe4a00000 ramoops.mem_size=0x200000 ramoops.console_size=0x200000 ramoops.pmsg_size=0 ramoops.record_size=0 ramoops.ftrace_size=0 ramoops.mem_type=0 ramoops.ecc=0 ramoops.console_pin=98304 loglevel=7"
    CMDLINE="op13_deadline=30 op13_modload_tolerate=1 driver_async_probe=zte_tpd $BASE $RAMOOPS"
else
    CMDLINE="op13_modload_tolerate=1 driver_async_probe=zte_tpd $BASE"
fi
echo "build_bootimg_nx733j: logger=$LOGGER"

rm -rf "$B" && mkdir -p "$T/rd/lib/modules" "$T/mods/lib/modules/$REL/kernel" "$B/helpers"

# Batch loader + UMH helper (+ k618_probe when LOGGER=1 to persist dmesg on empty rawdump)
cp "$OP13/modules/k618_load.c" "$B/helpers/"
echo "obj-m += k618_load.o" > "$B/helpers/Kbuild"
if [ "$LOGGER" = 1 ]; then
    cp "$OP13/modules/k618_probe.c" "$B/helpers/"
    echo "obj-m += k618_probe.o" >> "$B/helpers/Kbuild"
fi
"${KMAKE[@]}" M="$B/helpers" modules > "$B/helpers/build.log" 2>&1 || { tail -20 "$B/helpers/build.log"; exit 1; }
clang --target=aarch64-linux-gnu -O2 -nostdlib -static -ffreestanding -fno-stack-protector \
    -fuse-ld=lld -Wl,--build-id=none -s -o "$T/rd/k618_umh" "$OP13/modules/k618_umh.c"
chmod 755 "$T/rd/k618_umh"

# Strip & sign NX733J closure + k618_load FIRST; only take gki-staging .ko when stage-nx733j lacks it (src/soc qmi_helpers.ko overrides GKI's!)
K=$T/mods/lib/modules/$REL/kernel
SIGN() { "$O/scripts/sign-file" sha256 "$O/certs/signing_key.pem" "$O/certs/signing_key.x509" "$1"; }
declare -A HAVE_MOD
for f in "$NX"/out/stage-nx733j/*.ko "$B"/helpers/*.ko; do
    [ -f "$f" ] || continue
    bn=$(basename "$f")
    HAVE_MOD["${bn//-/_}"]=1
    llvm-strip --strip-debug -o "$K/$bn" "$f"
    SIGN "$K/$bn"
done
while read -r gf; do
    bn=$(basename "$gf")
    [ -n "${HAVE_MOD[${bn//-/_}]}" ] && continue
    cp -f "$gf" "$K/$bn"
done < <(find "$OP13/out/gki-staging" -name '*.ko')

# Drop conflicting GPU governor twins (msm_kgsl registers its own) and WCN7850 v1 (NX733J uses v2); with LOGGER=1 drop qcom-dload-mode & qcom_dynamic_ramoops
rm -f "$K/governor_msm_adreno_tz.ko" "$K/governor_gpubw_mon.ko" "$K/oplus_bsp_memleak_detect.ko" "$K/qca_cld3_peach.ko"
[ "$LOGGER" = 1 ] && rm -f "$K/qcom-dload-mode.ko" "$K/qcom_dynamic_ramoops.ko"

cp "$O/modules.builtin" "$O/modules.builtin.modinfo" "$T/mods/lib/modules/$REL/"
depmod -b "$T/mods" -F "$O/System.map" -e "$REL" 2> "$B/depmod.err" || true
M=$T/mods/lib/modules/$REL
cp "$K"/*.ko "$T/rd/lib/modules/"
sed -e 's|kernel/|/lib/modules/|g' "$M/modules.dep" > "$T/rd/lib/modules/modules.dep"
cp "$M/modules.alias" "$M/modules.softdep" "$M/modules.builtin" "$M/modules.builtin.modinfo" "$T/rd/lib/modules/"

# Build "new" list: all ZTE/Nubia drivers not needed before switch_root
ls "$NX/out/mods/" | sed 's/\.ko$//' | sort -u > "$B/nxmods.list"
NEW_LIST=$B/nxmods-deferred.list
grep -vxF -f "$NX/device/boot-load.txt" "$B/nxmods.list" > "$NEW_LIST" || cp "$B/nxmods.list" "$NEW_LIST"

python3 -I "$OP13/scripts/mklists.py" "$T/rd/lib/modules" "$ST" "$B" "$NEW_LIST"
# Avoid parallel smartpa class_register -EEXIST race on dual aw882xx amps (3-0034 / 3-0035)
sed -i '/^options aw882xx_dlkm async_probe=1$/d' "$T/rd/lib/modules/modules.options"
# Load k618_probe right before k618_load so rawdump logging & k618_probe_flush are active before batch loading
if [ "$LOGGER" = 1 ]; then
    sed -i 's|^k618_load\.ko$|k618_probe.ko\nk618_load.ko|' "$T/rd/lib/modules/modules.load"
    echo "options k618_probe log_part=rawdump log_from=metadata log_start_ms=500 log_poll_ms=200 log_every_ms=2000 log_buf_kb=512 log_slot_kb=1024 probe_ms=0 log_ring_kb=4096 log_ring_keep_kb=2048 log_ring_ms=20" \
        >> "$T/rd/lib/modules/modules.options"
fi
python3 -I "$REF/k618_stage_crc.py" "$O/Module.symvers" "$T/rd/lib/modules" | tee "$B/crc.txt"

(cd "$T/rd" && find lib k618_umh | sort | cpio -o -H newc -R 0:0 --quiet) > "$B/initramfs.cpio"
echo "build_bootimg_nx733j: layer $(du -h "$B/initramfs.cpio" | cut -f1) uncompressed"

pack_bootimg() {
    local kern="$1" out="$2"
    local avb="/home/mp/lineage-24.0/external/avb/avbtool.py"
    local key="/home/mp/nubia-rom-work/avb-keys-a16/boot.pem"
    local rb="${NX733J_BOOT_ROLLBACK:-1780000000}"
    python3 "$OP13/src/mkbootimg/mkbootimg.py" --header_version 4 --kernel "$kern" \
        --os_version 16.0.0 --os_patch_level 2026-12 --cmdline "$CMDLINE" -o "$out"
    local raw_sz
    raw_sz=$(stat -c %s "$out")
    echo "build_bootimg_nx733j: $(basename "$out") raw $raw_sz bytes (partition $BOOT_PART)"
    [ "$raw_sz" -le "$BOOT_PART" ] || { echo "Image larger than 96 MB!"; return 1; }
    python3 -I "$avb" add_hash_footer --image "$out" --partition_size "$BOOT_PART" \
        --partition_name boot --rollback_index "$rb" --algorithm SHA256_RSA4096 --key "$key" \
        --prop "com.android.build.boot.os_version:16"
}

# Also build diag-nolayer.img (without initramfs) for ABL/early-boot bisection
pack_bootimg "$O/arch/arm64/boot/Image" "$B/diag-nolayer.img"

# Save clean symvers & relink Image with ZSTD initramfs
cp "$O/Module.symvers" "$B/Module.symvers.before"
"$C/scripts/config" --file "$O/.config" --set-str INITRAMFS_SOURCE "$B/initramfs.cpio" \
    --set-str CMDLINE "$CMDLINE" --enable RD_ZSTD --enable INITRAMFS_COMPRESSION_ZSTD
"${KMAKE[@]}" olddefconfig > /dev/null
"${KMAKE[@]}" "${AFDO[@]}" -j"$J" Image > "$B/relink.log" 2>&1 || { tail -30 "$B/relink.log"; exit 1; }
cmp -s <(awk -F'\t' '$3 == "vmlinux"' "$B/Module.symvers.before" | sort) <(sort "$O/vmlinux.symvers") \
    || { echo "relinked vmlinux exports differ!"; exit 1; }

OUT_IMG="$B/boot-nx733j-618.img"
pack_bootimg "$O/arch/arm64/boot/Image" "$OUT_IMG"

# Restore GKI .config back to clean module-build state
"$C/scripts/config" --file "$O/.config" --set-str INITRAMFS_SOURCE "" --set-str CMDLINE "$GKI_CMDLINE"
"${KMAKE[@]}" olddefconfig > /dev/null

echo "=== NX733J 6.18 BOOT IMAGE READY: $OUT_IMG ($(stat -c %s "$OUT_IMG") bytes) ==="
cat "$B/first-stage-missing.txt" "$B/second-stage-missing.txt" | head -n 30 || true
