#!/bin/bash
# Radeon 890M ドライバ（thanhnndev の 890M 移植 = NMXGPU）を入れる。先に bash post-install/nmx/build.sh で out/ を作る。
#   sudo bash post-install/nmx-install.sh --dry-run               何をするか表示だけ
#   sudo bash post-install/nmx-install.sh --efi <VFCT.bin>        EFI 側: StrixVFCT.kext を作って入れ、config-nmx に切り替え
#   sudo bash post-install/nmx-install.sh                         macOS 側: カーネル（NMXGPU）+ ファームウェアだけ
#   sudo bash post-install/nmx-install.sh --accel                 macOS 側: 上に加えて NMXAccel・NMXAGDC と Metal ユーザランド
# 順番: --efi → 本体（まずカーネルだけ）→ 再起動して画面と ioreg を確認 → --accel → 再起動。
# 画面が出ないとき: 電源長押し → OpenCore ピッカーで「No GPU (switch config + reboot)」（config-nogpu には nmxamd=1 が
#   無いので NMXGPU は GPU に付かない）。外すとき: sudo bash post-install/nmx-remove.sh
# 旧スタック（Shrewdzl の PhxAccel / StrixAMDFB）が macOS 側に残っていれば、先に上流のアンインストーラで外す。
# VFCT.bin はこのマシンの VBIOS（ACPI VFCT 表）。リポジトリにも EFI のバックアップ以外にも置かないこと。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/gpu/common.sh"     # die, sip_relaxed, pkg_prepare（旧スタックの撤去用）
. "$HERE/esp.sh"
O=$HERE/nmx/out
EXT=/Library/Extensions; FWD=/Library/NullMoth/firmware; GB=/Library/GPUBundles
dry=0 accel=0 vfct=""
while [ $# -gt 0 ]; do case "$1" in
  --dry-run) dry=1 ;; --accel) accel=1 ;; --efi) vfct=${2:?--efi <VFCT.bin>}; shift ;;
  *) die "不明な引数: $1" ;; esac; shift; done
[ $dry = 1 ] || [ "$(id -u)" = 0 ] || die "sudo を付けて実行してください"
run() { if [ $dry = 1 ]; then echo "[dry-run] $*"; else "$@"; fi; }
auxkc() {
  run kmutil create -n aux --volume-root / --allow-missing-kdk --kernel /System/Library/Kernels/kernel \
    -B /System/Library/KernelCollections/BootKernelExtensions.kc \
    -S /System/Library/KernelCollections/SystemKernelExtensions.kc --repository "$EXT" \
    -A /Library/KernelCollections/AuxiliaryKernelExtensions.kc -z
}

# ---- EFI 側
if [ -n "$vfct" ]; then
  [ -f "$vfct" ] || die "$vfct がありません"
  find_oc_esps
  for f in "${OC_ESPS[@]}"; do
    oc="${f#*|}/EFI/OC"
    echo "== ${f%%|*} ($oc)  今の設定: $(current_layer "$oc")"
    [ -f "$oc/Tools/NoGpu/startup.nsh" ] && [ -f "$oc/config-nogpu.plist" ] || die "$oc に No GPU 回復用（Tools/NoGpu, config-nogpu.plist）がありません。先にリポジトリの EFI を入れてください"
    k=$(mktemp -d)/StrixVFCT.kext; mkdir -p "$k/Contents"
    # hub の macos-strixvfct-install.sh と同じ作り方（中身のないkextの IOResources personality に "ACPI Tables" = {VFCT}）
    /usr/bin/python3 -I - "$vfct" "$k/Contents/Info.plist" <<'EOF'
import plistlib, struct, sys
raw = open(sys.argv[1], 'rb').read()
assert raw[:4] == b'VFCT' and struct.unpack_from('<I', raw, 4)[0] == len(raw), 'VFCT 表まるごとではない'
assert sum(raw) & 0xff == 0, 'VFCT のチェックサムが合わない'
p = struct.unpack_from('<I', raw, 0x34)[0]; found = []
while p + 28 <= len(raw):
    bus, dev, fn, ven, did, ssv, ssid, rev, ilen = struct.unpack_from('<IIIHHHHII', raw, p)
    if ilen == 0: break
    found.append('%04x:%04x' % (ven, did)); p += 28 + ilen
assert '1002:150e' in found, ('890M (1002:150e) のイメージが無い', found)
pers = {'CFBundleIdentifier': 'com.ga403wm.StrixVFCT', 'IOClass': 'IOService', 'IOProviderClass': 'IOResources',
        'IOMatchCategory': 'StrixVFCT', 'ACPI Tables': {'VFCT': raw}}
plistlib.dump({'CFBundleIdentifier': 'com.ga403wm.StrixVFCT', 'CFBundleName': 'StrixVFCT',
    'CFBundleInfoDictionaryVersion': '6.0', 'CFBundlePackageType': 'KEXT', 'CFBundleShortVersionString': '0.1.0',
    'CFBundleVersion': '0.1.0', 'OSBundleRequired': 'Root', 'IOKitPersonalities': {'StrixVFCT': pers}},
    open(sys.argv[2], 'wb'))
print('   VFCT %d バイト、イメージ %s' % (len(raw), found))
EOF
    run rm -rf "$oc/Kexts/StrixVFCT.kext"; run cp -R "$k" "$oc/Kexts/StrixVFCT.kext"
    run cp "$HERE/../EFI/OC/config-nmx.plist" "$oc/config-nmx.plist"
    run cp "$oc/config.plist" "$oc/config-prev.plist"; run cp "$oc/config-nmx.plist" "$oc/config.plist"
    echo "   StrixVFCT.kext と config-nmx.plist を入れて config.plist -> config-nmx（前の設定は config-prev.plist）"
  done
  sync; echo "EFI 側完了。続けて macOS 側（引数なし）を実行してから再起動してください。"; exit 0
fi

# ---- macOS 側: 前提
case "$(sw_vers -productVersion)" in 26.*) ;; *) die "macOS 26 用です" ;; esac
[ -d "$O/kexts/NMXGPU.kext" ] || die "$O がありません。先に bash post-install/nmx/build.sh"
( cd "$O" && shasum -a 256 -c SHA256SUMS >/dev/null ) || die "$O の中身が SHA256SUMS と合いません（作り直してください）"
sip_relaxed || die "SIP が有効です（config-nmx / config-nogpu で起動してください）"

# 旧スタック（Shrewdzl）が残っていれば外す（kext・デーモン・GPUBundles をゴミ箱へ、AuxKC 再構築）
if [ -e $EXT/PhxAccel.kext ] || [ -e $EXT/StrixAMDFB.kext ] || [ -e /Library/LaunchDaemons/local.phxboot.plist ]; then
  echo "旧 GPU スタック（PhxAccel / StrixAMDFB）を外します"
  if [ $dry = 1 ]; then echo "[dry-run] 上流の install.sh uninstall（PhxAccel・StrixAMDFB・デーモン・GPUBundles をゴミ箱へ）"
  else pkg_prepare; "$PKG_WORK/install.sh" uninstall; fi
fi

# ---- ファームウェアとカーネル拡張
run mkdir -p "$FWD"; run rm -rf "$FWD/amdgpu"; run ditto "$O/firmware/amdgpu" "$FWD/amdgpu"
run chown -R root:wheel /Library/NullMoth; run chmod -R go-w,a+rX /Library/NullMoth
kexts=NMXGPU; [ $accel = 1 ] && kexts="NMXGPU NMXAccel NMXAGDC"
if [ $accel = 0 ]; then for k in NMXAccel NMXAGDC; do if [ -e $EXT/$k.kext ]; then run rm -rf $EXT/$k.kext; fi; done; fi
for k in $kexts; do
  run rm -rf "$EXT/$k.kext"; run ditto "$O/kexts/$k.kext" "$EXT/$k.kext"
  run chown -R root:wheel "$EXT/$k.kext"; run chmod -R 755 "$EXT/$k.kext"
done

# ---- Metal ユーザランド（--accel のとき）。上書きでなく名前の付け替えで入れる（動いているプロセスは古い方を持ち続ける）
if [ $accel = 1 ]; then
  ts=$(date +%Y%m%d-%H%M%S); run mkdir -p "$GB"
  for p in nvmtl NVMTLDriver.bundle nvmtl-allow.txt; do
    run ditto "$O/GPUBundles/$p" "$GB/$p.new.$ts"
    run chown -R root:wheel "$GB/$p.new.$ts"; run chmod -R go-w,a+rX "$GB/$p.new.$ts"
    [ -e "$GB/$p" ] && run mv "$GB/$p" "$GB/$p.old.$ts"
    run mv "$GB/$p.new.$ts" "$GB/$p"; run rm -rf "$GB/$p.old.$ts"
  done
fi

# ---- シェーダー索引の共有 seed（--accel のとき）。macOS 自身の metallib を 1 回だけ root で索引し、その記録
# （aircache/idx2-*.plist、数 MB）を /Library/GPUBundles/nvmtl/seed に置く。各アプリは初回にそれを自分のキャッシュへ
# 複製するので、アプリごとに QuartzCore などを索引し直さない（QuartzCore + CoreImage + CoreDisplay の初回 9 秒 -> 1.3 秒）
if [ $accel = 1 ]; then
  SEED=$GB/nvmtl/seed/aircache
  if [ $dry = 1 ]; then echo "[dry-run] シェーダー索引の seed を $SEED に作る（数分）"
  else
    echo "シェーダーの索引を作ります（3 分ほど）..."
    T=$(mktemp -d); rm -rf "$GB/nvmtl/seed" /var/root/Library/Caches/nvmtl
    find /System/Library/Frameworks /System/Library/PrivateFrameworks /System/iOSSupport -name '*.metallib' -size +1k -print0 2>/dev/null |
      HOME=$T xargs -0 "$O/tools/nmx-seed" "$GB/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver" | tail -1
    mkdir -p "$SEED"
    find "$T" /var/root/Library/Caches/nvmtl -name 'idx2-*.plist' -exec cp {} "$SEED/" \; 2>/dev/null || true
    n=$(ls "$SEED" | wc -l | tr -d ' ')
    [ "$n" -gt 0 ] || die "索引の記録ができませんでした"
    ( cd "$SEED" && cat idx2-*.plist | shasum -a 256 | cut -c1-16 ) > "$SEED/.gen"
    chown -R root:wheel "$GB/nvmtl/seed"; chmod -R go-w,a+rX "$GB/nvmtl/seed"
    rm -rf "$T" /var/root/Library/Caches/nvmtl
    echo "   seed: $n 個の索引（$(du -sh "$SEED" | cut -f1)）"
  fi
fi

# ---- 共有キャッシュの収集（--accel のとき）。各アプリのキャッシュに溜まった spvcache・Mesa の機械語・索引のうち、
# 別々の 2 か所以上で同じものを seed に足す（起動時と 6 時間ごと）。アプリを初めて開いたときの翻訳とコンパイルを減らす
HD=/Library/LaunchDaemons/com.zenbook.nmx-seed.plist
if [ $accel = 1 ]; then
  run install -m 755 -o root -g wheel "$HERE/nmx/nmx-seed-harvest.sh" /Library/NullMoth/nmx-seed-harvest.sh
  run install -m 644 -o root -g wheel "$HERE/nmx/com.zenbook.nmx-seed.plist" $HD
  [ $dry = 1 ] || bash /Library/NullMoth/nmx-seed-harvest.sh | sed 's/^/   収集: /'
elif [ -e $HD ]; then
  run launchctl bootout system $HD 2>/dev/null || true; run rm -f $HD /Library/NullMoth/nmx-seed-harvest.sh
fi

# ---- zero-copy flip を起動時にオン（--accel のとき）。CPU で画面をコピーする方式（既定）は 2880x1800 で極端に遅い
FD=/Library/LaunchDaemons/com.zenbook.nmx-flip.plist
if [ $accel = 1 ]; then
  run install -m 755 -o root -g wheel "$HERE/nmx/nmx-flip.sh" /Library/NullMoth/nmx-flip.sh
  run install -m 644 -o root -g wheel "$HERE/nmx/com.zenbook.nmx-flip.plist" $FD
elif [ -e $FD ]; then
  run launchctl bootout system $FD 2>/dev/null || true; run rm -f $FD /Library/NullMoth/nmx-flip.sh
fi

auxkc
if [ $dry = 0 ]; then
  kmutil inspect -a x86_64 -A /Library/KernelCollections/AuxiliaryKernelExtensions.kc 2>/dev/null \
    | grep -E 'com\.nullmoth\.NMX' || die "AuxKC に NMXGPU が入りませんでした"
fi
[ $dry = 1 ] && { echo "（dry-run なので何も変えていません）"; exit 0; }
echo
echo "完了。config.plist が config-nmx になっていることを確かめて再起動してください（今の起動引数: $(sysctl -n kern.bootargs | grep -o 'nmxamd=1' || echo 'nmxamd なし')）。"
echo "- 「システム拡張機能がブロックされました」と出たら、システム設定 → プライバシーとセキュリティで許可して、もう一度再起動"
echo "- 起動後の確認: ioreg -rc NMXGPU -d1 | head; sudo dmesg | grep -i -E 'amdgpu|nmx' | tail -40"
echo "- 画面が出ない: 電源長押し → OpenCore ピッカーで「No GPU (switch config + reboot)」"
