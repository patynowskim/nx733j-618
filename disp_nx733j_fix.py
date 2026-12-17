#!/usr/bin/env python3
"""disp_nx733j_fix.py <display-drivers>: apply OP13's 6.6 -> 6.18 core DRM fixes and enable ZTE/Nubia display extensions (zte_disp + nubiadp)."""

import importlib.util
import os
import sys

spec = importlib.util.spec_from_file_location(
    "disp_op13_fix",
    "/home/mp/kernel-work/ref/op13-palazik-618/scripts/disp_op13_fix.py",
)
disp_op13 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(disp_op13)

ZTE_DISP_OBJS = [
    "zte_disp/zte_disp_panel.o",
    "zte_disp/zte_disp_panel_info.o",
    "zte_disp/zte_disp_feature.o",
    "zte_disp/zte_disp_backlight.o",
    "zte_disp/zte_disp_work.o",
    "zte_disp/zte_disp_layer.o",
    "zte_disp/zte_disp_sync_frame.o",
    "zte_disp/zte_lcd_reg_debug.o",
    "zte_disp/zte_disp_pm.o",
    "nubiadp/nubia_dp_preference.o",
    "nubiadp/usb_switch_dp.o",
]

def apply_edits(root):
    changed = 0
    for rel, old, new in disp_op13.EDITS:
        path = os.path.join(root, rel)
        text = open(path, encoding="utf-8", errors="ignore").read()
        if new and new in text:
            continue
        if old in text:
            open(path, "w", encoding="utf-8").write(text.replace(old, new, 1))
            changed += 1
        else:
            print(f"disp_nx733j_fix: note: pattern in {rel} not matched (maybe different around here)")
    for dirpath, _dirs, files in os.walk(os.path.join(root, "msm")):
        for f in files:
            if not f.endswith(".c"):
                continue
            path = os.path.join(dirpath, f)
            text = open(path, encoding="utf-8", errors="surrogateescape").read()
            if disp_op13.SWEEP[0] in text:
                text = text.replace(*disp_op13.SWEEP)
                changed += 1
            open(path, "w", encoding="utf-8", errors="surrogateescape").write(text)

    # Extra 6.6 -> 6.18 DRM bridge/connector signatures (dp_drm, dp_mst_drm, sde_connector)
    extra = [
        (
            "msm/dp/dp_drm.c",
            "static int dp_bridge_attach(struct drm_bridge *dp_bridge,\n\t\t\t\tenum drm_bridge_attach_flags flags)",
            "static int dp_bridge_attach(struct drm_bridge *dp_bridge, struct drm_encoder *encoder,\n\t\t\t\tenum drm_bridge_attach_flags flags)",
        ),
        (
            "msm/dp/dp_mst_drm.c",
            "static int dp_mst_bridge_attach(struct drm_bridge *dp_bridge,\n\t\t\t\tenum drm_bridge_attach_flags flags)",
            "static int dp_mst_bridge_attach(struct drm_bridge *dp_bridge, struct drm_encoder *encoder,\n\t\t\t\tenum drm_bridge_attach_flags flags)",
        ),
        (
            "msm/sde/sde_connector.c",
            "static enum drm_mode_status\nsde_connector_mode_valid(struct drm_connector *connector,\n\t\tstruct drm_display_mode *mode)",
            "static enum drm_mode_status\nsde_connector_mode_valid(struct drm_connector *connector,\n\t\tconst struct drm_display_mode *mode)",
        ),
        (
            "msm/sde/sde_connector.c",
            "return c_conn->ops.mode_valid(connector, mode,",
            "return c_conn->ops.mode_valid(connector, (struct drm_display_mode *)mode,",
        ),
        (
            "msm/nubiadp/nubia_dp_preference.c",
            '#include "../nubiadp/nubia_dp_preference.h"',
            '#include <drm/drm_eld.h>\n#include "../nubiadp/nubia_dp_preference.h"',
        ),
    ]
    for rel, old, new in extra:
        p = os.path.join(root, rel)
        t = open(p, encoding="utf-8").read()
        if new not in t and old in t:
            open(p, "w", encoding="utf-8").write(t.replace(old, new, 1))
            changed += 1
    kbuild = os.path.join(root, "msm/Kbuild")
    kb = open(kbuild, encoding="utf-8").read()
    mark = "# nx733j: ZTE display + Nubia DP extensions"
    if mark not in kb:
        kb += (
            f"\n{mark}\n"
            "ccflags-y += -I$(DISPLAY_ROOT)/msm/zte_disp -I$(DISPLAY_ROOT)/msm/nubiadp "
            "-DCONFIG_DRM_ZTE_DISP=1 -DCONFIG_DRM_ZTE_DISP_FOD=1 -DCONFIG_NUBIA_DP=1\n"
            f"msm_drm-y += {' '.join(ZTE_DISP_OBJS)}\n"
        )
        open(kbuild, "w", encoding="utf-8").write(kb)
    print(f"disp_nx733j_fix: {changed} core edits + {len(ZTE_DISP_OBJS)} ZTE/Nubia objects")

if __name__ == "__main__":
    apply_edits(sys.argv[1].rstrip("/"))
