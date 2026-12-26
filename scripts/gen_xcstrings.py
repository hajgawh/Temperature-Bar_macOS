#!/usr/bin/env python3
"""生成 Support/Localizable.xcstrings（源语言 zh-Hans，附英文翻译）。
新增界面文字时在 STRINGS 里加一行，然后运行：python3 scripts/gen_xcstrings.py
"""
import json
import pathlib

STRINGS = {
    "显示 Battery 1": "Show Battery 1",
    "显示 Battery 2": "Show Battery 2",
    "两者取最大值": "Show the Higher of Both",
    "显示温度数值": "Show Temperature Value",
    "登录时自动启动": "Launch at Login",
    "登录时自动启动（待批准）": "Launch at Login (Needs Approval)",
    "设置…": "Settings…",
    "退出 Temperature Bar": "Quit Temperature Bar",
    "不可用": "Unavailable",
    "Battery 1（TB1T）：%@": "Battery 1 (TB1T): %@",
    "Battery 2（TB2T）：%@": "Battery 2 (TB2T): %@",
    "电池包（IORegistry）：%@": "Battery Pack (IORegistry): %@",
    "（SMC 不可用，使用 IORegistry 数据）": "(SMC unavailable, using IORegistry data)",
    "电池温度：%@": "Battery temperature: %@",
    "需要在系统设置中批准": "Approval Required",
    "请在「系统设置 › 通用 › 登录项」中允许 Temperature Bar 在登录时启动。":
        "Allow Temperature Bar to open at login in System Settings › General › Login Items.",
    "打开系统设置": "Open System Settings",
    "取消": "Cancel",
    "无法更改登录项": "Couldn't Change Login Item",
    "好": "OK",
    "最近 30 分钟": "Last 30 Minutes",
    "正在收集数据…": "Collecting data…",
    "整机功耗": "System Total",
    "充电中": "Charging",
    "已接电，未充电": "Plugged in, not charging",
    "电池供电": "On battery",
    "充电状态未知": "Charging status unknown",
    "导出最近 30 分钟…": "Export Last 30 Minutes…",
    "开始连续记录…": "Start Continuous Recording…",
    "停止连续记录": "Stop Continuous Recording",
    "无法写入 CSV 文件": "Couldn’t Write CSV File",
    "此文件正在记录中，请选择其他文件名。": "Recording to this file. Choose a different name.",
    "时间": "Time",
    "温度": "Temperature",
    "爆表": "Critical",
    "Temperature Bar 设置": "Temperature Bar Settings",
    "通用": "General",
    "数据源": "Data Source",
    "刷新间隔": "Refresh Interval",
    "%lld 秒": "%lld s",
    "平滑读数": "Smooth Readings",
    "外观": "Appearance",
    "温度单位": "Temperature Unit",
    "摄氏度 (°C)": "Celsius (°C)",
    "华氏度 (°F)": "Fahrenheit (°F)",
    "配色方案": "Color Scheme",
    "标准": "Standard",
    "色弱友好": "Color-Blind Friendly",
    "温度阈值（°C）": "Thresholds (°C)",
    "进度条起点": "Bar Start",
    "偏热起点": "Warm From",
    "过热起点": "Hot From",
    "爆表（占满）": "Critical (Full Bar)",
    "恢复默认": "Restore Defaults",
    "降温时需比阈值低 0.3 °C 才会退档，避免在边界来回闪烁。":
        "When cooling, a level is left only 0.3 °C below its threshold to avoid flickering at the boundary.",
}


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


catalog = {
    "sourceLanguage": "zh-Hans",
    "strings": {
        key: {"localizations": {"en": unit(en), "zh-Hans": unit(key)}}
        for key, en in sorted(STRINGS.items())
    },
    "version": "1.0",
}

out = pathlib.Path(__file__).resolve().parent.parent / "Support" / "Localizable.xcstrings"
out.write_text(json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(f"wrote {out} ({len(STRINGS)} strings)")
