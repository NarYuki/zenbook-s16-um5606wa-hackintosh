#!/bin/bash
# ALC294 の中身を読む（読むだけ）: 全ウィジェットの種類、ピンの既定設定・能力・制御、接続先と今の選択、アンプの値。
# 前提: sudo bash post-install/audio-install.sh --verbs で alcverbs=1 を入れて再起動、bash post-install/audio/build.sh。
#   bash post-install/audio/zbcodec.sh > ~/alc294.txt
set -u
V="$(cd "$(dirname "$0")" && pwd)/out/alc-verb"
[ -x "$V" ] || { echo "先に bash post-install/audio/build.sh" >&2; exit 1; }
ioreg -rc ALCUserClientProvider -d1 | grep -q ALCUserClientProvider || { echo "alcverbs=1 で起動していません（audio-install.sh --verbs）" >&2; exit 1; }
q() { "$V" -q "$1" "$2" "$3" 2>/dev/null | tail -1 | grep -oE '0x[0-9a-fA-F]+' | tail -1; }
echo "vendor $(q 0x00 0xF00 0x00) subsys $(q 0x01 0xF20 0) rev $(q 0x00 0xF00 0x02)"
types=(AOUT AIN MIX SEL PIN PWR VOL BEEP 8 9 a b c d e VENDOR)
for n in $(seq 2 36); do
  nid=$(printf '0x%02x' $n); cap=$(q $nid 0xF00 0x09); [ -z "$cap" ] && continue
  t=$(( (cap >> 20) & 0xf )); line="$nid ${types[$t]} cap=$cap"
  if [ $(( cap & 0x100 )) != 0 ]; then   # connection list
    len=$(( $(q $nid 0xF00 0x0e) & 0x7f )); conns=""
    for i in $(seq 0 4 $((len - 1))); do v=$(q $nid 0xF02 $i); for b in 0 8 16 24; do [ $((i + b / 8)) -lt $len ] && conns+="$(printf '0x%02x ' $(( (v >> b) & 0xff )))"; done; done
    line+=" conn=[${conns% }] sel=$(q $nid 0xF01 0)"
  fi
  case $t in
    4) line+=" defcfg=$(q $nid 0xF1C 0) pincap=$(q $nid 0xF00 0x0c) pinctl=$(q $nid 0xF07 0) eapd=$(q $nid 0xF0C 0)" ;;
    0) line+=" conv=$(q $nid 0xF06 0) fmt=$(q $nid 0xA00 0)" ;;
  esac
  [ $(( cap & 0x4 )) != 0 ] && line+=" outamp=$(q $nid 0xB00 0xa000)/$(q $nid 0xB00 0x8000)"
  [ $(( cap & 0x2 )) != 0 ] && line+=" inamp0=$(q $nid 0xB00 0x2000)/$(q $nid 0xB00 0x0000)"
  echo "$line"
done
