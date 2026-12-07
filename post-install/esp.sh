# post-install スクリプト共通: OpenCore の入った EFI パーティションを探してマウントする（source して使う）。
#   find_oc_esps [--all]   結果は配列 OC_ESPS（要素は "disk0s1|/Volumes/EFI" の形）
# 対象の決め方:
#   1. OpenCore が NVRAM に残す boot-path（ExposeSensitiveData 0x8）から、今起動に使った EFI だけ
#   2. boot-path が無ければ（古い EFI）、内蔵ディスクの EFI だけ（USB は触らない）
#   --all を付けると USB も含めて OpenCore の入った EFI すべて

OC_ESPS=()

_esp_mount() {   # $1=disk0s1 -> mount point on stdout
  local mp; mp=$(diskutil info "$1" | awk -F': *' '/Mount Point/ {print $2}')
  [ -n "$mp" ] && { echo "$mp"; return 0; }       # マウント済み（sudo なしの dry-run でも見られる）
  diskutil mount "$1" >/dev/null 2>&1 || return 1
  diskutil info "$1" | awk -F': *' '/Mount Point/ {print $2}'
}

find_oc_esps() {
  local all=0 dev mp guid boot_guid=""
  [ "${1:-}" = "--all" ] && all=1
  if [ $all = 0 ]; then
    boot_guid=$(nvram 4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:boot-path 2>/dev/null |
      sed -nE 's/.*GPT,([0-9A-Fa-f-]{36}).*/\1/p' | tr a-f A-F) || true   # 無い（ExposeSensitiveData に 0x8 が無い）こともある
  fi
  for dev in $(diskutil list | awk '$2 == "EFI" {print $NF}'); do
    if [ $all = 0 ]; then
      if [ -n "$boot_guid" ]; then
        guid=$(diskutil info "$dev" | awk -F': *' '/Disk \/ Partition UUID/ {print toupper($2)}')
        [ "$guid" = "$boot_guid" ] || continue
      else
        diskutil info "$dev" | grep -E 'Device Location: +Internal' >/dev/null || continue   # -q は pipefail で SIGPIPE 失敗になりうる
      fi
    fi
    mp=$(_esp_mount "$dev") || continue
    [ -f "$mp/EFI/OC/OpenCore.efi" ] && [ -f "$mp/EFI/OC/config.plist" ] && OC_ESPS+=("$dev|$mp")
  done
  if [ ${#OC_ESPS[@]} = 0 ]; then
    echo "OpenCore の入った EFI パーティションが見つかりません（USB も対象にするなら --all）" >&2
    return 1
  fi
  if [ -n "$boot_guid" ]; then echo "対象: 今起動に使った EFI"; elif [ $all = 0 ]; then echo "対象: 内蔵ディスクの EFI（USB は触らない）"; else echo "対象: すべての EFI"; fi
}

# config.plist がどの config-*.plist と同じかを表示する（同じものが無ければ "custom"）
current_layer() {   # $1=.../EFI/OC
  local f
  for f in "$1"/config-*.plist; do
    case "$f" in *config-prev.plist|*config-before-*) continue ;; esac
    cmp -s "$1/config.plist" "$f" && { basename "$f" .plist | sed 's/^config-//'; return; }
  done
  echo custom
}
