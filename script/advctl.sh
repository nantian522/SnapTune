#!/system/bin/sh
# 高级参数控制（perfmgr / limit_level / thermal_pwrlevel）
# 警告：关闭 perfmgr 会让 kgsl 失去温控更新源，高负载可能严重过热

P_ENABLE=/sys/module/perfmgr/parameters/perfmgr_enable
P_LIMIT=/sys/module/perfmgr/parameters/max_freq_limit_level
K_PWR=/sys/class/kgsl/kgsl-3d0/thermal_pwrlevel
K_TEMP=/sys/class/kgsl/kgsl-3d0/temp
K_CLK=/sys/class/kgsl/kgsl-3d0/clock_mhz

status() {
    local t p e l c
    e=$(cat "$P_ENABLE" 2>/dev/null)
    l=$(cat "$P_LIMIT" 2>/dev/null)
    p=$(cat "$K_PWR" 2>/dev/null)
    t=$(cat "$K_TEMP" 2>/dev/null)
    c=$(cat "$K_CLK" 2>/dev/null)
    echo "PERFMGR=$e"
    echo "LIMIT=$l"
    echo "PWRLEVEL=$p"
    echo "TEMP=$t"
    echo "CLK=$c"
}

case "$1" in
    status) status ;;
    perfmgr)
        case "$2" in
            0|1) echo "$2" > "$P_ENABLE" 2>/dev/null ;;
            *) echo "参数只能是 0 或 1"; exit 1 ;;
        esac
        status
        ;;
    limit)
        case "$2" in
            ''|*[!0-9]*) echo "参数必须是数字"; exit 1 ;;
        esac
        echo "$2" > "$P_LIMIT" 2>/dev/null
        status
        ;;
    pwr)
        case "$2" in
            [0-7]) echo "$2" > "$K_PWR" 2>/dev/null ;;
            *) echo "参数只能是 0-7"; exit 1 ;;
        esac
        status
        ;;
    *)
        echo "用法: advctl.sh {status|perfmgr 0/1|limit <数字>|pwr <0-7>}"
        ;;
esac
