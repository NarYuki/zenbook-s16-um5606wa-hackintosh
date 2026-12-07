#!/bin/bash
# macOS 上で実行: OpenCore の設定を切り替える。
#   sudo bash switch-config.sh                 今の状態と選べる設定を表示
#   sudo bash switch-config.sh wifi            config-wifi.plist を有効にする（wifi / bt / gpu / nogpu / s0ix / wifi15 / base）
#   sudo bash switch-config.sh base            最初の設定（追加ドライバなし）に戻す
#   sudo bash switch-config.sh --all gpu       USB の EFI も含めて切り替える
# 対象は今起動に使った EFI（分からなければ内蔵ディスクの EFI）。USB は --all のときだけ。
# 切り替え前の config.plist は config-prev.plist として残す。
# 起動しなくなったら: OpenCore ピッカー（スペースキー）→ UEFI Shell で config-base.plist を config.plist にコピーすれば戻る。
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "sudo を付けて実行してください"; exit 1; }
. "$(dirname "$0")/esp.sh"
scope=""; [ "${1:-}" = "--all" ] && { scope=--all; shift; }
want="${1:-}"

find_oc_esps $scope
for f in "${OC_ESPS[@]}"; do
  dev=${f%%|*}; oc="${f#*|}/EFI/OC"
  echo "== $dev ($oc)  今の設定: $(current_layer "$oc")"
  [ -f "$oc/config-base.plist" ] || cp "$oc/config.plist" "$oc/config-base.plist"
  ls "$oc" | grep '^config-' | sed 's/^config-//; s/\.plist$//' | tr '\n' ' ' | sed 's/^/   選べる設定: /'; echo
  if [ -n "$want" ]; then
    src="$oc/config-$want.plist"
    [ -f "$src" ] || { echo "   $src がありません"; exit 1; }
    cp "$oc/config.plist" "$oc/config-prev.plist"
    cp "$src" "$oc/config.plist"
    echo "   -> config-$want.plist を有効にしました（前の設定は config-prev.plist）。再起動で反映されます。"
  fi
done
sync
