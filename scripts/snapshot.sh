#!/bin/zsh
# 창을 띄우지 않고 가상 데이터로 화면을 PNG로 뽑는다.
# 사용: scripts/snapshot.sh <저장할 폴더> [light|dark|both] [화면 이름…]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

swift build --package-path Package --product gadak-snapshot
bin="$(swift build --package-path Package --show-bin-path)/gadak-snapshot"

# SwiftPM은 SDK 버전을 최소 지원 버전으로 적는다. macOS는 이 값에 따라 컨트롤을 다르게 그리므로
# Xcode로 만든 앱과 같게 맞춘다.
minimum="$(xcrun vtool -show-build "$bin" | awk '/minos/ {print $2; exit}')"
xcrun vtool -set-build-version macos "$minimum" "$(xcrun --sdk macosx --show-sdk-version)" -replace -output "$bin-shot" "$bin" 2>/dev/null
codesign --force --sign - "$bin-shot" 2>/dev/null

"$bin-shot" "$@"
