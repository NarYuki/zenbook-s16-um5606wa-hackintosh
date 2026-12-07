# インストール後に入れるもの

macOSのインストールが終わり、素の設定（`config.plist`）で起動が安定してから進める。
**ここから先は実機で一度も試していない。** 1段ずつ有効にして、動かなければ戻す。

USBのEFIには設定が5つ入っている。起動に使われるのは常に `config.plist` で、他はその候補。

| ファイル | 内容 |
|---|---|
| `config-base.plist` | 基本（実機で起動確認済み） |
| `config-wifi.plist` | 基本 + Wi-Fi |
| `config-bt.plist` | 基本 + Wi-Fi + Bluetooth |
| `config-gpu.plist` | 基本 + Wi-Fi + Bluetooth + GPUの起動側の準備（SIPを大きく緩める） |
| `config-wifi15.plist` | **Sequoia用**: 基本 + Wi-Fi（mt7925-macos v1.1、ネイティブ版は `24H32` 向け） |
| `config-s0ix.plist` | 基本 + S0スリープ（`SSDT-S0IDLE`、`StrixS0ix`、`AmdCppc`）。Wi-Fi等とは独立 |
| `config.plist` | 基本と同じ（USB上も） |

Wi-Fi入りの設定でインストーラが起動しなくなった場合は、Linuxから基本に戻す（USBを挿して実行。`sdX1` は `lsblk` で確認）。

```bash
udisksctl mount -b /dev/sdX1 && cp /run/media/$USER/EFI/EFI/OC/config-base.plist /run/media/$USER/EFI/EFI/OC/config.plist && sync && udisksctl unmount -b /dev/sdX1
```

切り替えはmacOS上で行う。

```bash
sudo bash post-install/switch-config.sh          # 今の状態を表示
sudo bash post-install/switch-config.sh bt       # config-bt.plist を有効に（wifi / bt / gpu / s0ix / base）
sudo bash post-install/switch-config.sh base     # 基本に戻す
```

起動しなくなったら、OpenCoreピッカーでスペースキー → `UEFI Shell` から
`cp fs0:\EFI\OC\config-base.plist fs0:\EFI\OC\config.plist`（`fs0:` はEFIパーティション。`map` で確認）。

## 1. Wi-Fi / Bluetooth（MT7925）

[thanhnndev/mt7925-macos](https://github.com/thanhnndev/mt7925-macos) v2.0-beta.1 / bt-v1.2。作者の検証はGA403WMのみ。

1. `sudo bash post-install/switch-config.sh wifi` → 再起動。メニューバーのWi-Fiから接続する
2. Bluetoothも使うなら `sudo bash post-install/switch-config.sh bt` → 再起動

知っておくこと:

- 対応はWPA2とオープンのみ。WPA3専用、802.1X、6GHzは不可（Wi-Fi 7としては動かない）
- ネイティブ用kextはmacOSのビルドを確認し、合わなければ読み込みをやめる（パニックはしない設計）。
  実績があるのは `25G241` と `25G332` だけ。**このUSBのインストーラは `25G342`（26.7.3）で、実績のないビルド。**確認: `ioreg -l | grep itlmt-native-abi`
- 接続に失敗するAPでは起動引数 `itlmt_fast=6` を `itlmt_fast=3` に下げる
- Bluetoothはこの機種のUSB ID（`13d3:3608`）を `MtkBtFw.kext` のInfo.plistに追記してある。**このIDでの動作報告は無い。**
  確認: `ioreg -rc MtkBtFw -l | grep -E '"bt-state"|"bt-log"'`（`ready` が正常）
- 再起動後にBluetoothが固まったら、いったん電源を切って入れ直す

## 2. GPU（Radeon 890M）

[Shrewdzl/strix-point-radeon-macos](https://github.com/Shrewdzl/strix-point-radeon-macos) v1.0-preview（配布物は `gpu/pkg/`、SHA256確認済み）。
作者の検証は880M搭載の別メーカー機のみ。890MとASUS機での動作報告は無い。非商用利用のみ（PolyForm Noncommercial）。

thanhnndev版（890Mで実績あり）を選ばなかった理由: ビルド済みの配布がなく、macOS上で5つの部品をソースからビルドし、
NVIDIA前提のスクリプトを書き換える必要がある。Linuxからは準備できない。

手順:

1. `sudo bash post-install/switch-config.sh gpu` → 再起動（`PhxBringup.kext`、`AMFIPass.kext`、`phxdebug=1`、SIP `0x87F`）
2. 配布物を展開して状態を見る（何も変更しない）
   ```bash
   cd post-install/gpu/pkg && tar xzf strix-point-radeon-macos-v1.0-preview.tar.gz
   cd strix-point-radeon-macos-release-pkg
   ./install.sh status
   sudo ./install.sh install --pkg-root . --offline-fw ../amdgpu-fw-20260916 --dry-run
   ```
3. **ここで止めて、出力を確認する。** 下の「未解決」を片付けてから本番の `install` に進む。

### 未解決（macOS上でないと解決できない）

- **システムボリュームへの書き込み**: インストーラは
  `/System/Library/CoreServices/CoreTypes.bundle/Contents/Library/PhxGPU/` に直接コピーする。
  Tahoeのシステムボリュームは封印された読み取り専用スナップショットなので、そのままでは失敗する見込み。
  配布元の文書に手順は無い。システムボリュームを書き込み可能でマウントしてコピーし、新しいスナップショットを
  blessする作業が必要になる。
- `install.sh` は `/usr/bin/python3` を使う。素のmacOSではコマンドラインツールの導入が必要（ネットワーク要）。
- UMAが512MB: 対応範囲（512MB〜8GB）の下限。実機検証されているのは4GBのみ。
- HDMI: 既定で無効。DIG番号を `sudo PHX_HDMI_PORT=dig0 /Users/Shared/gpu/phxctl/phxhdmi status`（dig0〜dig3）で調べてから有効化。
  TMDSのみ（4K60 / 2K120）。USB-Cからの映像出力は非対応。
- `-phxtongfangec` は付けない（別メーカーのEC用）。`/Users/Shared/gpu/phxboot-vtotal-120` も作らない。

### 画面が出なくなったとき

OpenCoreピッカーで起動引数を足せないので、`config.plist` を基本に戻す（上のUEFI Shellの手順）。
基本の設定には `PhxBringup.kext` が入っていないので、GPUドライバは動かず元の表示に戻る。
インストール済みの部品を消すには `sudo ./install.sh uninstall --restore-archive`。

配布元が用意している段階的な無効化（起動引数）: `-strixfboff` → `-phxfboff` → `-phxbringupoff -phxfboff`。
フラグファイル: `/Users/Shared/gpu/phxboot-off`。

このPCの実測値は [../hw/README.md](../hw/README.md)。

## 3. スリープ（S0 / Modern Standby）

[thanhnndev/ga403wm-hackintosh](https://github.com/thanhnndev/ga403wm-hackintosh) v2.1 の `StrixS0ix` 0.1.3 と `AmdCppc` 0.2.1（SHA256確認済み）。
作者の検証はGA403WM（同じHX 370）、macOS `25G241` / `25G332` のみ。

基本設定は `_S3→XS3` でS3を無効にしているので、macOSはスリープを拒否する（固まらない）。
`sudo bash post-install/switch-config.sh s0ix` → 再起動で、`\_SB.LPS0` によりS0スリープが有効になる。

- `StrixS0ix` はこのカーネルに合わない場合、スリープを止める側に倒れる設計（`kPMCPUAssertion`）
- 確認: `pmset -g` の `sleep` 可否、`ioreg -l | grep -i S0ix`
- スリープから戻らなければ電源長押し → 基本設定に戻す

## Sequoia（macOS 15）でのWi-Fi

上の `config-wifi.plist` はTahoe用。Sequoiaでは `config-wifi15.plist` を使う
（[thanhnndev/mt7925-macos](https://github.com/thanhnndev/mt7925-macos) v1.1、SHA256確認済み）。

- ネイティブ版kextは **`24H32`（15.8.1）専用**。他のビルドでは一覧が化ける・カーネルパニックの可能性がある。
  先に `sw_vers -buildVersion` で確認する。インストーラUSBのBaseSystemは `24H232`（15.8.2）
- `24H232` は確認済み（2026-12-07）: インストーラのカーネルコレクションで mt7925-macos の `collect_native_wifi_abi.py` を実行し、
  `24H32` のダンプと比較。IO80211/Skywalk のvtable・メソッド一覧・主要関数の命令列がアドレス以外すべて一致。
  `check_kext_links.py` もリンク不足なし。構造体の完全一致までは証明していない
- 有効化: `sudo bash post-install/switch-config.sh wifi15` → 再起動 → メニューバーのWi-Fiから接続
- パニック・起動しない: UEFI Shellで `config-base.plist` を `config.plist` に戻す（上の手順）
- ネイティブで動かない場合はレガシーモード（Ethernetとして見え、パスワードをkextに平文で書く）。
  手順は mt7925-macos の docs/GUIDE.md §5。パスワード入りのkextはコミットしないこと
