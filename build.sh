#!/usr/bin/env bash
# 打包 SnapTune 模块
# 用法: ./build.sh
set -e
cd "$(dirname "$0")"

NAME="snaptune"
VER=$(grep '^version=' module.prop | cut -d= -f2)
OUT="${NAME}-${VER}.zip"

# 检查 binder13 不应存在
if [ -e bin/binder13 ]; then
    echo "! 发现 bin/binder13，已排除（Scene 专有文件不得分发）"
fi

rm -f "$OUT"
zip -r -q "$OUT" . \
    -x 'bin/binder13' \
    -x '*.zip' \
    -x 'log.txt' \
    -x 'auto_144' \
    -x '.git/*' \
    -x 'build.sh'

echo "✓ 已生成 $OUT ($(stat -c%s "$OUT") bytes)"
echo "  内容:"
unzip -l "$OUT" | tail -n +4 | head -n -2
