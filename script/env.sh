# shellcheck shell=bash
# bundle.sh · package.sh · build_and_run.sh · 릴리스 워크플로가 source 해서 같이 쓰는 값 — 이름 · 번들 ID 를 한 곳에서

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="Crowsnest"
BUNDLE_ID="com.ldhbenecia.crowsnest"

VERSION="$(tr -d '[:space:]' <"$ROOT_DIR/VERSION")"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "VERSION 파일은 0.1.0 같은 형식이어야 함: '$VERSION'" >&2
  exit 1
fi
