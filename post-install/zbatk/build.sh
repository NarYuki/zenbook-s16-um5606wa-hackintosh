#!/bin/bash
# ZenbookAtk.kext と AmdCppc.kext（thanhnndev/rog-control-macos、Strix Point 用 CPU 省電力）を作る。sudo 不要。
#   bash post-install/zbatk/build.sh      -> post-install/zbatk/out/
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; OUT=$HERE/out; W=${W:-$HOME/strix890m}
ROG_COMMIT=bbc6d53
SDK="$(xcrun --show-sdk-path)"; KH="$SDK/System/Library/Frameworks/Kernel.framework/Headers"
kext() {   # $1 name, $2 bundle id, $3 version, $4 info.plist, $5.. sources
  local n=$1 id=$2 ver=$3 plist=$4; shift 4
  local k=$OUT/$n.kext o=$(mktemp -d)
  mkdir -p "$k/Contents/MacOS"
  cat > "$o/kmod_info.c" <<C
#include <mach/mach_types.h>
extern kern_return_t _start(kmod_info_t *ki, void *data);
extern kern_return_t _stop(kmod_info_t *ki, void *data);
__attribute__((visibility("default"))) KMOD_EXPLICIT_DECL($id, "$ver", _start, _stop)
__private_extern__ kmod_start_func_t *_realmain = 0;
__private_extern__ kmod_stop_func_t *_antimain = 0;
__private_extern__ int _kext_apple_cc = __APPLE_CC__;
C
  local objs=()
  for s in "$@" "$o/kmod_info.c"; do
    local ob="$o/$(basename "$s").o"
    case "$s" in
      *.cpp) xcrun clang++ -arch x86_64 -mmacosx-version-min=26.0 -fapple-kext -mkernel -nostdinc -I"$KH" -DKERNEL -DKERNEL_PRIVATE \
               -DDRIVER_PRIVATE -DAPPLE -DNeXT -std=c++17 -fno-rtti -fno-exceptions -fno-builtin -fno-common -O2 -Wall \
               -Wno-inconsistent-missing-override -c "$s" -o "$ob" ;;
      *.c)   xcrun clang -arch x86_64 -mmacosx-version-min=26.0 -mkernel -nostdinc -I"$KH" -DKERNEL -O2 -c "$s" -o "$ob" ;;
    esac
    objs+=("$ob")
  done
  xcrun clang++ -arch x86_64 -mmacosx-version-min=26.0 -fapple-kext -nostdlib -Xlinker -kext -lkmodc++ -lkmod -lcc_kext \
    "${objs[@]}" -o "$k/Contents/MacOS/$n"
  cp "$plist" "$k/Contents/Info.plist"
  codesign -f -s - "$k" 2>/dev/null
  rm -rf "$o"; echo "$n.kext $(md5 -q "$k/Contents/MacOS/$n")"
}
rm -rf "$OUT"; mkdir -p "$OUT"
kext ZenbookAtk com.zenbook.ZenbookAtk 0.1.0 "$HERE/Info.plist" "$HERE/ZenbookAtk.cpp"
# AmdCppc（上流のまま。Strix Point = family 1Ah model 24h にだけ書き込む）
R=$W/rog-control
[ -d "$R/.git" ] || git clone -q https://github.com/thanhnndev/rog-control-macos.git "$R"
git -C "$R" fetch -q origin 2>/dev/null || true; git -C "$R" checkout -q "$ROG_COMMIT"
kext AmdCppc "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$R/kexts/AmdCppc/Info.plist")" \
  "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$R/kexts/AmdCppc/Info.plist")" "$R/kexts/AmdCppc/Info.plist" \
  $(ls "$R"/kexts/AmdCppc/*.cpp)
xcrun clang -Wall -Wextra -O2 -arch x86_64 "$HERE/zbpolicy.c" -framework CoreFoundation -framework IOKit -o "$OUT/zbpolicy"
codesign -f -s - "$OUT/zbpolicy" 2>/dev/null
echo "zbpolicy $(md5 -q "$OUT/zbpolicy")"
xcrun clang -Wall -O2 -arch x86_64 "$HERE/zbbright.c" -F/System/Library/PrivateFrameworks -framework DisplayServices \
  -framework ApplicationServices -framework IOKit -o "$OUT/zbbright"
codesign -f -s - "$OUT/zbbright" 2>/dev/null
echo "zbbright $(md5 -q "$OUT/zbbright")"
