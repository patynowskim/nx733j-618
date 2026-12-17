#!/bin/bash
# build_audio_fix_nx733j.sh: Build ZTE's machine_dlkm.ko (sun.c + msm_dailink.h with CONFIG_SND_SMARTPA_AW882XX)
# so pri_mi2s_rx/tx bind aw882xx_smartpa.3-0034 / 3-0035 instead of msm-stub-codec.1 (op13 SIPA/OPLUS stub).
set -eo pipefail
OP13=/home/mp/kernel-work/ref/op13-palazik-618
ZTE_AUDIO=/home/mp/kernel-work/zte-src/src/vendor/qcom/opensource/audio-kernel
NX=/home/mp/kernel-work/nx733j-618
W=$NX/work/audio-machine
export PATH=/home/mp/kernel-work/bin:$PATH
. "$OP13/scripts/env.sh"

OP13_AUDIO_TREE=$OP13/out/vendor/op13/tree/vendor/qcom/opensource/audio-kernel

rm -rf "$W" && mkdir -p "$W/asoc"
cp -a "$ZTE_AUDIO/asoc/msm_common.c" "$W/asoc/"
cp -a "$ZTE_AUDIO/asoc/msm_common.h" "$W/asoc/"
cp -a "$ZTE_AUDIO/asoc/msm_dailink.h" "$W/asoc/"
cp -a "$ZTE_AUDIO/asoc/sun.c" "$W/asoc/"
cp -a "$ZTE_AUDIO/asoc/sun-port-config.h" "$W/asoc/"
cp -a "$ZTE_AUDIO/asoc/msm-audio-defs.h" "$W/asoc/"
cp -a "$ZTE_AUDIO/asoc/device_event.h" "$W/asoc/"

# Symlink codecs/ from op13 adapted audio-kernel tree so WCD939X/WSA883X/884X/LPASS headers match loaded .ko modules
ln -sfn "$OP13_AUDIO_TREE/asoc/codecs" "$W/asoc/codecs"

# Normalize CRLF + apply 6.18 fixes (same msm_common/sun sweep as op13)
find "$W/asoc" -maxdepth 1 -type f \( -name '*.c' -o -name '*.h' \) -exec sed -i 's/\r$//' {} +
python3 -I "$OP13/scripts/vendor_fix618.py" "$W/asoc" > "$W/fix.log" 2>&1 || true

cat > "$W/Kbuild" <<EOF
obj-m += machine_dlkm.o
machine_dlkm-y := asoc/msm_common.o asoc/sun.o
ccflags-y := -I\$(src) -I\$(src)/asoc -I$OP13_AUDIO_TREE/include -I$OP13_AUDIO_TREE/include/uapi/audio -I$OP13_AUDIO_TREE/config -DCONFIG_SND_SOC_SUN -DCONFIG_SND_SOC_MSM_QDSP6V2_INTF -DCONFIG_MSM_QDSP6_SSR -DCONFIG_DIGITAL_CDC_RSC_MGR -DCONFIG_SOUNDWIRE_MSTR_CTRL -DCONFIG_SWRM_VER_2P0 -DCONFIG_WCD9XXX_CODEC_CORE_V2 -DCONFIG_MSM_CDC_PINCTRL -DCONFIG_SND_SOC_WCD_IRQ -DCONFIG_SND_SOC_WCD9XXX_V2 -DCONFIG_SND_SOC_WCD_MBHC_ADC -DCONFIG_LPASS_BT_SWR -DCONFIG_AUDIO_BTFM_PROXY -DCONFIG_MSM_EXT_DISPLAY -DCONFIG_SND_SOC_QMP -DCONFIG_SND_SOC_SDCA_REGISTERS -DCONFIG_SPF_CORE -DCONFIG_AUDIO_PKT_ION -DCONFIG_MSM_QDSP6_NOTIFIER -DCONFIG_MSM_ADSP_LOADER -DCONFIG_AUDIO_PRM -DCONFIG_MSM_QDSP6_PDR -DCONFIG_MSM_QDSP6_GPR_RPMSG -DCONFIG_AUDIO_PKT -DCONFIG_PINCTRL_LPI -DCONFIG_SOUNDWIRE -DCONFIG_SND_EVENT -DCONFIG_SND_SOC_WCD_MBHC -DCONFIG_SND_SOC_SWR_DMIC -DCONFIG_SND_SWR_HAPTICS -DCONFIG_SND_SOC_MSM_STUB -DCONFIG_SND_SOC_MSM_HDMI_CODEC_RX -DCONFIG_SND_SOC_LPASS_CDC -DCONFIG_LPASS_CDC_WSA_MACRO -DCONFIG_LPASS_CDC_WSA2_MACRO -DCONFIG_LPASS_CDC_VA_MACRO -DCONFIG_LPASS_CDC_RX_MACRO -DCONFIG_LPASS_CDC_TX_MACRO -DCONFIG_SND_SOC_WSA883X -DCONFIG_SND_SOC_WSA884X -DCONFIG_SND_SOC_WCD938X -DCONFIG_SND_SOC_WCD938X_SLAVE -DCONFIG_SND_SOC_WCD939X -DCONFIG_SND_SOC_WCD939X_SLAVE -DCONFIG_SND_SMARTPA_AW882XX
EOF

SYMS=$(find "$S" "$OP13/out/vendor/op13/obj" "$NX/work/src" -name "Module.symvers" 2>/dev/null | tr '\n' ' ' || true)
"${KMAKE[@]}" -j"$J" M="$W" KBUILD_EXTRA_SYMBOLS="$SYMS" \
    NOSTDINC_FLAGS="-nostdinc -I$OP13/out/vendor/op13/inc -I$S/include -I$S/include/uapi -idirafter $OP13/out/vendor/inc8750 -idirafter $C -idirafter $S" \
    KCFLAGS="-Wno-error -include $OP13/out/vendor/soc-autoconf.h" modules > "$W/build.log" 2>&1 || { tail -45 "$W/build.log"; exit 1; }

cp -f "$W/machine_dlkm.ko" "$NX/out/stage-nx733j/machine_dlkm.ko"
echo "build_audio_fix_nx733j: OK -> $NX/out/stage-nx733j/machine_dlkm.ko ($(stat -c %s "$W/machine_dlkm.ko") bytes)"
modinfo "$W/machine_dlkm.ko" | grep -E "^(filename|depends|vermagic):"
