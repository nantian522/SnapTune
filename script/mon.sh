#!/system/bin/sh
# SnapTune Monitor - CPU/GPU 档位实时监测
#
# 用法:
#   sh mon.sh              每秒刷新
#   sh mon.sh 0.5          0.5 秒刷新
#   sh mon.sh --once       只输出一次
#   sh mon.sh --no-color   禁用颜色（供 WebUI 抓取）
#
# 直接以 root 运行，或由普通用户运行（自动通过 su 读取 sysfs）

INTERVAL=1
ONCE=0
NOCOLOR=0
for a in "$@"; do
    case "$a" in
        --once) ONCE=1 ;;
        --no-color) NOCOLOR=1 ;;
        *[0-9]*) INTERVAL="$a" ;;
    esac
done

STATE_SCRIPT='C=/sys/devices/system/cpu/cpufreq
G=/sys/class/kgsl/kgsl-3d0
D=/data/adb/modules/fps144
for i in 0 3 7; do
    p=$C/policy$i
    echo "C${i}CUR=$(cat $p/scaling_cur_freq 2>/dev/null)"
    echo "C${i}MIN=$(cat $p/scaling_min_freq 2>/dev/null)"
    echo "C${i}MAX=$(cat $p/scaling_max_freq 2>/dev/null)"
    echo "C${i}GOV=$(cat $p/scaling_governor 2>/dev/null)"
done
echo "GUCUR=$(cat $G/devfreq/cur_freq 2>/dev/null)"
echo "GUMIN=$(cat $G/devfreq/min_freq 2>/dev/null)"
echo "GUMAX=$(cat $G/devfreq/max_freq 2>/dev/null)"
echo "GUGOV=$(cat $G/devfreq/governor 2>/dev/null)"
echo "GUTEMP=$(cat $G/temp 2>/dev/null)"
echo "GUBUSY=$(cat $G/gpu_busy_percentage 2>/dev/null | tr -d " %")"
CPUTEMP=$(for z in /sys/class/thermal/thermal_zone*; do
    t=$(cat "$z/type" 2>/dev/null)
    case "$t" in
        cpuss-*|cpu-1-*) cat "$z/temp" 2>/dev/null ;;
    esac
done | sort -n | tail -1)
echo "CPUTEMP=$CPUTEMP"
echo "HAL=$(getprop init.svc.android.thermal-hal 2>/dev/null)"
echo "PWR=$(cat $G/thermal_pwrlevel 2>/dev/null)"
[ -f "$D/turbo.flag" ] && echo "TURBO=on" || echo "TURBO=off"
[ -f "$D/thermal_off.flag" ] && echo "THERM=off" || echo "THERM=on"
PID=$(cat "$D/turbo.pid" 2>/dev/null)
if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then echo "TURBD=running"; else echo "TURBD=stopped"; fi'

read_state() {
    if [ "$(id -u 2>/dev/null)" = "0" ]; then
        sh -c "$STATE_SCRIPT" 2>/dev/null
    elif command -v su >/dev/null 2>&1; then
        su -c "$STATE_SCRIPT" 2>/dev/null
    else
        sh -c "$STATE_SCRIPT" 2>/dev/null
    fi
}

# ── 颜色 ──
if [ "$NOCOLOR" = "1" ]; then
    R=''; G=''; Y=''; B=''; M=''; CY=''; DIM=''; BOLD=''; N=''
else
    R=$(printf '\033[31m'); G=$(printf '\033[32m'); Y=$(printf '\033[33m')
    B=$(printf '\033[34m'); M=$(printf '\033[35m'); CY=$(printf '\033[36m')
    DIM=$(printf '\033[2m'); BOLD=$(printf '\033[1m'); N=$(printf '\033[0m')
fi

ghz() { awk -v v="${1:-0}" 'BEGIN{ if (v+0 <= 0) printf "-"; else printf "%.2f", v/1000000 }'; }
mhz() { awk -v v="${1:-0}" 'BEGIN{ if (v+0 <= 0) printf "-"; else printf "%.0f", v/1000000 }'; }
degc() { awk -v v="${1:-0}" 'BEGIN{ if (v+0 <= 0) printf "-"; else printf "%.1f", v/1000 }'; }

cpu_tier() {
    mn="${1:-0}"; mx="${2:-0}"
    [ "${mx:-0}" -le 0 ] 2>/dev/null && { echo "未知"; return; }
    pin=$((mx * 9 / 10))
    if [ "$mx" -ge 2600000 ] && [ "$mn" -ge "$pin" ]; then echo "极速"; return; fi
    if [ "$mx" -ge 2600000 ]; then echo "性能"; return; fi
    if [ "$mx" -ge 2000000 ]; then echo "均衡"; return; fi
    echo "省电"
}

gpu_tier() {
    mx="${1:-0}"
    [ "${mx:-0}" -le 0 ] 2>/dev/null && { echo "未知"; return; }
    if [ "$mx" -ge 680000000 ]; then echo "极速"; return; fi
    if [ "$mx" -ge 615000000 ]; then echo "性能"; return; fi
    if [ "$mx" -ge 475000000 ]; then echo "均衡"; return; fi
    echo "省电"
}

tier_color() {
    case "$1" in
        极速) printf '%s' "$R$BOLD" ;;
        性能) printf '%s' "$M$BOLD" ;;
        均衡) printf '%s' "$G" ;;
        省电) printf '%s' "$B" ;;
        *)    printf '%s' "$DIM" ;;
    esac
}

bar() {
    pct="${1:-0}"; width="${2:-20}"; fill=0; out=""; i=0
    [ "$pct" -gt 100 ] 2>/dev/null && pct=100
    [ "$pct" -lt 0 ] 2>/dev/null && pct=0
    fill=$((pct * width / 100))
    while [ "$i" -lt "$width" ]; do
        if [ "$i" -lt "$fill" ]; then out="$out█"; else out="$out░"; fi
        i=$((i + 1))
    done
    printf '%s' "$out"
}

load_state() {
    C0CUR=0; C0MIN=0; C0MAX=0; C0GOV=?
    C3CUR=0; C3MIN=0; C3MAX=0; C3GOV=?
    C7CUR=0; C7MIN=0; C7MAX=0; C7GOV=?
    GUCUR=0; GUMIN=0; GUMAX=0; GUGOV=?
    GUTEMP=0; GUBUSY=0; CPUTEMP=0; PWR=?
    TURBO=?; THERM=?; TURBD=?; HAL=?
    while IFS='=' read -r k v; do
        case "$k" in
            C0CUR) C0CUR=$v ;; C0MIN) C0MIN=$v ;; C0MAX) C0MAX=$v ;; C0GOV) C0GOV=$v ;;
            C3CUR) C3CUR=$v ;; C3MIN) C3MIN=$v ;; C3MAX) C3MAX=$v ;; C3GOV) C3GOV=$v ;;
            C7CUR) C7CUR=$v ;; C7MIN) C7MIN=$v ;; C7MAX) C7MAX=$v ;; C7GOV) C7GOV=$v ;;
            GUCUR) GUCUR=$v ;; GUMIN) GUMIN=$v ;; GUMAX) GUMAX=$v ;; GUGOV) GUGOV=$v ;;
            GUTEMP) GUTEMP=$v ;; GUBUSY) GUBUSY=$v ;; CPUTEMP) CPUTEMP=$v ;;
            PWR) PWR=$v ;; TURBO) TURBO=$v ;; THERM) THERM=$v ;;
            TURBD) TURBD=$v ;; HAL) HAL=$v ;;
        esac
    done <<EOF
$(read_state)
EOF
}

render() {
    load_state

    ct=$(cpu_tier "$C7MIN" "$C7MAX")
    gt=$(gpu_tier "$GUMAX")

    if [ "$GUTEMP" -ge 80000 ] 2>/dev/null; then tcol="$R$BOLD"
    elif [ "$GUTEMP" -ge 70000 ] 2>/dev/null; then tcol="$Y"
    else tcol="$G"; fi

    if [ "$CPUTEMP" -ge 85000 ] 2>/dev/null; then ctcol="$R$BOLD"
    elif [ "$CPUTEMP" -ge 75000 ] 2>/dev/null; then ctcol="$Y"
    else ctcol="$G"; fi

    if [ "$TURBO" = on ]; then tbtxt="${R}${BOLD}ON${N}"; else tbtxt="${DIM}OFF${N}"; fi
    if [ "$THERM" = off ]; then thtxt="${Y}禁用${N}"; else thtxt="${G}启用${N}"; fi
    if [ "$TURBD" = running ]; then dmtxt="${G}运行中${N}"; else dmtxt="${DIM}停止${N}"; fi
    case "$HAL" in
        running) haltxt="${G}运行${N}" ;;
        stopped) haltxt="${Y}停止${N}" ;;
        *)       haltxt="${DIM}—${N}" ;;
    esac
    if [ "$PWR" = 0 ]; then pwrtxt="${G}满频${N}"; else pwrtxt="${Y}已降档${N}"; fi

    sep="${DIM}────────────────────────────────────────────────${N}"

    printf '%s%sSnapTune Monitor%s   %s%s%s\n' "$BOLD" "$CY" "$N" "$DIM" "$(date '+%H:%M:%S')" "$N"
    printf '档位  CPU %s%s%s   GPU %s%s%s\n' \
        "$(tier_color "$ct")" "$ct" "$N" "$(tier_color "$gt")" "$gt" "$N"
    printf '状态  火力全开 %s   温控 %s   守护 %s   HAL %s\n' "$tbtxt" "$thtxt" "$dmtxt" "$haltxt"
    printf '%s\n' "$sep"
    printf '核簇   当前     范围            调度器\n'
    printf '%-6s %7s  %-15s %s\n' "CPU0-2" "$(ghz "$C0CUR")G" "[$(ghz "$C0MIN")~$(ghz "$C0MAX")]" "$C0GOV"
    printf '%-6s %7s  %-15s %s\n' "CPU3-6" "$(ghz "$C3CUR")G" "[$(ghz "$C3MIN")~$(ghz "$C3MAX")]" "$C3GOV"
    printf '%-6s %7s  %-15s %s\n' "CPU7"   "$(ghz "$C7CUR")G" "[$(ghz "$C7MIN")~$(ghz "$C7MAX")]" "$C7GOV"
    printf '%-6s %7s  %-15s %s\n' "GPU"    "$(mhz "$GUCUR")M" "[$(mhz "$GUMIN")~$(mhz "$GUMAX")]" "$GUGOV"
    printf '%s\n' "$sep"
    printf 'GPU 负载 %s%3s%%%s %s%s%s\n' "$DIM" "$GUBUSY" "$N" "$CY" "$(bar "$GUBUSY" 22)" "$N"
    printf 'GPU 温度 %s%s°C%s   温控档位 %s   %s\n' "$tcol" "$(degc "$GUTEMP")" "$N" "$PWR" "$pwrtxt"

    throt=""
    if [ "$C7MAX" -lt 2000000 ] 2>/dev/null; then throt="  ${Y}⚠ 温控压制中${N}"; fi
    printf 'CPU 温度 %s%s°C%s   大核上限 %s%sG%s%s\n' \
        "$ctcol" "$(degc "$CPUTEMP")" "$N" "$CY" "$(ghz "$C7MAX")" "$N" "$throt"

    [ "$ONCE" = "1" ] || printf '%s刷新 %ss · Ctrl+C 退出%s\n' "$DIM" "$INTERVAL" "$N"
}

if [ "$ONCE" = "1" ]; then
    render
    exit 0
fi

trap 'printf "\033[0m\033[?25h"; exit 0' INT TERM
printf '\033[2J\033[?25l'
while :; do
    printf '\033[H'
    render
    printf '\033[J'
    sleep "$INTERVAL" 2>/dev/null || sleep 1
done
