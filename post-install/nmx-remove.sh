#!/bin/bash
# nmx-install.sh で入れた 890M ドライバ（NMXGPU）を外す。
#   sudo bash post-install/nmx-remove.sh --dry-run    何をするか表示だけ
#   sudo bash post-install/nmx-remove.sh              macOS 側と EFI 側の両方
#   sudo bash post-install/nmx-remove.sh --efi-only   EFI 側だけ
# macOS 側: NMXGPU/NMXAccel/NMXAGDC.kext、/Library/NullMoth/firmware、/Library/GPUBundles の nvmtl・NVMTLDriver.bundle・
#           nvmtl-allow.txt を /Users/Shared/removed-nmx-<日時>/ へ移して AuxKC を作り直す
# EFI 側:   config.plist が config-nmx なら config-bt（Wi-Fi + Bluetooth、SIP 有効）に戻し、StrixVFCT.kext と
#           config-nmx.plist を EFI/OC/removed-nmx-<日時>/ へ移す（StrixVFCT には VBIOS が入っている。要らなければ消す）
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/gpu/common.sh"; . "$HERE/esp.sh"
dry=0 efi_only=0
for a in "$@"; do case "$a" in --dry-run) dry=1 ;; --efi-only) efi_only=1 ;; *) die "不明な引数: $a" ;; esac; done
[ $dry = 1 ] || [ "$(id -u)" = 0 ] || die "sudo を付けて実行してください"
run() { if [ $dry = 1 ]; then echo "[dry-run] $*"; else "$@"; fi; }
stamp=$(date +%Y%m%d-%H%M%S)

if [ $efi_only = 0 ]; then
  bk=/Users/Shared/removed-nmx-$stamp; moved=0
  for p in /Library/Extensions/NMXGPU.kext /Library/Extensions/NMXAccel.kext /Library/Extensions/NMXAGDC.kext /Library/NullMoth/firmware \
           /Library/GPUBundles/nvmtl /Library/GPUBundles/NVMTLDriver.bundle /Library/GPUBundles/nvmtl-allow.txt \
           /Library/LaunchDaemons/com.zenbook.nmx-flip.plist /Library/NullMoth/nmx-flip.sh \
           /Library/LaunchDaemons/com.zenbook.nmx-seed.plist /Library/NullMoth/nmx-seed-harvest.sh; do
    [ -e "$p" ] || continue
    run mkdir -p "$bk$(dirname "$p")"; run mv "$p" "$bk$p"; moved=1; echo "移動: $p -> $bk$p"
  done
  if [ $moved = 1 ]; then
    run kmutil create -n aux --volume-root / --allow-missing-kdk --kernel /System/Library/Kernels/kernel \
      -B /System/Library/KernelCollections/BootKernelExtensions.kc \
      -S /System/Library/KernelCollections/SystemKernelExtensions.kc --repository /Library/Extensions \
      -A /Library/KernelCollections/AuxiliaryKernelExtensions.kc -z
  else echo "macOS 側には入っていません"; fi
fi

find_oc_esps
for f in "${OC_ESPS[@]}"; do
  oc="${f#*|}/EFI/OC"
  echo "== ${f%%|*} ($oc)  今の設定: $(current_layer "$oc")"
  if grep -q 'nmxamd=1' "$oc/config.plist"; then
    run cp "$oc/config.plist" "$oc/config-prev.plist"; run cp "$oc/config-bt.plist" "$oc/config.plist"
    echo "   config.plist -> config-bt.plist"
  fi
  for p in Kexts/StrixVFCT.kext config-nmx.plist; do
    [ -e "$oc/$p" ] || continue
    run mkdir -p "$oc/removed-nmx-$stamp/$(dirname "$p")"; run mv "$oc/$p" "$oc/removed-nmx-$stamp/$p"
    echo "   移動: $p -> removed-nmx-$stamp/"
  done
done
sync
[ $dry = 1 ] && echo "（dry-run なので何も変えていません）" || echo "完了。再起動してください。"
