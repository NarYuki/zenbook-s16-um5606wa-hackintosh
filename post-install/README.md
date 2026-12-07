# インストール後に入れるもの

macOSのインストールが終わり、素の設定（`config.plist`）で起動が安定してから進める。
**ここから先は実機で一度も試していない。** 1段ずつ有効にして、動かなければ戻す。

EFIには設定が9つ入っている。起動に使われるのは常に `config.plist` で、他はその候補。

| ファイル | 内容 |
|---|---|
| `config-base.plist` | 基本（実機で起動確認済み） |
| `config-wifi.plist` | 基本 + Wi-Fi |
| `config-bt.plist` | 基本 + Wi-Fi + Bluetooth |
| `config-gpu.plist` | 基本 + Wi-Fi + Bluetooth + GPUの起動側の準備（SIPを大きく緩める） |
| `config-nogpu.plist` | `config-gpu` からGPUドライバだけ抜いたもの（`PhxBringup` 無効・無効化スイッチ全部・SIPは `0x87F` のまま）。GPUで画面が出ないときの逃げ道 |
| `config-nmx.plist` | 基本 + Wi-Fi + Bluetooth + GPU（NMXGPU 版、`nmxamd=1`、SIP `0x87F`、AMFI 緩和）。下の「GPU（NMXGPU 版）」 |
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
sudo bash post-install/switch-config.sh bt       # config-bt.plist を有効に（wifi / bt / gpu / nogpu / nmx / s0ix / wifi15 / base）
sudo bash post-install/switch-config.sh base     # 基本に戻す
sudo bash post-install/switch-config.sh --all bt # USBのEFIも含めて切り替える
```

書き換えるのは**今起動に使ったEFIだけ**（OpenCoreがNVRAMに残す `boot-path` で判断。古いEFIで分からないときは内蔵ディスクのEFI）。
USBのEFIは `--all` を付けたときだけ変わる。

起動しなくなったら、OpenCoreピッカーでスペースキー → `UEFI Shell` から
`cp fs0:\EFI\OC\config-base.plist fs0:\EFI\OC\config.plist`（`fs0:` はEFIパーティション。`map` で確認）。
GPUで画面が出ない場合は、ピッカーの `No GPU` 項目で `config-nogpu` に切り替えられる（下の「GPU」参照）。

## 1. Wi-Fi / Bluetooth（MT7925）

[thanhnndev/mt7925-macos](https://github.com/thanhnndev/mt7925-macos) v2.0-beta.1 / bt-v1.2。作者の検証はGA403WMのみ。

1. `sudo bash post-install/switch-config.sh wifi` → 再起動。メニューバーのWi-Fiから接続する
2. Bluetoothも使うなら `sudo bash post-install/switch-config.sh bt` → 再起動

知っておくこと:

- 起動引数 `itlmt_m1=0` は必須（全Wi-Fi設定に入れてある）。これが無いとコアkextがファームウェアを読み込まず、
  Wi-Fiポートは出るが `ioreg -rc itlmt7925 -d1 | grep wifi-state` が `"off"` のままでスキャンしても何も出ない
  （v1.1 / v2.0-beta.1 とも `itlmt7925.cpp` の `runM1` 判定。上流のGUIDE.mdの起動引数には書かれていない）
- Tahoe用（`config-wifi` / `bt` / `gpu` / `nogpu`）は v2.0-beta.1、Sequoia用（`config-wifi15`）は v1.1。
  Tahoeで `config-wifi15` を使うとkextが読み込まれない（MaxKernel 24.99.99）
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

手順（macOS 26 Tahoe）:

1. `sudo bash post-install/switch-config.sh gpu` → 再起動（`PhxBringup.kext`、`AMFIPass.kext`、`phxdebug=1`、SIP `0x87F`）。
   この時点ではまだ起動側の準備だけで、表示は今まで通り
2. 何をするか確認（何も変えない）
   ```bash
   sudo bash post-install/gpu-install.sh --dry-run
   ```
3. 入れる → 再起動
   ```bash
   sudo bash post-install/gpu-install.sh
   ```
   「システム拡張機能がブロックされました」と出たら、システム設定 → プライバシーとセキュリティで許可してもう一度再起動。

`gpu-install.sh` がやること: 起動状態の確認（`PhxBringup`・`phxdebug=1`・SIP緩和）→ 配布物のSHA256確認 →
`/Users/Shared/strix-gpu-pkg` に展開 → 上流の `install.sh install --offline-fw`（同梱のファームウェアを使い、ネットから取らない）。

**システムボリュームの封印は変わらない。** `PhxGPU` を置く `/System/Library/CoreServices/CoreTypes.bundle/Contents/Library` は
Apple純正のfirmlink（`/usr/share/firmlinks`）で、実体はデータボリュームにある。書き込みに要るのはSIPの緩和（`restricted` フラグ）だけ。
そのため、GPUを入れた後でも他の設定（`base` / `wifi` / `bt`）で起動できる（GPUの部品は読み込まれないだけ）。

配布物そのままでは macOS 26.7（`25G332`）で入らないので、`gpu-install.sh` が2か所直してから実行する:

- `kmutil` のオプション名: 上流は `--aux-path` を使うが、26.7 の `kmutil` は `--auxiliary-path` しか受け付けない（`Unknown option '--aux-path'`）
- `StrixAMDFB.kext` の差し替え: 配布物のバイナリはカーネルに無い `___chkstk_darwin` を参照していて、`kmutil` が
  `Has weak references but does not test for them` で拒否する（入れても呼ばれた時点でパニック）。
  上流の同じタグのソースを `-fno-stack-check` だけ足してビルドしたもの（`gpu/fixed/StrixAMDFB.kext`）を使う。
  作り直すには `bash post-install/gpu/build-strixamdfb.sh`（ソースはSHA256固定。公開シンボル・Info.plistは配布物と同じ）

### 外す

```bash
sudo bash post-install/gpu-remove.sh --dry-run   # 何をするか表示だけ
sudo bash post-install/gpu-remove.sh             # macOS側とEFI側の両方から外す → 再起動
sudo bash post-install/gpu-remove.sh --efi-only  # EFI側だけ（macOS側に何も入れていないとき）
```

- macOS側: 上流のアンインストーラを実行（kext・デーモン・`/Users/Shared/gpu`・`PhxGPU` などはゴミ箱へ移動、`nvram phxfb-boot` 削除、AuxKC再構築）
- EFI側（今起動に使ったEFIだけ）: `config.plist` がGPU入りなら `config-bt.plist`（Wi-Fi + Bluetooth、SIP有効）に切り替え、
  `PhxBringup.kext`・`AMFIPass.kext`・`config-gpu.plist`・`config-nogpu.plist`・`Tools/NoGpu` を `EFI/OC/removed-gpu-<日時>/` へ移す（消さない）
- もう一度入れるときは `tools/make-efi.py` で作り直したEFIを入れるか、`removed-gpu-<日時>/` から元の場所へ戻す

### 画面が出なくなったとき（GPUドライバ抜きで起動）

電源長押しで切ってから、OpenCoreピッカーで **`No GPU (switch config + reboot)`** を選ぶ（スペースキー不要で並んでいる）。
起動したEFIの `config.plist` が `config-nogpu.plist` に置き換わり（前の設定は `config-prev.plist`）、5秒後に再起動する。
カウントダウン中に Esc を押すと何も変えずに普通のシェルになる。この項目は `config-gpu` のときだけピッカーに出る。

`config-nogpu` はGPU関係を全部止める: `PhxBringup.kext` を無効にし、起動引数に
`-phxbringupoff -phxacceloff -phxfboff -strixfboff`（macOS側に入れた `PhxAccel` / `StrixAMDFB` も止める）。
SIPは `0x87F` のまま（`gpu` に戻すときにSIPの切り替えが要らない）。Wi-Fi / Bluetoothはそのまま使える。

起動したら、直して `sudo bash post-install/switch-config.sh gpu` で戻すか、`sudo bash post-install/gpu-remove.sh` で外す。

macOS上でのGPUだけの一時停止: フラグファイル `/Users/Shared/gpu/phxboot-off`（起動時のGPU立ち上げスクリプトが何もしなくなる）。

### 知っておくこと

- UMAが512MB: 対応範囲（512MB〜8GB）の下限。実機検証されているのは4GBのみ。
- HDMI: 既定で無効。DIG番号を `sudo PHX_HDMI_PORT=dig0 /Users/Shared/gpu/phxctl/phxhdmi status`（dig0〜dig3）で調べてから有効化。
  TMDSのみ（4K60 / 2K120）。USB-Cからの映像出力は非対応。
- `-phxtongfangec` は付けない（別メーカーのEC用）。`/Users/Shared/gpu/phxboot-vtotal-120` も作らない。
- `install.sh` は `/usr/bin/python3` を使う（コマンドラインツールが必要）。

このPCの実測値は [../hw/README.md](../hw/README.md)。

## 2b. GPU（NMXGPU 版: thanhnndev の 890M 移植）

上の Shrewdzl 版の代わり。Linux の amdgpu を FreeBSD の LinuxKPI 経由で macOS カーネルで動かす NMXGPU（画面・電源管理）、
NMXAccel（Metal のアクセラレータ）、Mesa RADV + NVMTLDriver（Metal → Vulkan 変換）。上流は GA403WM（同じ HX 370、dGPU 付き）で開発。
配布物は無いので全部ソースから作る（`nmx/build.sh`。上流の手順で足りないもの: `obj/`・`amd.flags`・`fbroot` の用意、
ACPICA と NVRM のヘッダ、RADV の mmap を libdrm の ioctl 版に向ける `nmx/radv-nmxmap.patch`）。

```bash
bash post-install/nmx/build.sh                                    # 15分ほど。~/strix890m に約 2 GB
sudo bash post-install/nmx-install.sh --efi ~/zenbook-private/VFCT.bin   # EFI: StrixVFCT.kext + config-nmx に切り替え
sudo bash post-install/nmx-install.sh                             # macOS: NMXGPU + ファームウェアだけ（旧スタックがあれば外す）
# 再起動 → 画面が出て ioreg -rc NMXGPU -d1 に出れば次へ
sudo bash post-install/nmx-install.sh --accel                     # NMXAccel + Metal ユーザランド → 再起動
```

- `VFCT.bin` はこの機械の VBIOS（ACPI の VFCT 表。OpenCore の SysReport で取れる）。**リポジトリに入れない**。
- 画面が出ない・固まる: 電源長押し → ピッカーの `No GPU (switch config + reboot)`。`config-nogpu` には `nmxamd=1` が無いので NMXGPU は GPU に付かない。
- 外す: `sudo bash post-install/nmx-remove.sh`（`--dry-run` あり）。
- `amfi_get_out_of_my_way=0x1 amfi=0x80` はライブラリ検証をシステム全体で止める（ad hoc 署名のプラグインを WindowServer に読ませるため）。上流と同じだがセキュリティは下がる。
- ライセンス: NMXGPU / NMXAccel / NVMTLDriver は PolyForm Noncommercial 1.0.0（非商用のみ）。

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
