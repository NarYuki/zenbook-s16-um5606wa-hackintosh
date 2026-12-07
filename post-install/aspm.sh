#!/bin/bash
# PCIe の省電力（ASPM L1）を有効にする。OpenCore の DeviceProperties に pci-aspm-default = 2（L1）を入れる。
# 本物の Mac と同じ仕組みで、IOPCIFamily が起動時にリンク制御レジスタへ書く。待機中にリンクが寝るので、
# SSD・Wi-Fi・カードリーダーと SoC が深い省電力状態に入れるようになる。
# 対象（どれもリンク能力で L1 対応を確認済み）: 接続口 GPP3/GPP4/GPP5（Pci(0x2,0x1..3)）と、その先の
#   SSD（Micron 2550）、カードリーダー（GL9755）、Wi-Fi（MT7925）。
#   sudo bash post-install/aspm.sh            起動に使った EFI の config*.plist 全部に入れる（再起動で反映）
#   sudo bash post-install/aspm.sh --remove   外す
# 元の設定は config*.plist.pre-aspm に残す。おかしくなったら --remove（または OpenCore ピッカーで別の設定）。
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
        if not os.path.exists(p + '.pre-aspm'): shutil.copy2(p, p + '.pre-aspm')
        for d in paths: add.setdefault(d, {})['pci-aspm-default'] = L1
    else:
        for d in paths:
            if d in add:
                add[d].pop('pci-aspm-default', None)
                if not add[d]: del add[d]
    plistlib.dump(c, open(p, 'wb'))
    print('  ', os.path.basename(p), 'ASPM L1 ' + ('入れた' if act == 'add' else '外した'))
PY
done
sync; echo "再起動で反映されます。"
