#!/bin/bash
# Radeon 890M ドライバ（thanhnndev の 890M 移植: NMXGPU / NMXAccel / RADV / NVMTLDriver）をソースから作る。sudo 不要。
#   bash post-install/nmx/build.sh                 取得 + ビルド + post-install/nmx/out/ にまとめる
#   W=/path bash post-install/nmx/build.sh         作業フォルダ（既定 ~/strix890m、約 2 GB）
# 必要: Xcode コマンドラインツール、ネット接続。Rust（~/.cargo）と Python 3.12（uv）が無ければ入れる（ホーム内のみ）。
# 出力（out/ は git に入れない）:
#   out/kexts/NMXGPU, NMXAccel, NMXAGDC.kext /Library/Extensions → AuxKC
#   out/firmware/amdgpu/*.bin                 /Library/NullMoth/firmware/amdgpu（NMXGPU が読む場所は固定）
#   out/GPUBundles/NVMTLDriver.bundle, nvmtl/ /Library/GPUBundles（Metal プラグイン、RADV、libdrm、Vulkan ローダ、翻訳器）
# ソースの版（上流と同じ。上流の手順にない部分の補足は各所のコメント）:
#   thanhnndev/nvidia-macos-driver タグ ga403wm-890m-out58（NMXGPU）/ ga403wm-890m-nmxaccel-e836fbeb（NMXAccel, NMXAGDC）/
#     ga403wm-890m-plugin-a6cec1b（翻訳器と NVMTLDriver）。thanhnndev/ga403wm-hackintosh（RADV のパッチ・許可リスト）
#   freebsd/drm-kmod c16de0f9fa, freebsd/freebsd-src 9d82546ac2（sys/compat/linuxkpi, sys/contrib/{ck,dev/acpica/include}）
#   NVIDIA/open-gpu-kernel-modules 610.57.04（NMXAccel のヘッダだけ）, Mesa bffd919, libdrm b97cbde,
#   Khronos glslang / Vulkan-Headers / Vulkan-Loader vulkan-sdk-1.4.363.0, linux-firmware 20260916
# ライセンス: NMXGPU/NMXAccel/NVMTLDriver は PolyForm Noncommercial 1.0.0（非商用のみ）。amdgpu は GPL/MIT、Mesa は MIT。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
W=${W:-$HOME/strix890m}; OUT="$HERE/out"; mkdir -p "$W"
log() { echo "== $*"; }
die() { echo "エラー: $*" >&2; exit 1; }
# 浅い取得（特定コミット/タグだけ）。$3 以降はスパースチェックアウトするフォルダ
fetch() {
  local dir=$1 url=$2 ref=$3; shift 3
  [ -e "$dir/.git" ] && return 0
  git init -q "$dir"
  if [ $# -gt 0 ]; then git -C "$dir" sparse-checkout init --cone; git -C "$dir" sparse-checkout set "$@"; fi
  git -C "$dir" fetch -q --depth 1 ${1:+--filter=blob:none} "$url" "$ref"
  git -C "$dir" checkout -q FETCH_HEAD
}
G=https://github.com
FORK_OUT=ga403wm-890m-out58 FORK_ACCEL=ga403wm-890m-nmxaccel-e836fbeb FORK_PLUGIN=ga403wm-890m-plugin-a6cec1b
VK=vulkan-sdk-1.4.363.0

# ---- 道具: Python 3.12 + meson/ninja/mako/cmake（Mesa は Python 3.10 以上が要る）、Rust
if [ ! -x "$W/venv/bin/meson" ]; then
  [ -x ~/.local/bin/uv ] || { curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh >/dev/null; }
  ~/.local/bin/uv python install 3.12 >/dev/null
  ~/.local/bin/uv venv -q -p 3.12 "$W/venv"
  ~/.local/bin/uv pip install -q -p "$W/venv/bin/python" meson ninja mako pyyaml packaging cmake
fi
[ -x ~/.cargo/bin/cargo ] || { curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --no-modify-path >/dev/null; }
export PATH="$W/venv/bin:$HOME/.cargo/bin:$PATH"

# ---- ソース
log ソース取得
fetch "$W/fork" $G/thanhnndev/nvidia-macos-driver.git "refs/tags/$FORK_OUT" gpu-port/xkpi gpu-port/patches kexts/NVRM
fetch "$W/fork-accel" $G/thanhnndev/nvidia-macos-driver.git "refs/tags/$FORK_ACCEL" build kexts/NVRM kexts/NMXAGDC gpu-port/xkpi/bsdcompat/include
# プラグインと翻訳器は上流 v2 リリースで動作確認された組（WindowServer が画面を持つ 890M の Metal デバイスを使える ownsDisplay 判定入り）
fetch "$W/fork-plugin" $G/thanhnndev/nvidia-macos-driver.git "refs/tags/$FORK_PLUGIN" translator plugin
fetch "$W/hub" $G/thanhnndev/ga403wm-hackintosh.git HEAD scripts
fetch "$W/gpu-src/drm-kmod" $G/freebsd/drm-kmod.git c16de0f9fa84f70b9551f69fde837a7f3a73c0e9
fetch "$W/gpu-src/fbsd" $G/freebsd/freebsd-src.git 9d82546ac2def568ff2f55c63cd77c8d8ff959e2 \
  sys/compat/linuxkpi sys/contrib/ck sys/contrib/dev/acpica/include
fetch "$W/ogkm610" $G/NVIDIA/open-gpu-kernel-modules.git refs/tags/610.57.04 \
  src/common src/nvidia/inc src/nvidia/arch src/nvidia/interface src/nvidia/generated src/nvidia/kernel/inc \
  src/nvidia/src/libraries src/nvidia/src/mm/uvm/interface src/nvidia-modeset kernel-open/common/inc
fetch "$W/radv/mesa" https://gitlab.freedesktop.org/mesa/mesa.git bffd91947efc1932da99aca69fc540d6d4201b0c
fetch "$W/radv/drm" https://gitlab.freedesktop.org/mesa/drm.git b97cbde15c5c3abfe44d78e8f57139e50f612fec
fetch "$W/glslang" $G/KhronosGroup/glslang.git "refs/tags/$VK"
fetch "$W/Vulkan-Headers" $G/KhronosGroup/Vulkan-Headers.git "refs/tags/$VK"
fetch "$W/Vulkan-Loader" $G/KhronosGroup/Vulkan-Loader.git "refs/tags/$VK"

# ---- NMXGPU（xkpi）。上流の all.sh が前提にしているのに作らないもの（obj フォルダ、amd.flags、fbroot）をここで用意する
log NMXGPU
S=$W/gpu-src; mkdir -p "$S/kpi"
ln -sfn "$W/fork/gpu-port/xkpi" "$S/xkpi"; ln -sfn ../drm-kmod "$S/kpi/drm-kmod"; ln -sfn ../fbsd "$S/kpi/freebsd-src"
X=$S/xkpi; mkdir -p "$X"/{obj,lkobj,srcobj,xnuobj,lklogs,logs,xnulogs,fbroot}
ln -sfn "$S/fbsd/sys/compat" "$X/fbroot/compat"; ln -sfn "$S/fbsd/sys/contrib" "$X/fbroot/contrib"
python3 "$X/gen_flags.py" "$S/kpi/drm-kmod" "$X/amd.flags" >/dev/null
git -C "$S/drm-kmod" checkout -q -- .          # all.sh が毎回パッチを当て直す
git -C "$W/fork" checkout -q -- gpu-port/xkpi/xnu/nmx_fb.cpp gpu-port/xkpi/override/src/nmx_fb_bridge.c gpu-port/xkpi/bsdcompat/include \
  && git -C "$W/fork" apply "$HERE/nmx-display.patch"   # 輝度の保存と復元（NVRAM）、HiDPI の拡大縮小モード
( cd "$X" && export GPU_SRC=$S AMD_ONLY=1 && ./all.sh 30 | tail -2 && ./rt.sh | tail -1 && ./kext/build.sh "$W/out-gpu" )
[ ! -e "$X/.nmx-runtime-build-incomplete" ] && [ ! -e "$X/.nmx-driver-build-incomplete" ] || die "NMXGPU のビルドが途中で失敗"

# ---- NMXAccel（NM_TAHOE=1 が macOS 26 用）
log NMXAccel
( cd "$W/fork-accel" && OGKM=$W/ogkm610 NM_TAHOE=1 bash build/nmxaccel_build.sh kexts/NVRM "$W/out-accel" )
# NMXAGDC: NMXAMDFB 用の AGDC サービス（無いと IOPresentment が画面情報を取れず、パネルにフレームが届かない）
( cd "$W/fork-accel" && bash build/nmxagdc_build.sh kexts/NMXAGDC "$W/out-agdc" ) || die "NMXAGDC のビルド失敗"

# ---- libdrm（NullMoth の macOS パッチ）、glslang、RADV
log libdrm / glslang / RADV
R=$W/radv
# 目印: libdrm-nmx-minor.patch（NMXGPU の clone ノードの minor を下位 8 bit に絞る。無いと Vulkan が GPU 0 個）
if [ ! -f "$R/drm-inst/.nmx-minor" ]; then
  git -C "$R/drm" checkout -- . && rm -rf "$R/drm/build"
  git -C "$R/drm" apply "$W/fork/gpu-port/patches/libdrm-macos.patch"
  git -C "$R/drm" apply "$HERE/libdrm-nmx-minor.patch"
  meson setup "$R/drm/build" "$R/drm" --prefix="$R/drm-inst" --buildtype=release -Damdgpu=enabled -Dtests=false \
    -Dradeon=disabled -Dnouveau=disabled -Dintel=disabled -Dvmwgfx=disabled -Dman-pages=disabled -Dvalgrind=disabled \
    -Dcairo-tests=disabled >/dev/null
  ninja -C "$R/drm/build" install >/dev/null
  touch "$R/drm-inst/.nmx-minor"
fi
if [ ! -x "$R/glslang-inst/bin/glslangValidator" ]; then
  cmake -S "$W/glslang" -B "$W/glslang-build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$R/glslang-inst" \
    -DENABLE_OPT=OFF -DGLSLANG_TESTS=OFF -DBUILD_SHARED_LIBS=OFF >/dev/null
  ninja -C "$W/glslang-build" install >/dev/null
fi
M=$R/mesa
if [ -z "$(git -C "$M" status --porcelain)" ]; then
  git -C "$M" apply "$W/fork/gpu-port/patches/mesa-macos.patch"
  git -C "$M" apply "$W/hub/scripts/radv/radv-nvmtl-surface-list.patch"
  git -C "$M" apply "$W/hub/scripts/radv/radv-disk-cache-euid.patch"
  git -C "$M" apply "$HERE/radv-nmxmap.patch"
fi
R=$R bash "$W/hub/scripts/radv/build-radv.sh" "$M/build-codecs" | tail -1
nm -u "$M/build-codecs/libvulkan_radeon.dylib" | grep _drmNmxMmap >/dev/null || die "RADV に drmNmxMmap が入っていない"

# ---- 翻訳器（Rust）と Metal プラグイン、Vulkan ローダ
log 翻訳器 / NVMTLDriver / Vulkan ローダ
cargo build -q --release --manifest-path "$W/fork-plugin/translator/wrapper/Cargo.toml" --target-dir "$W/fork-plugin/translator/target"
mkdir -p "$W/out-plugin"
git -C "$W/fork-plugin" checkout -- plugin && git -C "$W/fork-plugin" apply "$HERE/plugin-seed.patch"   # 共有の索引キャッシュ（seed）を読む
( cd "$W/fork-plugin/plugin" && xcrun clang -arch x86_64 -bundle -fobjc-arc -O1 -DNVMTL_RELEASE=1 -Wno-protocol \
    -Wno-incomplete-implementation \
    -I"$W/Vulkan-Headers/include" -o "$W/out-plugin/NVMTLDriver" NVMTLDevice.m \
    -framework Foundation -framework Metal -framework IOSurface -framework MetalFX -framework IOKit \
    -framework CoreFoundation 2>"$W/out-plugin/err.txt" ) || { grep -A2 ': error:' "$W/out-plugin/err.txt" | head; die "プラグインのビルド失敗"; }
if [ ! -f "$W/vkloader-build/loader/libvulkan.1.dylib" ]; then
  cmake -S "$W/Vulkan-Headers" -B "$W/vkh-build" -G Ninja -DCMAKE_INSTALL_PREFIX="$W/vkh-inst" >/dev/null
  cmake --install "$W/vkh-build" >/dev/null
  cmake -S "$W/Vulkan-Loader" -B "$W/vkloader-build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=x86_64 \
    -DCMAKE_PREFIX_PATH="$W/vkh-inst" -DUPDATE_DEPS=OFF -DBUILD_TESTS=OFF >/dev/null
  ninja -C "$W/vkloader-build" >/dev/null
fi

# ---- ファームウェア（linux-firmware 20260916。Strix Point = GC 11.5.0 / PSP 14.0.0 / SDMA 6.1.0 / DCN 3.5 / VCN 4.0.5 / VPE 6.1.0）
log ファームウェア
FW=$W/fw/amdgpu; mkdir -p "$FW"
for f in gc_11_5_0_imu gc_11_5_0_me gc_11_5_0_mec gc_11_5_0_mes1 gc_11_5_0_mes_2 gc_11_5_0_pfp gc_11_5_0_rlc \
         psp_14_0_0_toc psp_14_0_0_ta sdma_6_1_0 dcn_3_5_dmcub vcn_4_0_5 vpe_6_1_0; do
  [ -s "$FW/$f.bin" ] || curl -sSfL -o "$FW/$f.bin" "https://gitlab.com/kernel-firmware/linux-firmware/-/raw/20260916/amdgpu/$f.bin"
done

# ---- まとめる: インストール先の名前（/Library/GPUBundles/nvmtl/…）にして、rpath を消し、ad hoc 署名
log "out/ にまとめる"
rm -rf "$OUT"; mkdir -p "$OUT/kexts" "$OUT/firmware" "$OUT/GPUBundles/nvmtl" "$OUT/GPUBundles/NVMTLDriver.bundle/Contents/MacOS"
cp -R "$W/out-gpu/NMXGPU.kext" "$W/out-accel/NMXAccel.kext" "$W/out-agdc/NMXAGDC.kext" "$OUT/kexts/"
cp -R "$FW" "$OUT/firmware/"
N=/Library/GPUBundles/nvmtl; U=$OUT/GPUBundles/nvmtl
cp "$M/build-codecs/libvulkan_radeon.dylib" "$U/"
cp "$R/drm-inst/lib/libdrm.2.dylib" "$R/drm-inst/lib/libdrm_amdgpu.1.dylib" "$U/"
cp "$W/fork-plugin/translator/target/release/libnvmtl_translate.dylib" "$U/"
cp -L "$W/vkloader-build/loader/libvulkan.1.dylib" "$U/libvulkan.dylib"
cat > "$U/radeon_icd.json" <<EOF
{ "file_format_version": "1.0.1", "ICD": { "library_path": "$N/libvulkan_radeon.dylib", "api_version": "1.4.335" } }
EOF
for d in "$U"/*.dylib; do
  install_name_tool -id "$N/$(basename "$d")" "$d" 2>/dev/null
  for l in $(otool -L "$d" | tail -n +2 | awk '{print $1}' | grep -E "^($R|@rpath)/.*libdrm"); do
    install_name_tool -change "$l" "$N/$(basename "$l")" "$d" 2>/dev/null; done
  for r in $(otool -l "$d" | awk '/LC_RPATH/{getline; getline; print $2}'); do install_name_tool -delete_rpath "$r" "$d"; done
  strip -S "$d" 2>/dev/null || true
  codesign -f -s - "$d" 2>/dev/null
done
bad=$(for d in "$U"/*.dylib; do otool -L "$d" | tail -n +2 | awk '{print $1}' | grep -vE "^(/usr/lib/|/System/|$N/)" || true; done)
[ -z "$bad" ] || die "システム外を参照しているライブラリがあります: $bad"
P=$OUT/GPUBundles/NVMTLDriver.bundle/Contents
cp "$W/out-plugin/NVMTLDriver" "$P/MacOS/"
# air-runtime: プラグインが Apple のシェーダー（AIR ビットコード）を読むための LLVM 21.1.8（Apache-2.0）と zstd。
# 無いと macOS 自身の metallib（CoreDisplay, QuartzCore）を変換できず、WindowServer が Metal の準備で abort する。
# 上流は NullMoth の配布物から入れている。ここではリポジトリにある Shrewdzl の配布物（SHA256 確認済み）から取り出す
TGZ="$REPO/post-install/gpu/pkg/strix-point-radeon-macos-v1.0-preview.tar.gz"
( cd "$(dirname "$TGZ")" && shasum -a 256 -c "$(basename "$TGZ").sha256" >/dev/null ) || die "$TGZ の SHA256 が合いません"
AR=$(mktemp -d); tar xzf "$TGZ" -C "$AR" --strip-components 1 PhxGPU/NVMTLDriver.bundle/Contents/MacOS/air-runtime \
  PhxGPU/NVMTLDriver.bundle/Contents/Resources/air-runtime 2>/dev/null ||
  tar xzf "$TGZ" -C "$AR" --strip-components 1 '*/PhxGPU/NVMTLDriver.bundle/Contents/*/air-runtime'
mkdir -p "$P/Resources"
cp -R "$AR/PhxGPU/NVMTLDriver.bundle/Contents/MacOS/air-runtime" "$P/MacOS/"
cp -R "$AR/PhxGPU/NVMTLDriver.bundle/Contents/Resources/air-runtime" "$P/Resources/"
rm -rf "$AR"
( cd "$P/MacOS/air-runtime" && shasum -a 256 -c >/dev/null <<SUMS ) || die "air-runtime の中身が想定と違います"
c8f4db33ebf63a2e691690435b4a8bf470c0f307b10a09a0c8c58930f0dc499d  libLLVM.dylib
261ca1b875b5f4bbc6b01d405cabc61d9ad9988f0aaab59e420f5b14ec94a0e3  libzstd.1.dylib
SUMS
for d in "$P/MacOS/air-runtime"/*.dylib; do codesign -f -s - "$d" 2>/dev/null; done
/usr/bin/python3 -I -c "import plistlib,sys; plistlib.dump({'CFBundleExecutable':'NVMTLDriver','CFBundleIdentifier':'com.nullmoth.NVMTLDriver',
 'CFBundleInfoDictionaryVersion':'6.0','CFBundleName':'NVMTLDriver','CFBundlePackageType':'BNDL',
 'CFBundleShortVersionString':'0.1','CFBundleVersion':'0.1'}, open(sys.argv[1],'wb'))" "$P/Info.plist"
codesign -f -s - "$OUT/GPUBundles/NVMTLDriver.bundle" 2>/dev/null
cat "$HERE/nvmtl-deny.txt" "$W/hub/scripts/nvmtl-allow.txt" > "$OUT/GPUBundles/nvmtl-allow.txt"   # 拒否が先（"*" より上）
mkdir -p "$OUT/tools"
xcrun clang -arch x86_64 -fobjc-arc -O1 -framework Foundation -o "$OUT/tools/nmx-seed" "$HERE/nmx-seed.m"
codesign -f -s - "$OUT/tools/nmx-seed" 2>/dev/null
for k in NMXGPU NMXAccel NMXAGDC; do codesign -f -s - "$OUT/kexts/$k.kext" 2>/dev/null; done
( cd "$OUT" && find . -type f ! -name SHA256SUMS -exec shasum -a 256 {} + | sort -k2 > SHA256SUMS )
echo "完了: $OUT"
ls -la "$OUT/kexts" "$OUT/GPUBundles/nvmtl"
