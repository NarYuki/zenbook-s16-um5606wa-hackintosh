#!/bin/bash
# 音声 手順 1（AUDIO.md）: SimpleHDA（Tahoe に AppleHDA を戻す。AppleALC 内蔵）を EFI に入れ、ALC294 のレイアウトを選ぶ。
# /System は触らない（OpenCore が読み込む）。ヘッドホン・内蔵マイク・HDMI 音声と、Mac 純正の音量・ミキサーが使えるようになる見込み。
# 内蔵スピーカーは CS35L56 アンプの初期化（手順 2）まで鳴らない見込み。
#   sudo bash post-install/audio-install.sh [--layout N] [--dry-run]   既定のレイアウト 44（ASUS UX534 用）
#   sudo bash post-install/audio-install.sh --generic                  レイアウトが合わないとき: 内蔵の汎用ドライバ（-shdavd）
#   sudo bash post-install/audio-install.sh --remove
#   --verbs: コーデックの調査用（audio/zbcodec.sh）。SimpleHDA 内蔵の AppleALC には verb の口（ALCUserClientProvider）が
#            無いので、本家 AppleALC 1.9.8 を Lilu の次に入れ（SimpleHDA の README が対応をうたう併用）、alcverbs=1 を付ける。
#            --verbs なしで実行し直すと本家 AppleALC と alcverbs=1 は外れる
# SimpleHDA の中身は Apple の AppleHDA なのでリポジトリには入れず、ここで取ってきてハッシュを確かめる。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/esp.sh"
VER=v1.0.3; ZIP_SHA=b7876d9dc18da056d9dd9467fc4a2efc6bc8b64daeccf6a023770096c0a8dc3e
ALC_URL=https://github.com/acidanthera/AppleALC/releases/download/1.9.8/AppleALC-1.9.8-RELEASE.zip
ALC_SHA=d4d36cd2da7863cf7cbfcb0892d45c08457f4f4ddd065a073dd010e46bd63bcb
URL=https://github.com/laobamac/SimpleHDA/releases/download/$VER/SimpleHDA-Tahoe-$VER-RELEASE.zip
HDEF='PciRoot(0x0)/Pci(0x8,0x1)/Pci(0x0,0x6)'
layout=44 act=add dry=0 generic=0 verbs=0
while [ $# -gt 0 ]; do case "$1" in
  --layout) layout=$2; shift ;; --remove) act=remove ;; --dry-run) dry=1 ;; --generic) generic=1 ;; --verbs) verbs=1 ;;
  *) echo "不明な引数: $1" >&2; exit 1 ;; esac; shift; done
[ $dry = 1 ] || [ "$(id -u)" = 0 ] || { echo "sudo を付けて実行してください" >&2; exit 1; }
DL=$HERE/audio/dl; P=$DL/SimpleHDA-Tahoe-$VER-RELEASE
if [ $act = add ]; then
  mkdir -p "$DL"
  [ -f "$DL/shda.zip" ] || curl -fsSL "$URL" -o "$DL/shda.zip"
  [ "$(shasum -a 256 "$DL/shda.zip" | cut -d' ' -f1)" = $ZIP_SHA ] || { echo "SimpleHDA のハッシュが違います" >&2; rm -f "$DL/shda.zip"; exit 1; }
  rm -rf "$P"; unzip -q "$DL/shda.zip" -d "$DL"
  ( cd "$P" && /usr/bin/python3 -I -c '
import json, hashlib, os, sys
d = json.load(open("SHA256.json")); bad = [p for p, h in d.items() if os.path.isfile(p) and hashlib.sha256(open(p, "rb").read()).hexdigest() != h]
sys.exit("中身のハッシュが違う: " + " ".join(bad) if bad else 0)' )
  if [ $verbs = 1 ]; then
    A=$DL/applealc; mkdir -p "$A"
    [ -f "$A/AppleALC-1.9.8-RELEASE.zip" ] || curl -fsSL "$ALC_URL" -o "$A/AppleALC-1.9.8-RELEASE.zip"
    [ "$(shasum -a 256 "$A/AppleALC-1.9.8-RELEASE.zip" | cut -d' ' -f1)" = $ALC_SHA ] || { echo "AppleALC のハッシュが違います" >&2; rm -f "$A/AppleALC-1.9.8-RELEASE.zip"; exit 1; }
    rm -rf "$A/x"; unzip -q "$A/AppleALC-1.9.8-RELEASE.zip" -d "$A/x"
  fi
fi
find_oc_esps
for f in "${OC_ESPS[@]}"; do
  oc="${f#*|}/EFI/OC"; echo "== $oc"
  if [ $act = add ]; then
    if [ $dry = 1 ]; then echo "[dry-run] $oc/Kexts/SimpleHDA.kext を入れる"; else rm -rf "$oc/Kexts/SimpleHDA.kext"; ditto "$P/SimpleHDA.kext" "$oc/Kexts/SimpleHDA.kext"; fi
    if [ $dry = 0 ]; then rm -rf "$oc/Kexts/AppleALC.kext"; if [ $verbs = 1 ]; then ditto "$DL/applealc/x/AppleALC.kext" "$oc/Kexts/AppleALC.kext"; fi; fi
  fi
  [ $dry = 1 ] && continue
  /usr/bin/python3 -I - "$act" "$layout" "$generic" "$HDEF" "$verbs" "$oc"/config*.plist <<'PY'
import plistlib, shutil, sys, os
act, layout, generic, hdef, verbs, files = sys.argv[1], int(sys.argv[2]), sys.argv[3] == '1', sys.argv[4], sys.argv[5] == '1', sys.argv[6:]
for p in files:
    if not p.endswith('.plist'): continue
    c = plistlib.load(open(p, 'rb')); add = c['Kernel']['Add']
    if not any(k.get('BundlePath') == 'Lilu.kext' for k in add): continue
    if act == 'add' and not os.path.exists(p + '.pre-audio'): shutil.copy2(p, p + '.pre-audio')
    add[:] = [k for k in add if k.get('BundlePath') not in ('SimpleHDA.kext', 'AppleALC.kext')]
    nv = c['NVRAM']['Add'].setdefault('7C436110-AB2A-4BBB-A880-FE41995C9F82', {})
    ba = [a for a in nv.get('boot-args', '').split() if not a.startswith(('shda-lang=', '-shdavd', 'alcid=', 'shdaid=', 'alcverbs='))]
    dp = c.setdefault('DeviceProperties', {}).setdefault('Add', {})
    if act == 'add':
        i = next(i for i, k in enumerate(add) if k.get('BundlePath') == 'Lilu.kext')
        if verbs:   # 本家 AppleALC（verb の口のため）、Lilu の次、SimpleHDA の前
            add.insert(i + 1, {'Arch': 'x86_64', 'BundlePath': 'AppleALC.kext', 'Comment': 'codec verbs (alc-verb)', 'Enabled': True,
                               'ExecutablePath': 'Contents/MacOS/AppleALC', 'MaxKernel': '', 'MinKernel': '25.0.0', 'PlistPath': 'Contents/Info.plist'})
            i += 1
        add.insert(i + 1, {'Arch': 'x86_64', 'BundlePath': 'SimpleHDA.kext', 'Comment': 'AppleHDA on Tahoe (AppleALC inside)',
                           'Enabled': True, 'ExecutablePath': 'Contents/MacOS/SimpleHDA', 'MaxKernel': '', 'MinKernel': '25.0.0',
                           'PlistPath': 'Contents/Info.plist'})
        c['Kernel']['Quirks']['DisableLinkeditJettison'] = True
        dp.setdefault(hdef, {})['layout-id'] = layout.to_bytes(4, 'little')
        ba += ['shda-lang=en'] + (['-shdavd'] if generic else []) + (['alcverbs=1'] if verbs else [])
        what = f'SimpleHDA を Lilu の次に、layout-id {layout}' + ('、汎用ドライバ' if generic else '')
    else:
        if hdef in dp: dp[hdef].pop('layout-id', None); dp[hdef] or dp.pop(hdef)
        what = 'SimpleHDA を外した'
    nv['boot-args'] = ' '.join(ba)
    plistlib.dump(c, open(p, 'wb')); print('  ', os.path.basename(p), what)
PY
  if [ $act = remove ]; then rm -rf "$oc/Kexts/SimpleHDA.kext" "$oc/Kexts/AppleALC.kext"; fi
done
HAL=/Library/Audio/Plug-Ins/SimpleHDA
if [ $dry = 1 ]; then echo "[dry-run] HAL プラグイン（Apple 署名の AppleHDAHALPlugIn）を $HAL に入れる"
elif [ $act = add ]; then
  X=$(mktemp -d); pkgutil --expand-full "$P/SimpleHDA-HAL-1.0.3.pkg" "$X/p" >/dev/null
  B=$X/p/Payload/Library/Audio/Plug-Ins/SimpleHDA/AppleHDAHALPlugIn.bundle
  sig=$(codesign -dv --verbose=2 "$B" 2>&1 || true)   # grep -q に直接つなぐと pipefail で SIGPIPE が失敗になる
  case "$sig" in *'Authority=Apple Root CA'*) ;; *) echo "HAL プラグインが Apple 署名ではありません" >&2; exit 1 ;; esac
  rm -rf "$HAL"; mkdir -p "$HAL"; ditto "$B" "$HAL/AppleHDAHALPlugIn.bundle"; chown -R root:wheel "$HAL"; rm -rf "$X"
  echo "HAL プラグインを入れました"
else rm -rf "$HAL"; fi
sync; echo "再起動で反映されます。"
