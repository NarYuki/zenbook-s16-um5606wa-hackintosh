#!/bin/bash
# Radeon 890M の GPU ドライバ（Shrewdzl/strix-point-radeon-macos v1.0-preview）を macOS 26 Tahoe に入れる。
#   sudo bash post-install/gpu-install.sh --dry-run    何をするか表示だけ（何も変えない）
#   sudo bash post-install/gpu-install.sh              入れる
# 前提: config-gpu.plist で起動している（PhxBringup 読み込み済み・phxdebug=1・SIP 0x87F）。
#   sudo bash post-install/switch-config.sh gpu → 再起動
# システムボリューム（封印）は変えない: PhxGPU の置き場所は firmlink でデータボリュームにある（gpu/common.sh）。
# 外すとき: sudo bash post-install/gpu-remove.sh
# 画面が出ないとき: OpenCore ピッカーで「No GPU (switch config + reboot)」を選ぶ（config-nogpu.plist に切り替わる）
set -euo pipefail
. "$(dirname "$0")/gpu/common.sh"
dry=""; [ "${1:-}" = "--dry-run" ] && dry=--dry-run
[ -n "$dry" ] || [ "$(id -u)" = 0 ] || die "sudo を付けて実行してください"

ver=$(sw_vers -productVersion)
case "$ver" in 26.*) ;; *) die "macOS 26 用です（今は $ver）" ;; esac
args=$(sysctl -n kern.bootargs)
echo "macOS $ver ($(sw_vers -buildVersion)) / 起動引数: $args"
ok=1
echo " $args " | grep -q ' phxdebug=1 ' || { echo "  NG: phxdebug=1 がない"; ok=0; }
echo " $args " | grep -q ' -amfipassbeta ' || { echo "  NG: -amfipassbeta がない"; ok=0; }
ioreg -rc PhxBringup -d1 | grep -q '"phx-build"' || { echo "  NG: PhxBringup が読み込まれていない"; ok=0; }
sip_relaxed || { echo "  NG: SIP が有効（0x87F になっていない）"; ok=0; }
[ $ok = 1 ] || die "config-gpu.plist で起動していません。sudo bash post-install/switch-config.sh gpu → 再起動してから実行してください"
check_firmlink

pkg_prepare
"$PKG_WORK/install.sh" install --pkg-root "$PKG_WORK" --offline-fw "$PKG_FW" $dry
[ -n "$dry" ] && { echo "（dry-run なので何も変えていません）"; exit 0; }
[ -d "$PHXGPU_DIR" ] || die "$PHXGPU_DIR が入っていません"
echo
echo "完了。再起動してください（設定は config-gpu のまま）。"
echo "- 「システム拡張機能がブロックされました」と出たら、システム設定 → プライバシーとセキュリティで許可して、もう一度再起動"
echo "- 画面が出ない・固まる: 電源長押し → OpenCore ピッカーで「No GPU (switch config + reboot)」"
echo "- 外す: sudo bash post-install/gpu-remove.sh"
