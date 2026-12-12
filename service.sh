#!/system/bin/sh
MODDIR=${0%/*}
export LD_LIBRARY_PATH=/system/lib64

# 若 binder13 缺失，尝试从已安装的 Scene 提取
if [ ! -s "$MODDIR/bin/binder13" ]; then
    APK=$(pm path com.omarea.vtools 2>/dev/null | sed 's/^package://' | head -1)
    if [ -n "$APK" ] && [ -f "$APK" ]; then
        unzip -p "$APK" assets/toolkit/binder13.so > "$MODDIR/bin/binder13" 2>/dev/null
        if [ -s "$MODDIR/bin/binder13" ]; then
            chmod 755 "$MODDIR/bin/binder13"
            echo "$(date '+%Y-%m-%d %H:%M:%S') service: 已从 Scene 提取 binder13" >> "$MODDIR/log.txt"
        fi
    fi
fi

# 等待开机完成
n=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $n -lt 120 ]; do
    sleep 1; n=$((n + 1))
done
sleep 8

# 温控守护（若用户开启过禁用温控）
if [ -f "$MODDIR/thermal_off.flag" ] && [ -x "$MODDIR/script/thermalctl.sh" ]; then
    sh "$MODDIR/script/thermalctl.sh" daemon start >> "$MODDIR/log.txt" 2>&1
    echo "$(date '+%Y-%m-%d %H:%M:%S') service: thermal daemon restarted" >> "$MODDIR/log.txt"
fi

# 火力全开守护（若用户开启过）
if [ -f "$MODDIR/turbo.flag" ] && [ -x "$MODDIR/script/turbo.sh" ]; then
    sh "$MODDIR/script/turbo.sh" on >> "$MODDIR/log.txt" 2>&1
    echo "$(date '+%Y-%m-%d %H:%M:%S') service: turbo restored" >> "$MODDIR/log.txt"
fi

# 自动 144
if [ -f "$MODDIR/auto_144" ] && [ -x "$MODDIR/scenetool" ] && [ -s "$MODDIR/bin/binder13" ]; then
    "$MODDIR/bin/scenetool" mode 1 >> "$MODDIR/log.txt" 2>&1
    echo "$(date '+%Y-%m-%d %H:%M:%S') service: auto mode 1 applied" >> "$MODDIR/log.txt"
fi
