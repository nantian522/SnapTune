#!/system/bin/sh
# SnapTune 安装脚本：高通校验 + Scene 检测提取 + 权限设置

SOC=$(getprop ro.board.platform 2>/dev/null)
HW=$(getprop ro.hardware 2>/dev/null)
CHIP=$(getprop ro.soc.model 2>/dev/null)

ui_print "─────────────────────────────"
ui_print " SnapTune 骁龙性能面板"
ui_print "─────────────────────────────"
ui_print "SoC: ${SOC:-未知} / ${HW:-未知} / ${CHIP:-未知}"

case "$SOC" in
    msm*|sm*|kalama*|taro*|crow*|pineapple*|sun*|kona*|lahaina*|waipio*|cape*|ukee*|parrot*)
        ui_print "✓ 检测到高通平台" ;;
    "")
        ui_print "! 无法读取 SoC，按高通设备继续（风险自负）" ;;
    *)
        ui_print "✗ 非高通平台（${SOC}）"
        abort "安装已中止：SnapTune 仅支持高通骁龙设备" ;;
esac

# ── 从 Scene 提取 binder 组件 ──
ui_print ""
ui_print "→ 检测 Scene (com.omarea.vtools)"
SCENE_APK=$(pm path com.omarea.vtools 2>/dev/null | sed 's/^package://' | head -1)
if [ -n "$SCENE_APK" ] && [ -f "$SCENE_APK" ]; then
    ui_print "  找到 Scene: $SCENE_APK"
    if command -v unzip >/dev/null 2>&1; then
        unzip -p "$SCENE_APK" assets/toolkit/binder13.so > "$MODPATH/bin/binder13" 2>/dev/null
    elif [ -x /data/adb/magisk/busybox ]; then
        /data/adb/magisk/busybox unzip -p "$SCENE_APK" assets/toolkit/binder13.so > "$MODPATH/bin/binder13" 2>/dev/null
    elif [ -x /data/adb/ksu/bin/busybox ]; then
        /data/adb/ksu/bin/busybox unzip -p "$SCENE_APK" assets/toolkit/binder13.so > "$MODPATH/bin/binder13" 2>/dev/null
    else
        ui_print "  ! 没有可用的 unzip，无法提取"
    fi

    if [ -s "$MODPATH/bin/binder13" ]; then
        chmod 755 "$MODPATH/bin/binder13"
        ui_print "  ✓ 已提取 binder13 组件"
    else
        ui_print "  ! 提取失败（可能是 Scene 版本结构不同）"
        ui_print "    帧率功能将不可用，其余功能正常"
    fi
else
    ui_print "  ! 未检测到 Scene"
    ui_print "    帧率控制（144Hz / per-app 覆盖）需要 Scene 提供 binder 组件"
    ui_print "    请先安装 Scene 后重新刷入本模块"
    ui_print "    其他功能（CPU/GPU/温控）不受影响"
fi

# ── 权限 ──
ui_print ""
ui_print "→ 设置可执行权限"
for f in bin/scenetool post-fs-data.sh service.sh \
         script/control.sh script/cpuctl.sh script/thermalctl.sh script/advctl.sh script/turbo.sh script/mon.sh; do
    chmod 755 "$MODPATH/$f" 2>/dev/null
done
[ -f "$MODPATH/bin/binder13" ] && chmod 755 "$MODPATH/bin/binder13" 2>/dev/null
ui_print "✓ 完成"

ui_print ""
ui_print "⚠ 本模块可解除温控保护，使用风险自负"
ui_print "⚠ 建议配合散热器，90°C 以上立即停止"
