#!/bin/bash
# 内蔵パネルの EDID（解像度と物理サイズ）から、macOS の「ディスプレイ」設定に出す HiDPI の選択肢を自動で作る。
#   sudo bash post-install/hidpi.sh --dry-run   作る選択肢を表示するだけ
#   sudo bash post-install/hidpi.sh             ディスプレイの上書き設定を書く（ログアウト or 再起動で反映）
#   sudo bash post-install/hidpi.sh --remove    上書き設定を消して macOS の既定に戻す
# 選び方: Apple のノートの初期設定は「1 インチあたり約 120〜127 pt」（MacBook Pro 16 が 1728 pt / 14.1 in = 123）。
#   これを中心に、約 95〜145 pt/in の範囲で 16:10 の「〜相当」を並べる。HiDPI は描く大きさがその 2 倍なので、
#   上を広げすぎると GPU の仕事（= 電池）が増える。上限はパネル画素数の約 1.8 倍（2880x1800 なら 1920x1200 相当）。
# 書く場所: /Library/Displays/Contents/Resources/Overrides/DisplayVendorID-<16進>/DisplayProductID-<16進>
#   （CoreDisplay が読む Apple の仕組み。ただし中間の大きさは、GPU ドライバが拡大縮小（IOFBScalerInfo）を
#   申告したときだけ出る。今の NMXAMDFB は固定の 1 モードなので、出るのは 2880x1800 と 1440x900 だけ）
set -euo pipefail
mode=apply
case "${1:-}" in --dry-run) mode=dry ;; --remove) mode=remove ;; "") ;; *) echo "不明な引数: $1" >&2; exit 1 ;; esac
[ $mode = dry ] || [ "$(id -u)" = 0 ] || { echo "sudo を付けて実行してください" >&2; exit 1; }

# 内蔵ディスプレイの EDID（最初に見つかった IODisplayEDID。外部ディスプレイを外しておくこと）
edid=$(ioreg -l -w0 | awk -F'<|>' '/"IODisplayEDID" = </ && !e {print $2; e=1}')   # exit しない（pipefail で SIGPIPE になる）
[ -n "$edid" ] || { echo "EDID が見つかりません" >&2; exit 1; }

/usr/bin/python3 -I - "$mode" "$edid" <<'EOF'
import os, plistlib, shutil, struct, sys
mode, hexedid = sys.argv[1], sys.argv[2]
e = bytes.fromhex(hexedid)
assert e[:8] == bytes.fromhex('00ffffffffffff00'), 'EDID の形式が違う'
vendor = int.from_bytes(e[8:10], 'big'); product = int.from_bytes(e[10:12], 'little')
d = e[54:72]                                   # 最初の詳細タイミング = パネル本来の解像度
w = d[2] | ((d[4] & 0xf0) << 4); h = d[5] | ((d[7] & 0xf0) << 4)
wmm = d[12] | ((d[14] & 0xf0) << 4); hmm = d[13] | ((d[14] & 0x0f) << 8)
if not wmm: wmm, hmm = e[21] * 10, e[22] * 10   # 詳細タイミングに大きさが無ければ基本ブロックの cm
win = wmm / 25.4
print(f'パネル: {w}x{h}, {wmm}x{hmm} mm（{(wmm**2 + hmm**2) ** .5 / 25.4:.1f} インチ）, '
      f'VendorID {vendor:#06x} ProductID {product:#06x}')

d_dir = f'/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-{vendor:x}'
path = f'{d_dir}/DisplayProductID-{product:x}'
if mode == 'remove':
    if os.path.exists(path): os.remove(path); print('消しました:', path)
    else: print('上書き設定はありません')
    sys.exit(0)

aspect = h / w
maxw = int((w * h * 1.8 / aspect) ** .5 / 2)    # HiDPI で描く画素数がパネルの約 1.8 倍まで
cands, seen = [], set()
for ppi in (95, 105, 115, 123, 130, 138, 145):
    lw = round(win * ppi / 16) * 16             # 16 の倍数（縦も整数になりやすい）
    lh = round(lw * aspect / 2) * 2
    if lw > maxw or lw >= w or lw in seen or abs(lw - w // 2) < w // 40: continue   # ちょうど 2 倍に近すぎるものは省く
    seen.add(lw); cands.append((lw, lh, lw / win))
if w // 2 not in seen: cands.append((w // 2, h // 2, w / 2 / win))   # ちょうど 2 倍（くっきり）も必ず入れる
cands.sort()
default = min(cands, key=lambda c: abs(c[2] - 123))
for lw, lh, ppi in cands:
    tag = '  ← おすすめ（Apple のノートの初期設定に近い）' if (lw, lh, ppi) == default else ''
    sharp = '（画素ちょうど 2 倍）' if lw * 2 == w else ''
    print(f'  {lw}x{lh} 相当  {ppi:5.1f} pt/in  描画 {lw*2}x{lh*2}{sharp}{tag}')

def entry(bw, bh, hidpi):
    return struct.pack('>IIII', bw, bh, 1, 0x200000) if hidpi else struct.pack('>II', bw, bh)
res = [entry(lw * 2, lh * 2, True) for lw, lh, _ in cands] + [entry(lw, lh, False) for lw, lh, _ in cands]
pl = {'DisplayProductName': 'Built-in Display', 'DisplayVendorID': vendor, 'DisplayProductID': product,
      'scale-resolutions': res}
if mode == 'dry':
    print('（dry-run: 書くのは', path, '）'); sys.exit(0)
os.makedirs(d_dir, exist_ok=True)
if os.path.exists(path) and not os.path.exists(path + '.orig'): shutil.copy2(path, path + '.orig')
with open(path, 'wb') as f: plistlib.dump(pl, f)
os.chmod(path, 0o644)
print('書きました:', path)
print('ログアウトか再起動のあと、システム設定 → ディスプレイ で選べます（「おすすめ」を選んでください）')
EOF
