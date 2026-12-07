#!/bin/bash
# Zenbook S16 のファン・性能モード / キーボードの明るさ / 充電の上限（ZenbookAtk）と CPU の省電力（AmdCppc の EPP）を入れる。
# 先に bash post-install/zbatk/build.sh で post-install/zbatk/out を作る。署名なしの kext なので SIP の緩和が要る
# （config-nmx / config-nogpu / config-gpu）。
#   sudo bash post-install/zbatk-install.sh [--dry-run]
#   sudo bash post-install/zbatk-install.sh --remove
# 入れたあと: zbatk（状態）、sudo zbatk mode performance など。設定は /etc/zbatk.conf
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; O=$HERE/zbatk/out
. "$HERE/gpu/common.sh"
dry=0 rm_=0
for a in "$@"; do case "$a" in --dry-run) dry=1 ;; --remove) rm_=1 ;; *) die "不明な引数: $a" ;; esac; done
[ $dry = 1 ] || [ "$(id -u)" = 0 ] || die "sudo を付けて実行してください"
run() { if [ $dry = 1 ]; then echo "[dry-run] $*"; else "$@"; fi; }
EXT=/Library/Extensions; LD=/Library/LaunchDaemons/com.zenbook.zbpolicy.plist; LA=/Library/LaunchAgents/com.zenbook.zbbright.plist
auxkc() {
  run kmutil create -n aux --volume-root / --allow-missing-kdk --kernel /System/Library/Kernels/kernel \
    -B /System/Library/KernelCollections/BootKernelExtensions.kc -S /System/Library/KernelCollections/SystemKernelExtensions.kc \
    --repository $EXT -A /Library/KernelCollections/AuxiliaryKernelExtensions.kc -z
}
if [ $rm_ = 1 ]; then
  [ -e $LD ] && { run launchctl bootout system $LD 2>/dev/null || true; run rm -f $LD; }
  run rm -f $LA /usr/local/libexec/zbbright
  run rm -rf $EXT/ZenbookAtk.kext $EXT/AmdCppc.kext /usr/local/libexec/zbpolicy /usr/local/bin/zbatk
  auxkc; echo "外しました（/etc/zbatk.conf は残しています）。再起動してください。"; exit 0
fi
[ -d "$O/ZenbookAtk.kext" ] || die "$O がありません。先に bash post-install/zbatk/build.sh"
sip_relaxed || die "SIP が有効です（config-nmx などで起動してください）"
for k in ZenbookAtk AmdCppc; do
  run rm -rf "$EXT/$k.kext"; run ditto "$O/$k.kext" "$EXT/$k.kext"
  run chown -R root:wheel "$EXT/$k.kext"; run chmod -R 755 "$EXT/$k.kext"
done
run mkdir -p /usr/local/libexec /usr/local/bin
run install -m 755 -o root -g wheel "$O/zbpolicy" /usr/local/libexec/zbpolicy
run install -m 755 -o root -g wheel "$HERE/zbatk/zbatk" /usr/local/bin/zbatk
[ -e /etc/zbatk.conf ] || run install -m 644 -o root -g wheel "$HERE/zbatk/zbatk.conf" /etc/zbatk.conf
run install -m 644 -o root -g wheel "$HERE/zbatk/com.zenbook.zbpolicy.plist" $LD
# 輝度の保存と復元（ログイン画面とログイン後。保存先 /Users/Shared/.zbbright）
run install -m 755 -o root -g wheel "$O/zbbright" /usr/local/libexec/zbbright
run install -m 644 -o root -g wheel "$HERE/zbatk/com.zenbook.zbbright.plist" $LA
auxkc
if [ $dry = 0 ]; then
  kmutil inspect -a x86_64 -A /Library/KernelCollections/AuxiliaryKernelExtensions.kc 2>/dev/null | grep -E 'ZenbookAtk|AmdCppc' ||
    die "AuxKC に入りませんでした"
fi
echo "完了。再起動してください（「システム拡張機能がブロックされました」と出たら設定で許可してもう一度再起動）。"
echo "起動後: zbatk で状態、sudo zbatk mode performance / whisper / auto、sudo zbatk charge 80 など"
