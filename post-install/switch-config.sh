#!/bin/bash
# macOS 上で実行: OpenCore の設定を切り替える。
#   sudo bash switch-config.sh            今の状態と選べる設定を表示
#   sudo bash switch-config.sh wifi       config-wifi.plist を有効にする
#   sudo bash switch-config.sh base       最初の設定（追加ドライバなし）に戻す
# 切り替え前の config.plist は config-prev.plist として残す。
# 起動しなくなったら: 別の OS や UEFI Shell から config-base.plist を config.plist にコピーすれば戻る。
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "sudo を付けて実行してください"; exit 1; }
want="${1:-}"

found=()
for dev in $(diskutil list | awk '/EFI/ {print $NF}'); do
  diskutil mount "$dev" >/dev/null 2>&1 || continue
  mp=$(diskutil info "$dev" | awk -F': *' '/Mount Point/ {print $2}')
  [ -f "$mp/EFI/OC/config.plist" ] && [ -f "$mp/EFI/OC/OpenCore.efi" ] && found+=("$dev|$mp")
done
[ ${#found[@]} -gt 0 ] || { echo "OpenCore の入った EFI パーティションが見つかりません"; exit 1; }

for f in "${found[@]}"; do
  dev=${f%%|*}; oc="${f#*|}/EFI/OC"
  echo "== $dev ($oc)"
  [ -f "$oc/config-base.plist" ] || cp "$oc/config.plist" "$oc/config-base.plist"
  ls "$oc" | grep '^config' | sed 's/^/   /'
  if [ -n "$want" ]; then
    src="$oc/config-$want.plist"
    [ -f "$src" ] || { echo "   $src がありません"; exit 1; }
    cp "$oc/config.plist" "$oc/config-prev.plist"
    cp "$src" "$oc/config.plist"
    echo "   -> config-$want.plist を有効にしました。再起動で反映されます。"
  fi
done
sync
