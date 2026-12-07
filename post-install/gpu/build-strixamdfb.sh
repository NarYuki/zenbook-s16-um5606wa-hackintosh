#!/bin/bash
# StrixAMDFB.kext を -fno-stack-check 付きでソースから作り直す（出力: post-install/gpu/fixed/StrixAMDFB.kext）。
#   bash post-install/gpu/build-strixamdfb.sh        （sudo 不要。Xcode コマンドラインツールが必要）
# 理由: 配布物 v1.0-preview の StrixAMDFB は -target macos15.0 でビルドされ、大きなスタックを使う関数に
# ___chkstk_darwin（カーネルに無い）の呼び出しが入っている。macOS 26.7 の kmutil は
# "Has weak references but does not test for them" で AuxKC に入れるのを拒否する（入れても呼ばれた時点でパニック）。
# 変更はコンパイラオプションに -fno-stack-check を足すことだけ。ソースは同じタグ v1.0-preview（SHA256 固定）。
# ライセンス: PolyForm Noncommercial 1.0.0（上流と同じ。非商用利用のみ）。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
URL=https://github.com/Shrewdzl/strix-point-radeon-macos/archive/refs/tags/v1.0-preview.zip
SHA=0cb69ecc9984920d66b317410d0aded7bb1fe49bdadf1f43e787a8c0538b5e90
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
curl -sSfL -o "$W/src.zip" "$URL"
echo "$SHA  $W/src.zip" | shasum -a 256 -c - >/dev/null || { echo "ソースの SHA256 が一致しません" >&2; exit 1; }
unzip -q "$W/src.zip" -d "$W"
S="$W/strix-point-radeon-macos-1.0-preview/kernel/StrixAMDFB"
grep -q -- '-mkernel \\' "$S/Makefile" || { echo "Makefile の形が想定と違います" >&2; exit 1; }
sed -i '' 's/-mkernel \\/-mkernel -fno-stack-check \\/' "$S/Makefile"
make -s -C "$S" BUILD_DIR="$W/out" all >/dev/null
K="$W/out/StrixAMDFB.kext"
if nm -m "$K/Contents/MacOS/StrixAMDFB" | grep -q chkstk; then echo "まだ ___chkstk_darwin が残っています" >&2; exit 1; fi
rm -rf "$HERE/fixed/StrixAMDFB.kext"; mkdir -p "$HERE/fixed"
cp -R "$K" "$HERE/fixed/"
cp "$W/strix-point-radeon-macos-1.0-preview/LICENSE" "$HERE/fixed/LICENSE-strix-point-radeon-macos"
echo "作成: $HERE/fixed/StrixAMDFB.kext"
