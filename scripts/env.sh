# 다른 스크립트가 불러 쓰는 공통 설정.
# xcode-select가 명령줄 도구만 가리키고 있으면 응용 프로그램 폴더에서 Xcode를 찾는다.
if [[ -z "${DEVELOPER_DIR:-}" ]] && ! xcodebuild -version >/dev/null 2>&1; then
    xcodes=(/Applications/Xcode*.app(N))
    (( ${#xcodes} )) || { echo "Xcode를 찾을 수 없습니다. App Store에서 설치해 주세요." >&2; exit 1; }
    export DEVELOPER_DIR="${xcodes[1]}/Contents/Developer"
fi
