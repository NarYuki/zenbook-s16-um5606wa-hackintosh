#!/bin/bash
# 起動時に NMXAccel の zero-copy flip（debug.nmxaccel_flip=1）をオンにする。nmx-install.sh --accel が
# /Library/NullMoth/nmx-flip.sh と /Library/LaunchDaemons/com.zenbook.nmx-flip.plist に入れる。
# 1 = GPU が描いた IOSurface をそのまま表示（CPU は画面のデータをコピーしない）。flip が失敗したフレームだけ NMXAccel が
#     CPU コピーに落ちるので、その回数（nmxaccel_flip_fallback など）を 60 秒後に /Library/NullMoth/nmx-flip.log に残す。
# NMXAccel の sysctl は AuxKC の kext が載ってから現れるので最大 120 秒待つ。
LOG=/Library/NullMoth/nmx-flip.log
for i in $(seq 1 240); do
  if /usr/sbin/sysctl -n debug.nmxaccel_flip >/dev/null 2>&1; then
    /usr/sbin/sysctl -w debug.nmxaccel_flip=1 >/dev/null
    echo "$(date) flip mode 1 after $((i / 2)) s, api $(/usr/sbin/sysctl -n debug.nmxaccel_flip_api 2>/dev/null)" > $LOG
    sleep 60
    { echo "-- 60 s later"; /usr/sbin/sysctl debug 2>/dev/null | grep -E 'nmxaccel_(flip|beam|kfence)'; } >> $LOG
    exit 0
  fi
  /usr/bin/perl -e 'select(undef,undef,undef,0.5)'
done
echo "$(date) debug.nmxaccel_flip never appeared (NMXAccel not loaded)" > $LOG
