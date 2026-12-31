#!/bin/bash
# 設定アプリでSkkishキーボードを追加してから、UIテストを実行する。
# 使い方: Scripts/uitest.sh <シミュレータ名> <結果の出力先.xcresult> [テスト名…]
# 事前に`xcodebuild build-for-testing`でビルドしておく。シミュレータの設定を変えるので、専用のものを使うこと。
set -euo pipefail
cd "$(dirname "$0")/.."
device=$1 result=$2
shift 2

only=()
if [ $# -gt 0 ]; then
    # テストは名前順に走るため、EnableKeyboardTestsが必ず先になる。
    only=(-only-testing:SkkishUITests/EnableKeyboardTests)
    for test in "$@"; do only+=("-only-testing:SkkishUITests/KeyboardUITests/$test"); done
fi

# Safariのテストで開くページを、空いているポートで配信する。
port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 -m http.server "$port" --bind 127.0.0.1 --directory Scripts/fixtures >/dev/null 2>&1 &
trap "kill $!" EXIT
export TEST_RUNNER_SKKISH_TEST_PAGE="http://127.0.0.1:$port/"

xcrun simctl bootstatus "$device" -b >/dev/null
# 前の実行でキーボードをしまうと、物理キーボードがあるとみなされて出なくなるので、元に戻す。
xcrun simctl spawn "$device" defaults write com.apple.keyboard.preferences AutomaticMinimizationEnabled -bool false
xcodebuild test-without-building -project Skkish.xcodeproj -scheme Skkish \
    -destination "platform=iOS Simulator,name=$device" \
    -derivedDataPath "${DERIVED_DATA:-build/DerivedData}" -resultBundlePath "$result" ${only[@]+"${only[@]}"}
