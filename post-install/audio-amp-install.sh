#!/bin/bash
# 音声 手順 2（AUDIO.md）: CS35L56 アンプ ×4 を動かす。ZenbookAmp.kext は VoodooI2C（OpenCore が読み込む）に依存するので
# EFI に入れ、VoodooI2C の次に読ませる。zbampctl の常駐（LaunchDaemon）が起動時とスリープ復帰時にファームウェアを書き込み、
# I2S の受け口を設定して再生状態にする。保護のしきい値には触らない。手順 1（audio-install.sh）を先に入れておくこと。
#   bash post-install/audio/build.sh                      先に作る（sudo 不要）
#   sudo bash post-install/audio-amp-install.sh [--vol dB]  既定 -20 dB（アンプ側の音量。macOS の音量とは別）
#   sudo bash post-install/audio-amp-install.sh --remove
# 起動後: sudo zbampctl status（4 個の状態）、ログ /var/log/zbamp.log
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; O=$HERE/audio/out
. "$HERE/esp.sh"
act=add VOL=-20
while [ $# -gt 0 ]; do case "$1" in --vol) VOL=$2; shift ;; --remove) act=remove ;; *) echo "不明な引数: $1" >&2; exit 1 ;; esac; shift; done
[ "$(id -u)" = 0 ] || { echo "sudo を付けて実行してください" >&2; exit 1; }
LABEL=com.zenbook.zbamp; PL=/Library/LaunchDaemons/$LABEL.plist; FW=/usr/local/share/zbamp/fw
launchctl bootout system/$LABEL 2>/dev/null || true
if [ $act = add ]; then
  [ -x "$O/zbampctl" ] && [ -d "$O/ZenbookAmp.kext" ] || { echo "先に bash post-install/audio/build.sh" >&2; exit 1; }
fi
find_oc_esps
for f in "${OC_ESPS[@]}"; do
  oc="${f#*|}/EFI/OC"; echo "== $oc"
  rm -rf "$oc/Kexts/ZenbookAmp.kext"
  [ $act = add ] && ditto "$O/ZenbookAmp.kext" "$oc/Kexts/ZenbookAmp.kext"
  /usr/bin/python3 -I - "$act" "$oc"/config*.plist <<'PY'
import plistlib, shutil, sys, os
act, files = sys.argv[1], sys.argv[2:]
for p in files:
    if not p.endswith('.plist'): continue
    c = plistlib.load(open(p, 'rb')); add = c['Kernel']['Add']
    vi = [i for i, k in enumerate(add) if k.get('BundlePath') == 'VoodooI2C.kext' and k.get('Enabled')]
    add[:] = [k for k in add if k.get('BundlePath') != 'ZenbookAmp.kext']
    if act == 'add':
        vi = [i for i, k in enumerate(add) if k.get('BundlePath') == 'VoodooI2C.kext' and k.get('Enabled')]
        if not vi: print('  ', os.path.basename(p), 'VoodooI2C が無いので入れない'); continue
        if not os.path.exists(p + '.pre-amp'): shutil.copy2(p, p + '.pre-amp')
        add.insert(vi[0] + 1, {'Arch': 'x86_64', 'BundlePath': 'ZenbookAmp.kext', 'Comment': 'CS35L56 x4 over I2C (audio step 2)',
                               'Enabled': True, 'ExecutablePath': 'Contents/MacOS/ZenbookAmp', 'MaxKernel': '', 'MinKernel': '25.0.0',
                               'PlistPath': 'Contents/Info.plist'})
    plistlib.dump(c, open(p, 'wb')); print('  ', os.path.basename(p), 'ZenbookAmp ' + ('を VoodooI2C の次に' if act == 'add' else 'を外した'))
PY
done
if [ $act = remove ]; then
  rm -f "$PL" /usr/local/bin/zbampctl; rm -rf /usr/local/share/zbamp
  echo "外しました。再起動してください（アンプは次のリセットまで今の状態のまま）。"; exit 0
fi
mkdir -p "$FW" /usr/local/bin
install -o root -g wheel -m 755 "$O/zbampctl" /usr/local/bin/zbampctl
for f in "$HERE"/audio/dl/fw/*.wmfw "$HERE"/audio/dl/fw/*.bin; do install -o root -g wheel -m 644 "$f" "$FW/"; done
/usr/bin/python3 -I -c '
import plistlib, sys
plistlib.dump({"Label": sys.argv[2], "ProgramArguments": ["/usr/local/bin/zbampctl", "daemon", "--fw", sys.argv[3], "--vol", sys.argv[4]],
  "RunAtLoad": True, "KeepAlive": True, "ThrottleInterval": 30,
  "StandardOutPath": "/var/log/zbamp.log", "StandardErrorPath": "/var/log/zbamp.log"}, open(sys.argv[1], "wb"))' "$PL" $LABEL "$FW" "$VOL"
chown root:wheel "$PL"; chmod 644 "$PL"
sync
if kextstat -l -b com.zenbook.ZenbookAmp 2>/dev/null | grep -q ZenbookAmp; then   # kext は動いている: 常駐だけ入れ直せば足りる
  launchctl bootstrap system "$PL" && echo "入れました（常駐を起動し直しました。再起動は不要）。sudo zbampctl temps、ログ /var/log/zbamp.log"
else
  echo "入れました。再起動してください。起動後: sudo zbampctl status、ログ /var/log/zbamp.log"
fi
