#!/bin/bash
# 音声 手順 2（AUDIO.md）: ZenbookAmp.kext（CS35L56 ×4 への I2C）と zbampctl（ファームウェアの書き込み・再生・音量）を作り、
# アンプのファームウェア（linux-firmware、Cirrus のライセンス。リポジトリには入れない）をハッシュを確かめて取ってくる。sudo 不要。
#   bash post-install/audio/build.sh   -> post-install/audio/out/
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; OUT=$HERE/out; FW=$HERE/dl/fw
SDK="$(xcrun --show-sdk-path)"; KH="$SDK/System/Library/Frameworks/Kernel.framework/Headers"
LF=https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/cirrus
fetch() {   # name url sha256
  [ -f "$FW/$1" ] && [ "$(shasum -a 256 "$FW/$1" | cut -d' ' -f1)" = "$3" ] && return 0
  curl -fsSL "$2" -o "$FW/$1"
  [ "$(shasum -a 256 "$FW/$1" | cut -d' ' -f1)" = "$3" ] || { rm -f "$FW/$1"; echo "$1: ハッシュが違います" >&2; exit 1; }
}
mkdir -p "$FW"
fetch CS35L56_Rev3.11.16.wmfw $LF/cs35l56/CS35L56_Rev3.11.16.wmfw 12c6d4fe63dc6a471473182dfdb72b1a91092e62db0038c48d9676d9566eff58
fetch cs35l56-b0-dsp1-misc-10431df3-amp1.bin $LF/cs35l56-b0-dsp1-misc-10431df3-amp1.bin c5559352d13bf29f1aacbcc716e825f51378531cc009a8e6318fe36c69d5e775
fetch cs35l56-b0-dsp1-misc-10431df3-amp2.bin $LF/cs35l56-b0-dsp1-misc-10431df3-amp2.bin be94f01fe3cfce0733f774a30200938593f9eb2f71a46884849461f56b0a5380
fetch cs35l56-b0-dsp1-misc-10431df3-amp3.bin $LF/cs35l56-b0-dsp1-misc-10431df3-amp3.bin e1b8177f7bfb6674d1167034bbb44f2a9390b1d050f03f5ae219a748c1f9425f
fetch cs35l56-b0-dsp1-misc-10431df3-amp4.bin $LF/cs35l56-b0-dsp1-misc-10431df3-amp4.bin e4f1326f08bd5c815904cf42b70f1de28c4199f8b67f5c6c0bd5b8a98d32f1a1
rm -rf "$OUT"; mkdir -p "$OUT"
# kext（VoodooI2C のヘッダは要らない: 使うのは非仮想関数 2 つだけで、シンボルは VoodooI2C が出している）
k=$OUT/ZenbookAmp.kext; o=$(mktemp -d); mkdir -p "$k/Contents/MacOS"
cat > "$o/kmod_info.c" <<C
#include <mach/mach_types.h>
extern kern_return_t _start(kmod_info_t *ki, void *data);
extern kern_return_t _stop(kmod_info_t *ki, void *data);
__attribute__((visibility("default"))) KMOD_EXPLICIT_DECL(com.zenbook.ZenbookAmp, "0.1.0", _start, _stop)
__private_extern__ kmod_start_func_t *_realmain = 0;
__private_extern__ kmod_stop_func_t *_antimain = 0;
__private_extern__ int _kext_apple_cc = __APPLE_CC__;
C
xcrun clang++ -arch x86_64 -mmacosx-version-min=26.0 -fapple-kext -mkernel -nostdinc -I"$KH" -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE \
  -DAPPLE -DNeXT -std=c++17 -fno-rtti -fno-exceptions -fno-builtin -fno-common -O2 -Wall -Wno-inconsistent-missing-override \
  -c "$HERE/zbamp/ZenbookAmp.cpp" -o "$o/a.o"
xcrun clang -arch x86_64 -mmacosx-version-min=26.0 -mkernel -nostdinc -I"$KH" -DKERNEL -O2 -c "$o/kmod_info.c" -o "$o/k.o"
xcrun clang++ -arch x86_64 -mmacosx-version-min=26.0 -fapple-kext -nostdlib -Xlinker -kext -lkmodc++ -lkmod -lcc_kext \
  "$o/a.o" "$o/k.o" -o "$k/Contents/MacOS/ZenbookAmp" 2>&1 | grep -v "built for newer" || true
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 0.1.0' -c 'Set :CFBundleVersion 0.1.0' "$HERE/zbamp/Info.plist" >/dev/null
cp "$HERE/zbamp/Info.plist" "$k/Contents/Info.plist"; codesign -f -s - "$k" 2>/dev/null; rm -rf "$o"
xcrun clang -O2 -Wall -Wno-unused-function -arch x86_64 "$HERE/zbamp/zbampctl.c" -framework IOKit -framework CoreFoundation -o "$OUT/zbampctl"
codesign -f -s - "$OUT/zbampctl" 2>/dev/null
# alc-verb（AppleALC の診断ツール、GPL-2.0。ソースは dl/ に取ってくるだけ）: コーデックの調査用（zbcodec.sh）
A=$HERE/dl/AppleALC; REV=ff01db21749271916d44605503499ceaa61d94b2
[ -d "$A/.git" ] || git clone -q --depth 1 https://github.com/acidanthera/AppleALC.git "$A"
[ "$(git -C "$A" rev-parse HEAD)" = $REV ] || { git -C "$A" fetch -q --depth 1 origin $REV && git -C "$A" checkout -q --detach $REV; }
xcrun clang -O2 -Wall -Wno-deprecated-declarations -arch x86_64 -I "$A/AppleALC" -I "$A/alc-verb" "$A/alc-verb/main.c" \
  -framework IOKit -framework CoreFoundation -o "$OUT/alc-verb"
for n in 1 2 3 4; do   # オフラインで 4 個とも読めることを確かめる
  "$OUT/zbampctl" --dry -a 0x3$((n - 1)) fwload "$FW/CS35L56_Rev3.11.16.wmfw" "$FW/cs35l56-b0-dsp1-misc-10431df3-amp$n.bin" | tail -1
done
echo "ZenbookAmp.kext $(md5 -q "$k/Contents/MacOS/ZenbookAmp"), zbampctl $(md5 -q "$OUT/zbampctl")"
