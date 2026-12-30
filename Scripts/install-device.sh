#!/bin/bash
# mainのコミット済みの内容をビルドして、iPhoneに入れる。launchdから1日1回呼ぶ。
# 使い方: Scripts/install-device.sh <iPhoneのUDID>
# 無料アカウントの署名は7日で切れる。Xcodeは期限までプロファイルを使い回すので、残りが少なければ作り直させる。
set -uo pipefail
device=$1
renew_days=${RENEW_DAYS:-4}   # 残りがこの日数を切ったら作り直す
attempts=${ATTEMPTS:-18}      # iPhoneが見つからないときに試す回数
interval=${INTERVAL:-600}     # 試す間隔（秒）

repo=$(cd "$(dirname "$0")/.." && pwd)
work="$HOME/Library/Caches/Skkish"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$work"
exec >"$work/install.log" 2>&1

log() { echo "$(date '+%F %T') $*"; }
fail() {
    log "失敗: $1"
    osascript -e "display notification \"$1\" with title \"Skkishの自動インストールに失敗\"" || true
    exit 1
}

# 手動の実行と重なったら、後から来たほうがやめる。
exec 9>"$work/lock"
/usr/bin/lockf -s -t 0 9 || { log "ほかの実行が進行中"; exit 0; }

log "$(git -C "$repo" log -1 --format='%h %s' main) を入れる"
rm -rf "$work/source"
mkdir -p "$work/source" "$work/profiles"
git -C "$repo" archive main | tar -x -C "$work/source" || fail "ソースを取り出せません"

prefix=$(sed -n 's/^BUNDLE_ID_PREFIX *= *//p' "$work/source/Config/Skkish.xcconfig")
limit=$(date -u -v+"${renew_days}"d +%FT%TZ)
rm -f "$work/profiles/"*.mobileprovision
for profile in "$profiles"/*.mobileprovision; do
    [ -e "$profile" ] || continue
    plist=$(security cms -D -i "$profile" 2>/dev/null) || continue
    id=$(plutil -extract Entitlements.application-identifier raw - <<<"$plist") || continue
    expires=$(plutil -extract ExpirationDate raw - <<<"$plist") || continue
    case "$id" in *."$prefix".skkish | *."$prefix".skkish.keyboard) ;; *) continue ;; esac
    if [[ "$expires" < "$limit" ]]; then
        log "プロファイルを作り直す: $id（期限 $expires）"
        mv "$profile" "$work/profiles/"
    fi
done

if ! xcodebuild build -quiet -project "$work/source/Skkish.xcodeproj" -scheme Skkish -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$work/build" -allowProvisioningUpdates 9>&-; then
    # 作り直せなければ、まだ使えるかもしれない元のプロファイルに戻す。
    mv -n "$work/profiles/"*.mobileprovision "$profiles/" 2>/dev/null
    fail "ビルドできません。ログ: $work/install.log"
fi
log "ビルド完了"

for ((i = 1; i <= attempts; i++)); do
    if xcrun devicectl device install app --timeout 60 --device "$device" \
        "$work/build/Build/Products/Release-iphoneos/Skkish.app" 9>&-; then
        log "インストール完了"
        exit 0
    fi
    log "iPhoneに入れられない（$i/$attempts）"
    ((i < attempts)) && sleep "$interval"
done
fail "iPhoneが見つからないか、ロックされています"
