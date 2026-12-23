#!/bin/zsh
# 앱을 만들어 응용 프로그램 폴더에 넣는다. 데이터(~/Library/Application Support/Gadak)는 건드리지 않는다.
set -euo pipefail
cd "$(dirname "$0")/.."
target="/Applications/Gadak.app"

scripts/build.sh
if pgrep -f "$target/Contents/MacOS/Gadak" >/dev/null; then
    # 다른 앱 제어 권한을 묻지 않는 방식으로 종료를 부탁한다.
    osascript -l JavaScript -e 'ObjC.import("AppKit"); ObjC.unwrap($.NSRunningApplication.runningApplicationsWithBundleIdentifier("io.github.parkcheolryeon.gadak")).forEach(app => app.terminate)' >/dev/null
    for _ in {1..20}; do pgrep -f "$target/Contents/MacOS/Gadak" >/dev/null || break; sleep 0.25; done
    if pgrep -f "$target/Contents/MacOS/Gadak" >/dev/null; then echo "가닥이 아직 켜져 있습니다. 끄고 다시 실행해 주세요." >&2; exit 1; fi
fi
rm -rf "$target"
ditto build/Gadak.app "$target"
echo "설치했습니다: $target"
