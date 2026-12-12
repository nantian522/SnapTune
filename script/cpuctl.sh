#!/system/bin/sh
# CPU/GPU 频率与调度器控制
C=/sys/devices/system/cpu/cpufreq
S0=$C/policy0   # 小核 0-2
S3=$C/policy3   # 中核 3-6
S7=$C/policy7   # 大核 7
G=/sys/class/kgsl/kgsl-3d0/devfreq

pick() { case "$1" in 0) echo "$S0";; 3) echo "$S3";; 7) echo "$S7";; *) echo "";; esac; }

set_cpu() {
    # 解除温控对该簇的限制
    for c in /sys/class/thermal/cooling_device*; do
        case "$(cat "$c/type" 2>/dev/null)" in
            cpufreq-cpu*|cpu[0-9]*) echo 0 > "$c/cur_state" 2>/dev/null ;;
        esac
    done
    # 部分机型把节点锁成只读、且 boost 关闭时高频档不可用
    chmod 644 "$1/scaling_max_freq" 2>/dev/null
    chmod 644 "$1/scaling_min_freq" 2>/dev/null
    echo 1 > /sys/devices/system/cpu/cpufreq/boost 2>/dev/null
    echo 100 > /sys/module/perfmgr/parameters/max_freq_limit_level 2>/dev/null
    echo "$3" > "$1/scaling_max_freq" 2>/dev/null
    echo "$2" > "$1/scaling_min_freq" 2>/dev/null
}
set_gov() { echo "$2" > "$1/scaling_governor" 2>/dev/null; }
set_gpu() {
    # 解除温控对 GPU 的限制（按 cooling device 类型匹配，避免硬编码编号）
    for c in /sys/class/thermal/cooling_device*; do
        case "$(cat "$c/type" 2>/dev/null)" in
            gpu*) echo 0 > "$c/cur_state" 2>/dev/null ;;
        esac
    done
    chmod 644 "$G/max_freq" 2>/dev/null
    chmod 644 "$G/min_freq" 2>/dev/null
    echo "$2" > "$G/max_freq" 2>/dev/null
    echo "$1" > "$G/min_freq" 2>/dev/null
}

status() {
    local i=0 p n
    for p in "$S0" "$S3" "$S7"; do
        case "$i" in
            0) n=0 ;;
            1) n=3 ;;
            2) n=7 ;;
        esac
        echo "C$n=$(cat $p/scaling_cur_freq 2>/dev/null)/$(cat $p/scaling_min_freq 2>/dev/null)/$(cat $p/scaling_max_freq 2>/dev/null)/$(cat $p/scaling_governor 2>/dev/null)"
        i=$((i+1))
    done
    echo "GPU=$(cat $G/cur_freq 2>/dev/null)/$(cat $G/min_freq 2>/dev/null)/$(cat $G/max_freq 2>/dev/null)/$(cat $G/governor 2>/dev/null)"
}

preset() {
    case "$1" in
        powersave)
            set_cpu "$S0" 307200 1113600; set_cpu "$S3" 499200 1401600; set_cpu "$S7" 595200 1478400
            set_gpu 220000000 348000000
            set_gov "$S0" schedutil; set_gov "$S3" schedutil; set_gov "$S7" schedutil ;;
        balance)
            set_cpu "$S0" 307200 1670400; set_cpu "$S3" 499200 2054400; set_cpu "$S7" 595200 2227200
            set_gpu 220000000 475000000
            set_gov "$S0" schedutil; set_gov "$S3" schedutil; set_gov "$S7" schedutil ;;
        performance)
            set_cpu "$S0" 1228800 2016000; set_cpu "$S3" 1056000 2707200; set_cpu "$S7" 1593600 2956800
            set_gpu 401000000 615000000
            set_gov "$S0" schedutil; set_gov "$S3" schedutil; set_gov "$S7" schedutil ;;
        crazy)
            set_cpu "$S0" 2016000 2016000; set_cpu "$S3" 2707200 2707200; set_cpu "$S7" 2956800 2956800
            set_gpu 680000000 680000000
            set_gov "$S0" performance; set_gov "$S3" performance; set_gov "$S7" performance ;;
        *) echo "UNKNOWN_PRESET"; return 1 ;;
    esac
    status
}

case "$1" in
    status) status ;;
    preset) preset "$2" ;;
    cpu)
        P=$(pick "$2")
        [ -z "$P" ] && { echo "BAD_CLUSTER"; exit 1; }
        set_cpu "$P" "$3" "$4"; status ;;
    gov)
        P=$(pick "$2")
        [ -z "$P" ] && { echo "BAD_CLUSTER"; exit 1; }
        set_gov "$P" "$3"; status ;;
    gpu) set_gpu "$2" "$3"; status ;;
    freqs)
        P=$(pick "$1")
        [ -z "$P" ] && { echo ""; exit 1; }
        cat "$P/scaling_available_frequencies" 2>/dev/null
        echo "---"
        cat "$P/scaling_available_governors" 2>/dev/null
        ;;
    gpufreqs)
        cat /sys/class/kgsl/kgsl-3d0/gpu_available_frequencies 2>/dev/null
        ;;
    *)
        echo "用法: cpuctl.sh {status|preset <m>|cpu <c> <min> <max>|gov <c> <g>|gpu <min> <max>|freqs <c>|gpufreqs}"
        ;;
esac
