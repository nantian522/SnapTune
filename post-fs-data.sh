#!/system/bin/sh
MODDIR=${0%/*}
# 开启 SurfaceFlinger 帧率覆盖开关（必须在 SF 启动前写入）
resetprop ro.surface_flinger.enable_frame_rate_override true
echo "$(date '+%Y-%m-%d %H:%M:%S') post-fs-data: enable_frame_rate_override=true" >> "$MODDIR/log.txt"
