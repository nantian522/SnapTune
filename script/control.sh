#!/system/bin/sh
MODDIR=/data/adb/modules/fps144
BIN="$MODDIR/bin"
export LD_LIBRARY_PATH=/system/lib64

do_enable() {
    resetprop ro.surface_flinger.enable_frame_rate_override true
    killall surfaceflinger 2>/dev/null
    sleep 4
}

do_mode() {
    [ -x "$BIN/scenetool" ] || { echo "scenetool 缺失"; return 1; }
    "$BIN/scenetool" mode "$1"
}

do_fps() {
    [ -x "$BIN/scenetool" ] || { echo "scenetool 缺失"; return 1; }
    "$BIN/scenetool" fps "$1" "$2"
}

status() {
    local en mode ov
    en=$(getprop ro.surface_flinger.enable_frame_rate_override)
    mode=$(dumpsys SurfaceFlinger 2>/dev/null | grep -m1 'activeMode=' | grep -oE 'vsyncRate=[0-9.]+')
    ov=$(dumpsys SurfaceFlinger 2>/dev/null | grep -A3 'FrameRateOverrides=' | grep -oE '\{[0-9]+, [0-9.]+ Hz\}' | tr '\n' ' ')
    echo "ENABLE=$en"
    echo "MODE=$mode"
    echo "OVERRIDE=$ov"
    echo "AUTO=$([ -f "$MODDIR/auto_144" ] && echo on || echo off)"
    if [ -s "$BIN/binder13" ] && [ -x "$BIN/scenetool" ]; then
        echo "SCENE=ready"
    else
        echo "SCENE=missing"
    fi
}

case "$1" in
    status) status ;;
    enable) do_enable; status ;;
    on)
        if [ ! -s "$BIN/binder13" ]; then
            echo "ERROR=SCENE_MISSING"
            echo "帧率功能需要 Scene。请安装 com.omarea.vtools 后重新刷入模块。"
            exit 1
        fi
        [ "$(getprop ro.surface_flinger.enable_frame_rate_override)" != "true" ] && do_enable
        do_mode 1
        [ -n "$2" ] && do_fps "$2" 144.0
        status
        ;;
    off)
        do_mode 0
        status
        ;;
    auto)
        case "$2" in
            on)  touch "$MODDIR/auto_144"; echo "AUTO=on" ;;
            off) rm -f "$MODDIR/auto_144"; echo "AUTO=off" ;;
            *)   echo "用法: control.sh auto on|off" ;;
        esac
        ;;
    uid)
        [ -n "$2" ] && stat -c %u "/data/data/$2" 2>/dev/null || echo "缺少包名"
        ;;
    apps)
        pm list packages -3 2>/dev/null | sed 's/package://' | sort | head -60
        ;;
    *)
        echo "用法: control.sh {status|enable|on [uid]|off|auto on|off|uid <包名>|apps}"
        ;;
esac
