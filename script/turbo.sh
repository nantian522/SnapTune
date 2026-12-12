#!/system/bin/sh
# SnapTune 火力全开
# 开启后：关闭内核/系统温控 + CPU/GPU 锁最高 + 0.2s 守护，掉频立即拉回
MODDIR=/data/adb/modules/fps144
FLAG="$MODDIR/turbo.flag"
PIDF="$MODDIR/turbo.pid"
LOGF="$MODDIR/turbo.log"

C=/sys/devices/system/cpu/cpufreq
S0=$C/policy0
S3=$C/policy3
S7=$C/policy7
G=/sys/class/kgsl/kgsl-3d0
GD=$G/devfreq

is_brightness() {
    case "$1" in
        *backlight*|*brightness*|*panel*) return 0 ;;
    esac
    return 1
}

logline() {
    [ -d "$MODDIR" ] || return 0
    echo "$(date '+%m-%d %H:%M:%S') $*" >> "$LOGF" 2>/dev/null
    local n
    n=$(wc -l < "$LOGF" 2>/dev/null)
    case "$n" in ''|*[!0-9]*) return 0 ;; esac
    [ "$n" -gt 300 ] && tail -n 200 "$LOGF" > "$LOGF.t" 2>/dev/null && mv "$LOGF.t" "$LOGF"
}

top_freq() {
    # 注意：scaling_boost_frequencies（如 3.19G）是瞬时 boost 档，
    # 不能作为常驻 min/max，写进去会被内核回退；这里只取常规 OPP 的最高档。
    local f
    f=$(cat "$1/scaling_available_frequencies" 2>/dev/null | awk '{print $NF}')
    printf '%s' "$f"
}

top_gpu() {
    local f
    f=$(cat "$G/gpu_available_frequencies" 2>/dev/null | awk '{print $1}')
    printf '%s' "$f"
}

lock_thermal() {
    local c t n=0
    for c in /sys/class/thermal/cooling_device*; do
        t=$(cat "$c/type" 2>/dev/null)
        [ -z "$t" ] && continue
        is_brightness "$t" && continue
        echo 0 > "$c/cur_state" 2>/dev/null && n=$((n + 1))
    done
    printf '%s' "$n"
}

daemon_alive() {
    [ -f "$PIDF" ] || return 1
    local p
    p=$(cat "$PIDF" 2>/dev/null)
    case "$p" in ''|*[!0-9]*) return 1 ;; esac
    kill -0 "$p" 2>/dev/null
}

pin_limits() {
    local p f
    for p in "$S0" "$S3" "$S7"; do
        f=$(top_freq "$p")
        [ -z "$f" ] && continue
        echo "$f" > "$p/scaling_max_freq" 2>/dev/null
        echo "$f" > "$p/scaling_min_freq" 2>/dev/null
    done
}

stop_thermal_services() {
    # 用户态两层：小米温控守护 + Android 热管理 HAL
    stop mi_thermald 2>/dev/null
    killall mi_thermald 2>/dev/null
    stop android.thermal-hal 2>/dev/null
    logline "thermal services stopped"
}

start_thermal_services() {
    start android.thermal-hal 2>/dev/null
    start mi_thermald 2>/dev/null
    logline "thermal services started"
}

ensure_thermal_stopped() {
    [ "$(getprop init.svc.android.thermal-hal 2>/dev/null)" = "running" ] && stop android.thermal-hal 2>/dev/null
    [ "$(getprop init.svc.mi_thermald 2>/dev/null)" = "running" ] && stop mi_thermald 2>/dev/null
    pidof mi_thermald >/dev/null 2>&1 && killall mi_thermald 2>/dev/null
}

run_daemon() {
    local c0 c3 c7 gp cur i=0
    c0=$(top_freq "$S0"); c3=$(top_freq "$S3"); c7=$(top_freq "$S7"); gp=$(top_gpu)
    [ -z "$c0" ] && c0=2016000
    [ -z "$c3" ] && c3=2803200
    [ -z "$c7" ] && c7=3187200
    [ -z "$gp" ] && gp=680000000

    logline "daemon start: cpu=$c0/$c3/$c7 gpu=$gp"

    while [ -f "$FLAG" ]; do
        i=$((i + 1))

        cur=$(cat "$S0/scaling_max_freq" 2>/dev/null)
        [ -n "$cur" ] && [ "$cur" != "$c0" ] && echo "$c0" > "$S0/scaling_max_freq" 2>/dev/null
        cur=$(cat "$S3/scaling_max_freq" 2>/dev/null)
        [ -n "$cur" ] && [ "$cur" != "$c3" ] && echo "$c3" > "$S3/scaling_max_freq" 2>/dev/null
        cur=$(cat "$S7/scaling_max_freq" 2>/dev/null)
        [ -n "$cur" ] && [ "$cur" != "$c7" ] && echo "$c7" > "$S7/scaling_max_freq" 2>/dev/null

        cur=$(cat "$GD/max_freq" 2>/dev/null)
        [ -n "$cur" ] && [ "$cur" != "$gp" ] && echo "$gp" > "$GD/max_freq" 2>/dev/null

        # 每 5 次（约 1 秒）重压温控与下限
        if [ $((i % 5)) = 0 ]; then
            lock_thermal >/dev/null
            pin_limits
            echo 0 > "$G/thermal_pwrlevel" 2>/dev/null
            echo 1 > "$C/boost" 2>/dev/null
            echo 0 > /sys/module/perfmgr/parameters/perfmgr_enable 2>/dev/null
            echo 100 > /sys/module/perfmgr/parameters/max_freq_limit_level 2>/dev/null
            ensure_thermal_stopped
        fi

        sleep 0.2 2>/dev/null || sleep 1
    done

    logline "daemon stop"
}

enable() {
    local p f gp n
    touch "$FLAG"

    n=$(lock_thermal)
    stop_thermal_services
    echo 0 > /sys/module/perfmgr/parameters/perfmgr_enable 2>/dev/null
    echo 100 > /sys/module/perfmgr/parameters/max_freq_limit_level 2>/dev/null
    echo 1 > "$C/boost" 2>/dev/null

    for p in "$S0" "$S3" "$S7"; do
        chmod 644 "$p/scaling_max_freq" "$p/scaling_min_freq" 2>/dev/null
        f=$(top_freq "$p")
        if [ -n "$f" ]; then
            echo "$f" > "$p/scaling_max_freq" 2>/dev/null
            echo "$f" > "$p/scaling_min_freq" 2>/dev/null
        fi
        echo performance > "$p/scaling_governor" 2>/dev/null
    done

    chmod 644 "$GD/max_freq" "$GD/min_freq" 2>/dev/null
    gp=$(top_gpu)
    if [ -n "$gp" ]; then
        echo "$gp" > "$GD/max_freq" 2>/dev/null
        echo "$gp" > "$GD/min_freq" 2>/dev/null
    fi
    echo 0 > "$G/thermal_pwrlevel" 2>/dev/null

    if ! daemon_alive; then
        nohup sh "$0" _daemon >/dev/null 2>&1 &
        echo $! > "$PIDF"
    fi

    logline "enabled: thermal_locked=$n"
    status
}

disable() {
    local p
    rm -f "$FLAG"
    if [ -f "$PIDF" ]; then
        kill "$(cat "$PIDF" 2>/dev/null)" 2>/dev/null
        rm -f "$PIDF"
    fi

    for p in "$S0" "$S3" "$S7"; do
        echo schedutil > "$p/scaling_governor" 2>/dev/null
        echo "$(cat "$p/cpuinfo_min_freq" 2>/dev/null)" > "$p/scaling_min_freq" 2>/dev/null
        echo "$(cat "$p/cpuinfo_max_freq" 2>/dev/null)" > "$p/scaling_max_freq" 2>/dev/null
    done

    echo 220000000 > "$GD/min_freq" 2>/dev/null
    echo "$(cat "$G/max_gpuclk" 2>/dev/null)" > "$GD/max_freq" 2>/dev/null
    echo 1 > /sys/module/perfmgr/parameters/perfmgr_enable 2>/dev/null
    echo 33 > /sys/module/perfmgr/parameters/max_freq_limit_level 2>/dev/null

    start_thermal_services
    sleep 2

    logline "disabled"
    status
}

status() {
    # 自愈：标记还在但守护挂了，自动拉起
    if [ -f "$FLAG" ] && ! daemon_alive; then
        nohup sh "$0" _daemon >/dev/null 2>&1 &
        echo $! > "$PIDF"
        logline "daemon self-heal"
    fi
    if [ -f "$FLAG" ]; then echo "TURBO=on"; else echo "TURBO=off"; fi
    if daemon_alive; then echo "DAEMON=running"; else echo "DAEMON=stopped"; fi
    echo "CPU=$(cat "$S0/scaling_max_freq" 2>/dev/null)/$(cat "$S3/scaling_max_freq" 2>/dev/null)/$(cat "$S7/scaling_max_freq" 2>/dev/null)"
    echo "GPU=$(cat "$GD/max_freq" 2>/dev/null)"
    echo "HAL=$(getprop init.svc.android.thermal-hal 2>/dev/null)"
    echo "TEMP=$(cat "$G/temp" 2>/dev/null)"
    echo "BUSY=$(cat "$G/gpu_busy_percentage" 2>/dev/null)"
}

case "$1" in
    on) enable ;;
    off) disable ;;
    status) status ;;
    _daemon) run_daemon ;;
    *) echo "用法: turbo.sh {on|off|status}" ;;
esac
