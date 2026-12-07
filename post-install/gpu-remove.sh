#!/bin/bash
# GPU ドライバを外す。
#   sudo bash post-install/gpu-remove.sh --dry-run     何をするか表示だけ
#   sudo bash post-install/gpu-remove.sh               macOS 側と EFI 側の両方から外す
#   sudo bash post-install/gpu-remove.sh --efi-only    EFI 側だけ（macOS 側に何も入れていないとき）
#   sudo bash post-install/gpu-remove.sh --all         USB の EFI も対象にする
# macOS 側: 上流のアンインストーラ（kext・デーモン・/Users/Shared/gpu・PhxGPU などはゴミ箱へ移動、nvram phxfb-boot 削除、
#           AuxKC 再構築）。システムボリューム（封印）はもともと変えていない
# EFI 側:   config.plist が GPU 入りなら config-bt.plist（Wi-Fi + Bluetooth、SIP 有効）に切り替え、
#           PhxBringup.kext・AMFIPass.kext・config-gpu/nogpu.plist・Tools/NoGpu を EFI/OC/removed-gpu-<日時>/ へ移す
#           （消さずに移すだけ。戻すときはそこから元の場所へ）
# 対象の EFI は今起動に使ったもの（分からなければ内蔵ディスク）。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/gpu/common.sh"
. "$HERE/esp.sh"
dry=0 efi_only=0 scope=""
for a in "$@"; do case "$a" in
  --dry-run) dry=1 ;; --efi-only) efi_only=1 ;; --all) scope=--all ;;
  *) die "不明な引数: $a" ;; esac; done
[ $dry = 1 ] || [ "$(id -u)" = 0 ] || die "sudo を付けて実行してください"
run() { if [ $dry = 1 ]; then echo "[dry-run] $*"; else "$@"; fi; }

# ---- macOS 側
installed=0
for p in /Library/Extensions/PhxAccel.kext /Library/Extensions/StrixAMDFB.kext /Users/Shared/gpu \
         /Library/GPUBundles/nvmtl /Library/LaunchDaemons/local.phxboot.plist "$PHXGPU_DIR"; do
  if [ -e "$p" ] || [ -L "$p" ]; then installed=1; echo "macOS 側に残っているもの: $p"; fi
done
if [ $efi_only = 0 ] && [ $installed = 1 ]; then
  pkg_prepare
  if [ $dry = 1 ]; then "$PKG_WORK/install.sh" uninstall --dry-run; else "$PKG_WORK/install.sh" uninstall; fi
elif [ $installed = 0 ]; then
  echo "macOS 側には GPU ドライバは入っていません"
fi

# ---- EFI 側
find_oc_esps $scope
stamp=$(date +%Y%m%d-%H%M%S)
for f in "${OC_ESPS[@]}"; do
  dev=${f%%|*}; oc="${f#*|}/EFI/OC"
  layer=$(current_layer "$oc")
  echo "== $dev ($oc)  今の設定: $layer"
  if grep -q 'PhxBringup.kext' "$oc/config.plist"; then
    [ -f "$oc/config-bt.plist" ] || die "$oc/config-bt.plist がありません"
    run cp "$oc/config.plist" "$oc/config-prev.plist"
    run cp "$oc/config-bt.plist" "$oc/config.plist"
    echo "   config.plist -> config-bt.plist（前の設定は config-prev.plist）"
  fi
  bk="$oc/removed-gpu-$stamp"
  for p in Kexts/PhxBringup.kext Kexts/AMFIPass.kext config-gpu.plist config-nogpu.plist Tools/NoGpu; do
    [ -e "$oc/$p" ] || continue
    run mkdir -p "$bk/$(dirname "$p")"
    run mv "$oc/$p" "$bk/$p"
    echo "   移動: $p -> removed-gpu-$stamp/"
  done
done
sync
echo
[ $dry = 1 ] && echo "（dry-run なので何も変えていません）" || echo "完了。再起動してください。"
