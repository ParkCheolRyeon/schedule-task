#!/bin/zsh
# 앱을 만들어 응용 프로그램 폴더에 넣는다. 데이터(~/Library/Application Support/Gadak)는 건드리지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."
target="/Applications/Gadak.app"

scripts/build.sh
if pgrep -f "$target/Contents/MacOS/Gadak" >/dev/null; then
    osascript -e 'tell application id "io.github.parkcheolryeon.gadak" to quit' || true
    for _ in {1..20}; do pgrep -f "$target/Contents/MacOS/Gadak" >/dev/null || break; sleep 0.25; done
fi
rm -rf "$target"
ditto build/Gadak.app "$target"
echo "설치했습니다: $target"
