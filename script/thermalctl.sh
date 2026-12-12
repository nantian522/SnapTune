#!/system/bin/sh
# 温控总开关：守护进程持续压制 cooling_device
# 注意：panel-backlight / brightness 类属于背光，不能动（否则黑屏）

MODDIR=/data/adb/modules/fps144
FLAG="$MODDIR/thermal_off.flag"
PIDF="$MODDIR/thermal_off.pid"

is_brightness() {
    case "$1" in
        *backlight*|*brightness*|*panel*) return 0 ;;
    esac
    return 1
}

apply_once() {
    local n=0
    for c in /sys/class/thermal/cooling_device*; do
        local t
        t=$(cat "$c/type" 2>/dev/null)
        [ -z "$t" ] && continue
        is_brightness "$t" && continue
        echo 0 > "$c/cur_state" 2>/dev/null && n=$((n + 1))
    done
    echo "$n"
}

daemon_alive() {
    [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null
}

start_daemon() {
    touch "$FLAG"
    if daemon_alive; then
        echo "守护已在运行"
        return 0
    fi
    # 用 setsid 脱离终端，防 SIGHUP
    nohup sh -c "
        while [ -f '$FLAG' ]; do
            for c in /sys/class/thermal/cooling_device*; do
                t=\$(cat \"\$c/type\" 2>/dev/null)
                case \"\$t\" in *backlight*|*brightness*|*panel*) continue ;; esac
                echo 0 > \"\$c/cur_state\" 2>/dev/null
            done
            sleep 2
        done
    " >/dev/null 2>&1 &
    echo $! > "$PIDF"
    echo "守护已启动 (pid=$(cat "$PIDF"))"
}

stop_daemon() {
    rm -f "$FLAG"
    if [ -f "$PIDF" ]; then
        kill "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null
        rm -f "$PIDF"
    fi
    echo "守护已停止"
}

status() {
    local total=0 off=0 active=""
    for c in /sys/class/thermal/cooling_device*; do
        local t s
        t=$(cat "$c/type" 2>/dev/null)
        s=$(cat "$c/cur_state" 2>/dev/null)
        [ -z "$t" ] && continue
        is_brightness "$t" && continue
        total=$((total + 1))
        if [ "$s" = "0" ]; then
            off=$((off + 1))
        else
            active="$active $t=$s"
        fi
    done
    if [ "$total" = "$off" ]; then
        echo "THERMAL=off"
    else
        echo "THERMAL=on"
    fi
    echo "TOTAL=$total"
    echo "OFF=$off"
    echo "ACTIVE=$active"
    if daemon_alive; then
        echo "DAEMON=running"
    else
        echo "DAEMON=stopped"
    fi
}

case "$1" in
    status) status ;;
    off)
        n=$(apply_once)
        start_daemon
        echo "已压制 $n 个温控设备"
        status
        ;;
    on)
        stop_daemon
        # 重启温控服务让它重新接管
        killall mi_thermald 2>/dev/null
        start android.thermal-hal 2>/dev/null
        start mi_thermald 2>/dev/null
        sleep 2
        status
        ;;
    daemon)
        case "$2" in
            start) start_daemon ;;
            stop) stop_daemon ;;
            *) echo "用法: thermalctl.sh daemon start|stop" ;;
        esac
        ;;
    *)
        echo "用法: thermalctl.sh {status|off|on|daemon start|stop}"
        ;;
esac
