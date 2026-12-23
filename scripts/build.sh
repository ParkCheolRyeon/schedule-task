#!/bin/zsh
# 배포용 앱을 build/Gadak.app에 만든다.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
command -v xcodegen >/dev/null || { echo "xcodegen이 필요합니다: brew install xcodegen" >&2; exit 1; }

xcodegen generate --quiet
xcodebuild -project Gadak.xcodeproj -scheme Gadak -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath build/DerivedData -quiet ONLY_ACTIVE_ARCH=NO ARCHS=arm64 build
rm -rf build/Gadak.app
# 같은 앱이 Spotlight에 두 번 나오지 않게 복사하지 않고 옮긴다.
mv build/DerivedData/Build/Products/Release/Gadak.app build/Gadak.app
codesign --verify --deep --strict build/Gadak.app
echo "만들었습니다: $PWD/build/Gadak.app"
