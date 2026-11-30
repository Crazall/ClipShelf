#!/bin/bash
# 退出正在运行的拾贴，重新构建，然后打开新版本。
set -euo pipefail

cd "$(dirname "$0")/.."

# 旧进程还在时，⌘⇧V 会被它占用，open 也只会激活旧版本。
if pgrep -x ClipShelf >/dev/null; then
    osascript -e 'tell application id "local.clipshelf.app" to quit' 2>/dev/null || pkill -x ClipShelf || true
    for _ in {1..20}; do pgrep -x ClipShelf >/dev/null || break; sleep 0.1; done
    pkill -9 -x ClipShelf 2>/dev/null || true
fi

./Scripts/build-app.sh
open "dist/拾贴.app"
