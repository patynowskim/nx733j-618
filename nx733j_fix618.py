#!/usr/bin/env python3
"""nx733j_fix618.py <module_name> <staged_dir> <inc_dir>: 6.6 -> 6.18 adaptations for NX733J ZTE drivers."""

import os
import re
import sys

def replace_exact(path, old, new):
    text = open(path, "r", encoding="utf-8", errors="ignore").read()
    if old not in text:
        return False
    open(path, "w", encoding="utf-8").write(text.replace(old, new, 1))
    return True

def fix_pm_debug(d):
    p = os.path.join(d, "pm_debugging.c")
    text = open(p).read()
    old = """\tif (evdata && evdata->data && event == FB_EVENT_BLANK) {
\t\tblank = evdata->data;
\t\t/*pr_info("[PM_V] %s enter , blank=%d\\n", __func__, *blank);*/

\t\tif (*blank == FB_BLANK_UNBLANK) {
\t\t\t/*notes:update resume time,
\t\t\tindicate the LCD will turn on.*/
\t\t\tupdate_screenon_time(true);
\t\t} else if ((*blank == FB_BLANK_POWERDOWN) || (*blank == FB_BLANK_NORMAL)) {
\t\t\t/*notes:update suspend time,
\t\t\tindicate the LCD will turn off.*/
\t\t\tupdate_screenon_time(false);
\t\t}
\t}"""
    new = "#ifdef FB_EVENT_BLANK\n" + old + "\n#endif"
    if old in text:
        text = text.replace(old, new, 1)
    # Remove unused blank/evdata warnings if FB_EVENT_BLANK absent
    text = text.replace(
        "\tstruct fb_event *evdata = data;\n\tint *blank;",
        "#ifdef FB_EVENT_BLANK\n\tstruct fb_event *evdata = data;\n\tint *blank;\n#endif",
    )
    open(p, "w").write(text)

def fix_zte_power_supply(d, inc):
    # Adjust staged copy of zte_power_supply.h as well as zte_power_supply_core.c
    hdr = os.path.join(inc, "vendor/common/zte_power_supply.h")
    for p in (hdr, os.path.join(d, "zte_power_supply_core.c")):
        if not os.path.exists(p):
            continue
        text = open(p).read()
        text = text.replace(
            "struct power_supply_battery_ocv_table *\nzte_power_supply_find_ocv2cap_table",
            "const struct power_supply_battery_ocv_table *\nzte_power_supply_find_ocv2cap_table",
        )
        text = text.replace(
            "extern struct power_supply_battery_ocv_table *\nzte_power_supply_find_ocv2cap_table",
            "extern const struct power_supply_battery_ocv_table *\nzte_power_supply_find_ocv2cap_table",
        )
        text = text.replace(
            "zte_power_supply_ocv2cap_simple(struct power_supply_battery_ocv_table *table,",
            "zte_power_supply_ocv2cap_simple(const struct power_supply_battery_ocv_table *table,",
        )
        open(p, "w").write(text)

    core = os.path.join(d, "zte_power_supply_core.c")
    text = open(core).read()
    # info->ocv_table[index] and info->resist_table are const pointers in 6.18
    text = text.replace(
        "\t\ttable = info->ocv_table[index] =\n\t\t\tdevm_kcalloc(&psy->dev, tab_len, sizeof(*table), GFP_KERNEL);\n\t\tif (!info->ocv_table[index]) {",
        "\t\ttable = devm_kcalloc(&psy->dev, tab_len, sizeof(*table), GFP_KERNEL);\n\t\tinfo->ocv_table[index] = table;\n\t\tif (!table) {",
    )
    text = text.replace(
        "\tresist_table = info->resist_table = devm_kcalloc(&psy->dev,\n\t\t\t\t\t\t\t info->resist_table_size,\n\t\t\t\t\t\t\t sizeof(*resist_table),\n\t\t\t\t\t\t\t GFP_KERNEL);\n\tif (!info->resist_table) {",
        "\tresist_table = devm_kcalloc(&psy->dev,\n\t\t\t\t    info->resist_table_size,\n\t\t\t\t    sizeof(*resist_table),\n\t\t\t\t    GFP_KERNEL);\n\tinfo->resist_table = resist_table;\n\tif (!resist_table) {",
    )
    text = text.replace(
        "\tstruct power_supply_battery_ocv_table *table;\n\tint table_len;\n\n\ttable = zte_power_supply_find_ocv2cap_table",
        "\tconst struct power_supply_battery_ocv_table *table;\n\tint table_len;\n\n\ttable = zte_power_supply_find_ocv2cap_table",
    )
    text = text.replace(
        "cfg->fwnode ? to_of_node(cfg->fwnode) : cfg->of_node;",
        "cfg->fwnode ? to_of_node(cfg->fwnode) : NULL;",
    )
    open(core, "w").write(text)

def fix_charger_policy_service(d):
    p = os.path.join(d, "charger_policy_service.c")
    text = open(p).read()
    text = text.replace(
        "enum alarmtimer_restart charger_policy_timeout_alarm_cb(",
        "void charger_policy_timeout_alarm_cb(",
    )
    text = text.replace("\t\treturn ALARMTIMER_RESTART;\n", "\t\treturn;\n")
    text = text.replace("\treturn ALARMTIMER_RESTART;\n", "\treturn;\n")
    text = text.replace("\tpolicy_psy_cfg.of_node = NULL;\n", "")
    text = text.replace("\tpolicy_psy_cfg.fwnode = of_fwnode_handle(NULL);\n", "\tpolicy_psy_cfg.fwnode = NULL;\n")
    open(p, "w").write(text)

def fix_zte_reboot_ext(d):
    p = os.path.join(d, "zte_reboot_ext.c")
    text = open(p).read()
    text = text.replace(
        "extern u8 get_ss_panic_buf_byte(void);  // defined in qcom_q6v5 ko\n",
        "#ifdef HAVE_Q6V5_ZTE_PANIC_BYTE\nextern u8 get_ss_panic_buf_byte(void);\n#else\nstatic inline u8 get_ss_panic_buf_byte(void) { return 0x39; }\n#endif\n",
    )
    open(p, "w").write(text)

def fix_zte_fingerprint(d):
    gf = os.path.join(d, "gf_spi.c")
    text = open(gf).read()
    text = text.replace(
        "static struct wakeup_source fp_wakelock;",
        "static struct wakeup_source *fp_wakelock;",
    )
    text = text.replace(
        "__pm_wakeup_event(&fp_wakelock,",
        "if (fp_wakelock)\n\t\t__pm_wakeup_event(fp_wakelock,",
    )
    text = text.replace(
        "\twakeup_source_add(&fp_wakelock);",
        '\tfp_wakelock = wakeup_source_register(NULL, "fp_wakelock");',
    )
    text = text.replace(
        "\twakeup_source_remove(&fp_wakelock);",
        "\twakeup_source_unregister(fp_wakelock);\n\tfp_wakelock = NULL;",
    )
    text = text.replace(
        "#elif defined(USE_PLATFORM_BUS)\nstatic int gf_remove(struct platform_device *pdev)\n#endif",
        "#elif defined(USE_PLATFORM_BUS)\nstatic void gf_remove(struct platform_device *pdev)\n#endif",
    )
    # Match return 0; at end of gf_remove when USE_PLATFORM_BUS
    text = text.replace(
        "\tfb_unregister_client(&gf_dev->notifier);\n\tmutex_unlock(&device_list_lock);\n\n\treturn 0;\n}",
        "\tfb_unregister_client(&gf_dev->notifier);\n\tmutex_unlock(&device_list_lock);\n#if defined(USE_SPI_BUS)\n\treturn 0;\n#endif\n}",
    )
    open(gf, "w").write(text)

    nl = os.path.join(d, "netlink.c")
    replace_exact(nl, "\tnetlink_cfg.cb_mutex = NULL;\n", "")

def fix_zte_tpd(d):
    p = os.path.join(d, "ztp_ufp.c")
    text = open(p).read()
    text = text.replace(
        "struct wakeup_source tp_wakeup;",
        "struct wakeup_source *tp_wakeup;",
    )
    text = text.replace(
        "__pm_wakeup_event(&tp_wakeup, 2000);",
        "if (tp_wakeup)\n                __pm_wakeup_event(tp_wakeup, 2000);",
    )
    text = text.replace(
        "        wakeup_source_add(&tp_wakeup);",
        '        tp_wakeup = wakeup_source_register(NULL, "tp_wakeup");',
    )
    text = text.replace(
        "\twakeup_source_remove(&tp_wakeup);",
        "\twakeup_source_unregister(tp_wakeup);\n\ttp_wakeup = NULL;",
    )
    open(p, "w").write(text)

def fix_qti_battery_charger(d):
    p = os.path.join(d, "qti_battery_charger.c")
    text = open(p).read()
    old = """static enum power_supply_usb_type usb_psy_supported_types[] = {
\tPOWER_SUPPLY_USB_TYPE_UNKNOWN,
\tPOWER_SUPPLY_USB_TYPE_SDP,
\tPOWER_SUPPLY_USB_TYPE_DCP,
\tPOWER_SUPPLY_USB_TYPE_CDP,
\tPOWER_SUPPLY_USB_TYPE_ACA,
\tPOWER_SUPPLY_USB_TYPE_C,
\tPOWER_SUPPLY_USB_TYPE_PD,
\tPOWER_SUPPLY_USB_TYPE_PD_DRP,
\tPOWER_SUPPLY_USB_TYPE_PD_PPS,
\tPOWER_SUPPLY_USB_TYPE_APPLE_BRICK_ID,
};

static struct power_supply_desc usb_psy_desc = {
\t.name\t\t\t= "usb",
\t.type\t\t\t= POWER_SUPPLY_TYPE_USB,
\t.properties\t\t= usb_props,
\t.num_properties\t\t= ARRAY_SIZE(usb_props),
\t.get_property\t\t= usb_psy_get_prop,
\t.set_property\t\t= usb_psy_set_prop,
\t.usb_types\t\t= usb_psy_supported_types,
\t.num_usb_types\t\t= ARRAY_SIZE(usb_psy_supported_types),
\t.property_is_writeable\t= usb_psy_prop_is_writeable,
};"""
    new = """static struct power_supply_desc usb_psy_desc = {
\t.name\t\t\t= "usb",
\t.type\t\t\t= POWER_SUPPLY_TYPE_USB,
\t.properties\t\t= usb_props,
\t.num_properties\t\t= ARRAY_SIZE(usb_props),
\t.get_property\t\t= usb_psy_get_prop,
\t.set_property\t\t= usb_psy_set_prop,
\t.usb_types\t\t= BIT(POWER_SUPPLY_USB_TYPE_UNKNOWN) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_SDP) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_DCP) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_CDP) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_ACA) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_C) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_PD) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_PD_DRP) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_PD_PPS) |
\t\t\t\t  BIT(POWER_SUPPLY_USB_TYPE_APPLE_BRICK_ID),
\t.property_is_writeable\t= usb_psy_prop_is_writeable,
};"""
    if old in text:
        text = text.replace(old, new, 1)
    open(p, "w").write(text)

HANDLERS = {
    "pm_debug": lambda d, inc: fix_pm_debug(d),
    "zte_power_supply": fix_zte_power_supply,
    "charger_policy_service": lambda d, inc: fix_charger_policy_service(d),
    "zte_reboot_ext": lambda d, inc: fix_zte_reboot_ext(d),
    "zte_fingerprint": lambda d, inc: fix_zte_fingerprint(d),
    "zte_tpd": lambda d, inc: fix_zte_tpd(d),
    "qti_battery_charger": lambda d, inc: fix_qti_battery_charger(d),
}

def main():
    mod, d, inc = sys.argv[1], sys.argv[2], sys.argv[3]
    fn = HANDLERS.get(mod)
    if fn:
        fn(d, inc)

if __name__ == "__main__":
    main()
