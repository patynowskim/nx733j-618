#!/bin/bash
# build_reboot_fix_nx733j.sh: Build ZTE's qcom-reboot-reason.ko (no OPLUS 0x3E) and qcom-dload-mode.ko (disable SDI / nodump).
set -eo pipefail
OP13=/home/mp/kernel-work/ref/op13-palazik-618
NX=/home/mp/kernel-work/nx733j-618
ZTE_RST=/home/mp/kernel-work/zte-src/src/kernel_platform/msm-kernel/drivers/power/reset
W=$NX/work/qcom-reboot-reason
export PATH=/home/mp/kernel-work/bin:$PATH
. "$OP13/scripts/env.sh"

rm -rf "$W" && mkdir -p "$W"
cp "$ZTE_RST/qcom-reboot-reason.c" "$W/qcom-reboot-reason.c"
cp "$ZTE_RST/qcom-dload-mode.c" "$W/qcom-dload-mode.c"
python3 - <<'PY'
p1 = "/home/mp/kernel-work/nx733j-618/work/qcom-reboot-reason/qcom-reboot-reason.c"
s1 = open(p1).read()
s1 = s1.replace("static int qcom_reboot_reason_remove(struct platform_device *pdev)",
                "static void qcom_reboot_reason_remove(struct platform_device *pdev)")
s1 = s1.replace("\tunregister_reboot_notifier(&reboot->reboot_nb);\n\n\treturn 0;\n}",
                "\tunregister_reboot_notifier(&reboot->reboot_nb);\n}")
open(p1, "w").write(s1)

p2 = "/home/mp/kernel-work/nx733j-618/work/qcom-reboot-reason/qcom-dload-mode.c"
s2 = open(p2).read()
# Replace op13's bool-vs-int & 6.18 remove & drop reboot_mode sysfs/scm header compatibility cleanly
s2 = s2.replace("#include <linux/firmware/qcom/qcom_scm.h>", "#include <linux/firmware/qcom/qcom_scm.h>\n#include <linux/soc/qcom/smem.h>")
s2 = s2.replace("static bool enable_dump =", "static int enable_dump =")
s2 = s2.replace("qcom_scm_get_download_mode(&temp)", "qcom_scm_get_download_mode(&temp)")
s2 = s2.replace("static int qcom_dload_remove(struct platform_device *pdev)",
                "static void qcom_dload_remove(struct platform_device *pdev)")
s2 = s2.replace("\tif (poweroff->dload_dest_addr)\n\t\tiounmap(poweroff->dload_dest_addr);\n\n\treturn 0;\n}",
                "\tif (poweroff->dload_dest_addr)\n\t\tiounmap(poweroff->dload_dest_addr);\n}")
open(p2, "w").write(s2)
PY
cat > "$W/Kbuild" <<'EOF'
obj-m += qcom-reboot-reason.o
obj-m += qcom-dload-mode.o
EOF
SYMS=$(find "$S" "$OP13/out/vendor/op13/obj" "$NX/work/src/kmparam" -name "Module.symvers" -o -name "vmlinux.symvers" 2>/dev/null | tr '\n' ' ' || true)
"${KMAKE[@]}" -j"$J" M="$W" KBUILD_EXTRA_SYMBOLS="$SYMS" \
    NOSTDINC_FLAGS="-nostdinc -I$OP13/out/vendor/op13/inc -I$S/include -I$S/include/uapi -idirafter $OP13/out/vendor/inc8750 -idirafter $C -idirafter $S" \
    KCFLAGS="-Wno-error -include $OP13/out/vendor/soc-autoconf.h" modules > "$W/build.log" 2>&1 || { tail -40 "$W/build.log"; exit 1; }
cp -f "$W/qcom-reboot-reason.ko" "$W/qcom-dload-mode.ko" "$NX/out/stage-nx733j/"
echo "build_reboot_fix_nx733j: OK -> qcom-reboot-reason.ko + qcom-dload-mode.ko"
