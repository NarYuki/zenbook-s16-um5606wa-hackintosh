#!/bin/bash
# Copy the OpenCore EFI and macOS recovery onto an already-mounted FAT32 USB partition.
# Does not format anything. Usage: tools/write-usb.sh /run/media/$USER/<label>
set -e
R="$(cd "$(dirname "$0")/.." && pwd)"
M="${1:?usage: write-usb.sh <mountpoint of FAT32 USB partition>}"
[ -d "$M" ] && mountpoint -q "$M" || { echo "$M is not a mountpoint"; exit 1; }
[ "$(findmnt -no FSTYPE "$M")" = vfat ] || { echo "$M is not FAT32 (vfat)"; exit 1; }
if [ -e "$M/EFI" ] && [ ! -e "$M/EFI/OC/OpenCore.efi" ]; then
  echo "$M/EFI already exists and is not OpenCore - refusing to overwrite"; exit 1
fi
mkdir -p "$M/EFI" "$M/com.apple.recovery.boot"
cp -rT "$R/EFI" "$M/EFI"
cp "$R"/recovery/com.apple.recovery.boot/BaseSystem.{dmg,chunklist} "$M/com.apple.recovery.boot/"
sync
echo "done: $(du -sh "$M/EFI" "$M/com.apple.recovery.boot" | tr '\n' ' ')"
