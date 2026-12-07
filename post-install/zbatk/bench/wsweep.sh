#!/bin/bash
# CPU のワッパ比較: 性能モード（ZenbookAtk）× ブースト × EPP（AmdCppc）を順に切り替え、1 スレッドと全コアで wbench を回す。
# 終わったら zbpolicy に設定を読み直させて元に戻す。電源につないだまま、ほかのアプリを閉じて実行すること（18 通り、約 15 分）。
#   bash post-install/zbatk/bench/build.sh && sudo bash post-install/zbatk/bench/wsweep.sh | tee ~/wsweep.txt
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; B=$HERE/out/wbench
[ "$(id -u)" = 0 ] || { echo "sudo を付けて実行してください" >&2; exit 1; }
[ -x "$B" ] || { echo "先に bash $HERE/build.sh" >&2; exit 1; }
cool() { for i in $(seq 1 30); do t=$(sysctl -n debug.amdcppc.sensors | sed -E 's/.*tctl=([0-9]+).*/\1/'); [ "$t" -lt 60000 ] && break; sleep 2; done; }
run() {  # mode boost epp
  sysctl -q debug.zbatk.mode=$1 debug.amdcppc.cppc=1 debug.amdcppc.boost=$2 debug.amdcppc.epp=$3 >/dev/null
  cool; sleep 3
  printf "mode %-11s boost %d epp %3d | " "$(case $1 in 0) echo standard;; 1) echo performance;; 2) echo whisper;; esac)" $2 $3
  "$B" 1 10 | tr -s ' ' | tr '\n' ' '; printf "| "
  "$B" "$(sysctl -n hw.ncpu)" 20
}
echo "AC: $(pmset -g ps | head -1)"; "$B" 0 5
for m in 0 1 2; do for b in 1 0; do for e in 0 128 255; do run $m $b $e; done; done; done
sysctl -q debug.amdcppc.boost=1 >/dev/null; pkill -HUP -x zbpolicy; echo "元の設定に戻しました（zbpolicy が読み直し）"
