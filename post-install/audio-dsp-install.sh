#!/bin/bash
# 内蔵スピーカーの音作り（BetterAudio の DSP、zbdsp）をユーザーの常駐（LaunchAgent）として入れる。sudo 不要。
#   bash post-install/audio-dsp-install.sh            ビルドして入れる（設定ファイルは既にあれば残す）
#   bash post-install/audio-dsp-install.sh --remove   外す（アプリはそのままスピーカーへ、アンプの保護は残る）
# 設定: ~/Library/Application Support/zbdsp/betteraudio.ini（保存すると 1 秒以内に反映。enabled = 0 で素通し＝聞き比べ用）
# ログ: ~/Library/Logs/zbdsp.log。初回に「システムオーディオ録音」の許可を求められる（許可しないと素通しのまま）。
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
D="$HOME/Library/Application Support/zbdsp"
PL="$HOME/Library/LaunchAgents/com.zenbook.zbdsp.plist"
launchctl bootout "gui/$(id -u)/com.zenbook.zbdsp" 2>/dev/null || true
if [ "${1:-}" = --remove ]; then rm -f "$PL" "$D/zbdsp"; echo "外しました（設定ファイルは残しています: $D）"; exit 0; fi
cd "$HERE/audio/zbdsp"
mkdir -p ../out
xcrun clang++ -std=c++17 -O2 -fobjc-arc -Wall -Wno-unused-function -I. zbdsp.mm -framework Foundation -framework CoreAudio \
  -sectcreate __TEXT __info_plist Info.plist -o ../out/zbdsp
# 許可（システムオーディオ収録）は署名の要件に付く。自己署名の証明書 zenbook-local-codesign（ログインキーチェーン）で
# 署名すると要件が「識別子 + 証明書」で固定され、作り直しても許可が残る。無ければアドホック署名（中身が変わると許可が外れる）
ID=-
security find-identity -p codesigning 2>/dev/null | grep -q '"zenbook-local-codesign"' && ID=zenbook-local-codesign
codesign -s "$ID" -f -i com.zenbook.zbdsp ../out/zbdsp
mkdir -p "$D" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
# 許可（システムオーディオ収録）は署名のハッシュに付く: 中身が同じなら置き換えない。変わったら許可を付け直す必要がある
OLDREQ=$(codesign -d -r- "$D/zbdsp" 2>/dev/null | grep designated || true)
NEWREQ=$(codesign -d -r- ../out/zbdsp 2>/dev/null | grep designated || true)
if cmp -s ../out/zbdsp "$D/zbdsp"; then :; elif [ "$ID" != - ] && [ "$OLDREQ" = "$NEWREQ" ]; then cp ../out/zbdsp "$D/zbdsp"; else
  cp ../out/zbdsp "$D/zbdsp"
  echo "zbdsp が新しくなりました: 設定 →「画面とシステムオーディオ収録」→「システムオーディオ収録のみ」で zbdsp を一度 − で消して ＋ で足し直してください"
  open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AudioCapture"; open -R "$D/zbdsp"
fi
[ -f "$D/betteraudio.ini" ] || cp betteraudio.ini "$D/betteraudio.ini"
/usr/bin/python3 -I - "$PL" "$D/zbdsp" "$HOME/Library/Logs/zbdsp.log" <<'PY'
import plistlib, sys
plistlib.dump({"Label": "com.zenbook.zbdsp", "ProgramArguments": [sys.argv[2]], "RunAtLoad": True, "KeepAlive": True,
               "ThrottleInterval": 5, "ProcessType": "Interactive", "StandardOutPath": sys.argv[3], "StandardErrorPath": sys.argv[3]},
              open(sys.argv[1], "wb"))
PY
launchctl bootstrap "gui/$(id -u)" "$PL"
sleep 2; tail -3 "$HOME/Library/Logs/zbdsp.log"
echo "入れました。聞き比べ: 設定ファイルの enabled = 0 / 1 を切り替えて保存"
