#!/bin/zsh
# 모든 테스트를 돌린다.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
swift test --package-path Package "$@"
