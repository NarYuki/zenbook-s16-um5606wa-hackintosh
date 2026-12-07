#!/bin/bash
# 起動に使った EFI の設定（config*.plist）に、省電力と表示の高速化を入れる。再起動で反映。
# 1) PCIe の省電力（ASPM L1）: OpenCore の DeviceProperties に pci-aspm-default = 2（L1）を入れる。
# 本物の Mac と同じ仕組みで、IOPCIFamily が起動時にリンク制御レジスタへ書く。待機中にリンクが寝るので、
# SSD・Wi-Fi・カードリーダーと SoC が深い省電力状態に入れるようになる。
# 対象（どれもリンク能力で L1 対応を確認済み）: 接続口 GPP3/GPP4/GPP5（Pci(0x2,0x1..3)）と、その先の
#   SSD（Micron 2550）、カードリーダー（GL9755）、Wi-Fi（MT7925）。
# 2) 890M（nmxamd=1 の設定だけ）: boot-args に nmxhwcur=1（カーソルを表示回路のカーソル面で出す。WindowServer が
#    カーソルが動くたびに画面全体を描き直さなくなる）と nmxhwcolor=1（色の補正を GPU の全画面パスではなく表示回路でやる。
#    1 フレームあたりの GPU の仕事が減る）を足す。どちらも GA403WM で out-51 から使われている NMXGPU/NMXAccel の機能。
#   sudo bash post-install/efi-tune.sh            入れる
#   sudo bash post-install/efi-tune.sh --remove   外す
# 元の設定は config*.plist.pre-tune に残す。おかしくなったら --remove（または OpenCore ピッカーで別の設定）。
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "sudo を付けて実行してください"; exit 1; }
. "$(dirname "$0")/esp.sh"
act=add; [ "${1:-}" = "--remove" ] && act=remove
find_oc_esps
for f in "${OC_ESPS[@]}"; do
  oc="${f#*|}/EFI/OC"; echo "== $oc"
  /usr/bin/python3 -I - "$act" "$oc"/config*.plist <<'PY'
import plistlib, shutil, sys, os
act, files = sys.argv[1], sys.argv[2:]
L1 = (2).to_bytes(4, 'little')
paths = [f'PciRoot(0x0)/Pci(0x2,{fn})' for fn in ('0x1', '0x2', '0x3')]
paths += [p + '/Pci(0x0,0x0)' for p in paths]
for p in files:
    if not p.endswith('.plist'): continue
    c = plistlib.load(open(p, 'rb'))
    add = c.setdefault('DeviceProperties', {}).setdefault('Add', {})
    if act == 'add':
        if not os.path.exists(p + '.pre-tune'): shutil.copy2(p, p + '.pre-tune')
        for d in paths: add.setdefault(d, {})['pci-aspm-default'] = L1
    else:
        for d in paths:
            if d in add:
                add[d].pop('pci-aspm-default', None)
                if not add[d]: del add[d]
    nv = c.get('NVRAM', {}).get('Add', {}).get('7C436110-AB2A-4BBB-A880-FE41995C9F82', {})
    ba = nv.get('boot-args', '').split(); extra = ''
    if 'nmxamd=1' in ba:
        ba = [a for a in ba if not a.startswith(('nmxhwcur=', 'nmxhwcolor=', '-nmxnoscale'))]
        # -nmxnoscale: HiDPI の拡大縮小モードを出さない。縮小で DC がパイプを 2 本に分けると NMXGPU が落ちる
        # （dcn20_build_pipe_pix_clk_params の NULL 参照、2026-12-07 のパニック 2 件）。直るまでは常に付ける
        if act == 'add': ba += ['nmxhwcur=1', 'nmxhwcolor=1', '-nmxnoscale']
        nv['boot-args'] = ' '.join(ba); extra = '、カーソル面と色補正 ' + ('入れた' if act == 'add' else '外した')
    plistlib.dump(c, open(p, 'wb'))
    print('  ', os.path.basename(p), 'ASPM L1 ' + ('入れた' if act == 'add' else '外した') + extra)
PY
done
sync; echo "再起動で反映されます。"
