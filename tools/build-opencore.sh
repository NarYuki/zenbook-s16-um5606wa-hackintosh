#!/bin/bash
# Build patched OpenCore with the plain EDK2 flow (no remote scripts).
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$HERE/src"
# Versions the committed binaries were built from
AUDK_REV=dfd5516702b4911f1fc1919a429d637b456df913
OC_TAG=1.0.8
mkdir -p "$ROOT"
cd "$ROOT"
[ -d OpenCorePkg ] || {
  git clone -q --depth 1 -b "$OC_TAG" https://github.com/acidanthera/OpenCorePkg.git
  git -C OpenCorePkg apply "$HERE/tools/opencore-zen5-fsb.diff"
}
[ -d audk ] || {
  git init -q audk
  git -C audk remote add origin https://github.com/acidanthera/audk.git
  git -C audk fetch -q --depth 1 origin "$AUDK_REV"
  git -C audk checkout -q FETCH_HEAD
}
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
