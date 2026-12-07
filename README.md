# Zenbook S 16 UM5606WA (Ryzen AI 9 HX 370 / Radeon 890M) Hackintosh

対象: macOS 26 Tahoe / OpenCore 1.0.8（Zen 5 FSB修正入りの自前ビルド）/ SMBIOS MacBookPro16,2

**macOS 15 Sequoia のインストールが実機で完了（2026-12-07）。** Tahoe（26.x）はインストーラは起動するが、インストール途中で頻繁にフリーズして不安定。

実機で確認できたこと:

- Zen 5 FSB修正が有効（FSB 99.8MHz、12コア24スレッド認識）
- ACPIパッチ、AMDカーネルパッチ、kext 16本がすべて適用される
- シャットダウン時のカーネルパニックは解消（VoodooI2CHIDのセンサーハブ機能を無効化）

- フルインストーラ（USB）が起動する。USBメモリの読み込みも動作

## なぜ普通の手順で動かないか

| 問題 | 対処 |
|---|---|
| 4GB超（`0x880000000`、514MB）の実行時MMIO領域があり、カーネルへの引き渡し（`EXITBS:START`）で止まる | `DevirtualiseMmio` + `MmioWhitelist`（4GB未満の4領域は残す） |
| カーネルの配置位置（slide）が乱数で有効範囲の上端寄りになると、同じ `EXITBS:START` で止まる（126、242で停止、167で起動） | 起動引数で `slide=167` に固定 |
| USBコントローラ（`1022:151x`）が1番目の割り込み口でしか割り込みを上げず、macOSは転送完了を2番目に振り分けるため、USBが2秒おきにしか反応しない（マウス不動、USBメモリが時間切れで `Still waiting for root device`） | `ItlXhciKick.kext`（[thanhnndev/ga403wm-hackintosh](https://github.com/thanhnndev/ga403wm-hackintosh) v2.1、Clear BSD） |
| `AC0._PSR` が毎回AMD ALIBで失敗し、ACPIエラーが止まらない | DSDTの `_PSR` を改名し `SSDT-ACPSR` で置き換え |
| ファームウェアに `_S3` が残っているがStrixはS3から復帰できない。放置するとmacOSがS3に入り固まる（インストーラ中もトラックパッドを触り続けないとフリーズ） | `_S3→XS3` リネームでS3を無効化（GA403WMはファームウェア側が最初から `XS3`） |
| シャットダウン後に勝手に電源が入る（GA403WMで判明。PCI構成が同じなので予防） | `SSDT-PTS5` + `_PTS→ZPTS`（GA403WMから流用） |
| OpenCore 1.0.8 が Zen 5 (family 1Ah) の周波数IDを8bitに切り詰め、FSBを約9.6MHzと誤算する（正しくは100MHz）。カーネルのタイマーが約10倍ずれる | `tools/opencore-zen5-fsb.diff` を当ててソースからビルド |
| ファームウェアがCPUを `ACPI0007` デバイス (`\_SB.PLTF.C000`〜`C017`) で定義しており、macOSが認識しない | `SSDT-PLUG-ALT`（Processorオブジェクト24個） |
| AMD_Vanilla は 1Ah を公式サポート外 | パッチ自体はそのまま使用（同じHX 370機での動作報告あり）。コア数は12 (`0x0C`) |
| macOS 26.x で IOPCIFamily の10bitタグ無効化パッチが一致しない | 26.x用の追加パッチ（`bt ebx,0x11; jae→jmp`） |
| `_OSI` が Windows 前提（`OSTB/TPOS/TSOS`） | `SSDT-XOSI` + `_OSI→XOSI` リネーム |

BIOSイメージ (`bios/raw/UM5606WAAS.321`) からACPIテーブルを抽出したものが `bios/acpi`、逆アセンブルが `bios/dsl`。

## 動くはず / 動かない

| | 状態 |
|---|---|
| CPU (12C/24T) | 上記パッチで起動する見込み |
| 内蔵キーボード (PS/2 `ATK3001`) | VoodooPS2 |
| タッチパッド (`ASUP1207`, I2CC, GPIO pin 8) | VoodooI2C + VoodooI2CHID、ポーリングモード |
| NVMe / USB / バッテリー | 標準ドライバ + NVMeFix / SMCBatteryManager + ECEnabler |
| **GPU (Radeon 890M)** | 基本設定ではドライバなし（画面は出るがアクセラレーションなし）。Tahoeでは `config-gpu` + `post-install/gpu-install.sh` で実験的ドライバを入れられる（未検証）。外すのは `gpu-remove.sh`、画面が出ないときはピッカーの `No GPU`。thanhnndev の NMXGPU 版（`config-nmx` + `post-install/nmx-install.sh`、ソースからビルド）も用意（未検証） |
| Wi-Fi (MT7925) / Bluetooth | 実験的ドライバ。`config-wifi` / `config-bt`（Tahoe）、`config-wifi15`（Sequoia）。WPA2のみ |
| **音声 (ALC294 + CS35L56アンプ)** | **非対応**（Tahoe は AppleHDA 自体が無い） |
| スリープ | 基本設定ではS3を無効化しているのでスリープしない。S0スリープは `config-s0ix.plist`（未検証） |

GPU・Wi-Fi・Bluetoothは第三者の実験的ドライバを追加の設定として入れてある（基本の `config.plist` には入っていない）。手順は [post-install/README.md](post-install/README.md)。

## BIOS設定

F2 → F7 (Advanced Mode)

- Secure Boot Control: Disabled（現状すでに無効）
- Fast Boot: Disabled

## インストール手順

1. FAT32のUSBメモリをマウントして書き込む（フォーマットはしない）
   ```bash
   tools/write-usb.sh /run/media/$USER/<ラベル>
   ```
2. 有線LANを用意する。復旧環境はネットからmacOS本体を落とすので必須。
   USB-LANアダプタ（RTL8153 / AX88179 系）が無難。
3. インストール先は**外付けSSDを推奨**。内蔵NVMeにはWindowsとLUKSのArchがあり空き領域が無い。
   ディスクユーティリティで内蔵 `Micron 2500` を絶対に消去しないこと。
4. 起動時に Esc → USBを選択 → OpenCoreピッカーで `macOS Base System` を選ぶ。
5. 止まったら、画面の写真とUSB直下の `opencore-*.txt` を見せてください。

OpenCoreはファームウェアのブート順を書き換えない設定（`LauncherOption=Disabled`）。

## 起動しない場合の切り分け順

- `EXITBS:START` で停止（1回目の実機起動で発生）: 4GB超の実行時MMIO領域が原因とみて `DevirtualiseMmio=true` + `MmioWhitelist` に変更済み。まだ止まるなら `SetupVirtualMap` を反転
- カーネルパニック (`cpuid`/`tsc`/`lapic`): `opencore-*.txt` の `OCCPU: ... FSB` 行を確認（100MHz前後が正）
- `[PCI configuration begin]` で停止: boot-args に `npci=0x3000`
- タッチパッド無反応: USBマウスで続行し、後で対処

## 再生成

```bash
tools/build-opencore.sh        # OpenCore をビルド（省略可。無ければ prebuilt/ を使う）
python3 tools/make-efi.py DEBUG   # EFI/ を生成（RELEASE も可）
prebuilt/ocvalidate EFI/OC/config.plist
```

シリアル等は `tools/smbios.plist` に保存され、再生成しても変わらない。

## インストール後の実験的ドライバ

どれも個人開発・1機種のみで検証・SIP無効が必要・カーネルパニックの可能性あり。
一部は PolyForm Noncommercial ライセンス。

- GPU (890M, Metal): <https://github.com/thanhnndev/strix-890m-macos>（同じHX 370 + 2880x1800 OLED、ただしdGPU搭載機）、
  <https://github.com/Shrewdzl/strix-point-radeon-macos>
- Wi-Fi (MT7925) / Bluetooth / CS35L56: <https://github.com/thanhnndev/ga403wm-hackintosh>
