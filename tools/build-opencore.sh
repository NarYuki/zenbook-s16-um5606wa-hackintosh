#!/bin/bash
# Build patched OpenCore with the plain EDK2 flow (no remote scripts).
set -e
ROOT=/home/natsu/dev/Hackintosh/src
cd "$ROOT"
[ -d audk ] || git clone -q --depth 1 https://github.com/acidanthera/audk.git
cd audk
git submodule update --init --depth 1 -q
# audk bundles an old OpenCorePkg submodule: replace it with the patched tree
[ -L OpenCorePkg ] || { mv OpenCorePkg OpenCorePkg.bundled-old; ln -s ../OpenCorePkg OpenCorePkg; }
sed -i "s/^\\(DEFINE GCC_ALL_CC_FLAGS *= \\)-g/\\1-std=gnu17 -Wno-error -g/" Conf/tools_def.txt 2>/dev/null || true
export WORKSPACE="$PWD" PACKAGES_PATH="$PWD" PYTHON_COMMAND=python3
set +e; . ./edksetup.sh >/dev/null; set -e
make -C BaseTools -j"$(nproc)" >/dev/null
for T in RELEASE DEBUG; do
  build -a X64 -b $T -t GCC -p OpenCorePkg/OpenCorePkg.dsc -n "$(nproc)" | tail -4
done
ls -la Build/OpenCorePkg/*/X64/OpenCore.efi
