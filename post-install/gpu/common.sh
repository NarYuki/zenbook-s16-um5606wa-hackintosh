# gpu-install.sh / gpu-remove.sh 共通（source して使う）。
# 上流のインストーラ（Shrewdzl/strix-point-radeon-macos v1.0-preview）は PhxGPU を
# /System/Library/CoreServices/CoreTypes.bundle/Contents/Library/PhxGPU に書く。このフォルダは Apple 純正の firmlink
# （/usr/share/firmlinks）で実体はデータボリュームにあるので、封印されたシステムボリュームは変わらない。
# 書き込みに必要なのは SIP の緩和（restricted フラグのため。config-gpu の 0x87F）だけ。

GPU_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG_TGZ="$GPU_DIR/pkg/strix-point-radeon-macos-v1.0-preview.tar.gz"
PKG_FW="$GPU_DIR/pkg/amdgpu-fw-20260916"
PKG_WORK=/Users/Shared/strix-gpu-pkg            # 展開先（インストーラが自分の場所から scripts/ や launchd/ を読む）
PHXGPU_PARENT=/System/Library/CoreServices/CoreTypes.bundle/Contents/Library
PHXGPU_DIR="$PHXGPU_PARENT/PhxGPU"

die() { echo "エラー: $*" >&2; exit 1; }

# 配布物を検証して展開する
pkg_prepare() {
  ( cd "$GPU_DIR/pkg" && shasum -a 256 -c "$(basename "$PKG_TGZ").sha256" >/dev/null ) || die "配布物の SHA256 が一致しません: $PKG_TGZ"
  rm -rf "$PKG_WORK"; mkdir -p "$PKG_WORK"
  tar xzf "$PKG_TGZ" -C "$PKG_WORK" --strip-components 1
  # 26.7 の kmutil には --aux-path が無い（--auxiliary-path / -A）。上流は古い kmutil で検証されている
  if ! kmutil create --help 2>&1 | grep -q -- '--aux-path'; then
    grep -q '"--aux-path",' "$PKG_WORK/scripts/install_gpu.py" || die "install_gpu.py に --aux-path が見つかりません（配布物の版が違う？）"
    sed -i '' 's/"--aux-path",/"--auxiliary-path",/' "$PKG_WORK/scripts/install_gpu.py"
  fi
  # 配布物の StrixAMDFB は ___chkstk_darwin を参照していて kmutil に拒否される。作り直したものに差し替える
  local fixed="$GPU_DIR/fixed/StrixAMDFB.kext"
  [ -d "$fixed" ] || die "$fixed がありません。bash post-install/gpu/build-strixamdfb.sh で作ってください"
  nm -m "$fixed/Contents/MacOS/StrixAMDFB" | grep -q chkstk && die "$fixed に ___chkstk_darwin が残っています"
  rm -rf "$PKG_WORK/kexts/StrixAMDFB.kext"
  cp -R "$fixed" "$PKG_WORK/kexts/StrixAMDFB.kext"
  echo "StrixAMDFB.kext を -fno-stack-check で作り直したものに差し替えました"
}

# PhxGPU の置き場所がデータボリュームへの firmlink であること（= システムボリュームの封印に触れない）を確かめる
check_firmlink() {
  grep -q "^$PHXGPU_PARENT[[:space:]]" /usr/share/firmlinks ||
    die "$PHXGPU_PARENT が firmlink ではありません（このmacOSではシステムボリュームへの書き込みになるので中止）"
}

sip_relaxed() { csrutil status 2>/dev/null | grep -qiE 'disabled|unknown \(Custom'; }
