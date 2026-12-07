# 進捗メモ（2026-12-07 時点）

PCを初期化する前の引き継ぎ用。手順や設定の説明は [README.md](README.md)、ここは「どこまで進んだか」と「初期化後にどう再開するか」。

対象: ASUS Zenbook S 16 UM5606WA / BIOS 321 / Ryzen AI 9 HX 370 / macOS 26 Tahoe / OpenCore 1.0.8（自前ビルド）

## 現在地

- **実機で復旧環境（BaseSystem、Darwin 25.6.0）が起動する。** シャットダウンも正常。
- USBメモリ（TransMemory 116GB）をフルインストーラ `Install macOS Tahoe` に作り直し、EFIパーティションに最新のEFIを書き込み済み。
- **フルインストーラ（`Install macOS Tahoe`）も実機で起動する。** 最初は `EXITBS:START` で止まったが、`slide=167` の固定で起動した。
- USBが2秒おきにしか反応しない問題は `ItlXhciKick.kext` で解消し、インストーラの画面まで進んだ。
- **macOS 15 Sequoia のインストールは問題なく完了した（同じEFI、S3無効化後）。**
- Tahoe（26.x）のインストールは途中で頻繁にフリーズ（触っていないと固まる）。`_S3→XS3` でも直らず、原因は未特定。

## できたこと

| 項目 | 内容 | 実機確認 |
|---|---|---|
| BIOS解析 | BIOSイメージからACPIテーブル52個を抽出・逆アセンブル（`tools/fwacpi.py` → `bios/acpi`, `bios/dsl`） | — |
| Zen 5のFSB誤算 | OpenCore 1.0.8 が周波数IDを8bitに切り詰めFSBを約9.6MHzと誤算。`tools/opencore-zen5-fsb.diff` で修正してビルド | 済（FSB 99.8MHz、12C/24T） |
| CPU定義 | ファームウェアは `ACPI0007` デバイスでCPUを定義。`SSDT-PLUG-ALT` でProcessorオブジェクト24個を追加 | 済 |
| EC / USB電源 | `SSDT-EC-USBX`（偽EC + USBX） | 済（読み込み） |
| `_OSI` | `SSDT-XOSI` + `_OSI→XOSI` リネーム | 済（読み込み） |
| AMDカーネルパッチ | AMD_Vanilla（コア数12）+ macOS 26.x用のIOPCIFamily追加パッチ、計26個 | 済 |
| カーネル引き渡しで停止 | `EXITBS:START` で止まった。4GB超の実行時MMIO領域が原因。`DevirtualiseMmio` + `MmioWhitelist`（4GB未満の4領域） | 済（起動した） |
| 配置位置による停止 | slideが乱数で上端寄り（126、242）になると `EXITBS:START` で止まる。起動引数で `slide=167` に固定 | 済（インストーラが起動した） |
| USBが動かない | Strix のxHCIは1番目の割り込み口しか割り込みを上げない。`ItlXhciKick.kext` を追加 | 済（インストーラが起動した） |
| ALIBのACPIエラー連発 | `AC0._PSR` を `SSDT-ACPSR` で置き換え（ALIB自体へのパッチは実機のテーブルに一致しなかった） | 済（連発が止まった） |
| シャットダウン時のパニック | VoodooI2CHIDのセンサーハブ機能が原因。Info.plistから該当personalityを削除 | 済（解消） |
| SMBIOS | MacBookPro16,2。シリアル等は `tools/smbios.plist` に固定 | — |
| USB作成 | EFIの書き込みと検証 | 済 |

## 未解決・未確認

- `EC0._INI` から起動時に1回だけALIBのACPIエラーが出る。繰り返さないので放置。
- **タッチパッド**: VoodooI2C（ポーリングモード）を入れたが、動作は未確認。
- **スリープ**: 放置するとフリーズしていたのは、ファームウェアの `_S3` でmacOSがS3に入るためと判断。`_S3→XS3` で無効化（未検証）。
  S0スリープ（GA403WMの `SSDT-S0IDLE` + `StrixS0ix` + `AmdCppc`）は `config-s0ix.plist` に用意（未検証）。
- **シャットダウン後の自動起動対策**: GA403WMの `SSDT-PTS5` を流用して基本設定に入れた（症状自体は未確認）。
- **インストール後の動作全般**: 未検証。

## 動かないもの（このEFIでは対応していない）

- GPU（Radeon 890M）: ドライバなし。画面は出るがアクセラレーションなしで非常に遅い。
- Wi-Fi（MT7925）/ Bluetooth
- 音声（ALC294 + CS35L56アンプ）

GPUとWi-Fiには第三者の実験的ドライバがある（READMEの末尾）。未導入。
Wi-Fiドライバ（itlmt7925 0.1.0）はWPA2-PSK/オープンのみで、WPA3・802.1X・6GHz非対応。Wi-Fi 7は実質使えない見込み。

## 初期化で消えるもの

macOSの復旧イメージ以外は、すべてGitHubに入っている。

| 場所 | 中身 |
|---|---|
| `EFI/` | 完成品（修正版OpenCore込み）。**USBにコピーするだけで起動できる** |
| `prebuilt/` | 修正版OpenCoreのビルド成果物（DEBUG / RELEASE の `.efi`）、`Sample.plist`、修正済み `OcCpuLib.c`、`ocvalidate`、`macserial` |
| `dl/` | kextのzipと展開物、`HfsPlus.efi`、AMDパッチ |
| `bios/raw/` | BIOSイメージ（`UM5606WAAS.321`） |
| `tools/`, `acpi-src/`, `bios/acpi`, `bios/dsl`, `logs/` | スクリプト、SSDT、抽出したACPI、実機ログ |

Gitに入れていないもの:

| 場所 | 理由 | 戻し方 |
|---|---|---|
| `src/` (2.2GB) | 上流のソースとビルド中間物。成果物は `prebuilt/` にある | `tools/build-opencore.sh`（audk `dfd5516`、OpenCorePkg 1.0.8 を取得してパッチを当てる） |
| `recovery/` (917MB) | macOSの復旧イメージ | macrecoveryで再取得。フルインストーラがあるので不要 |

`tools/make-efi.py` は `src/` が無ければ `prebuilt/` を使うので、クローン直後でもEFIを作り直せる（`src/` なしで再生成し、コミット済みのEFIと一致することを確認済み）。
スクリプト内のパスはリポジトリの場所に依存しない。

使っているkextのバージョン: Lilu 1.7.2 / VirtualSMC 1.3.8（+SMCBatteryManager）/ ECEnabler 1.0.6 / ForgedInvariant 1.5.0 /
RestrictEvents 1.1.6 / NVMeFix 1.1.3 / AppleMCEReporterDisabler / BrightnessKeys 1.0.3 / VoodooPS2Controller 2.3.7 / VoodooI2C 2.9.1（+VoodooI2CHID）

## 初期化後の再開手順

1. リポジトリを取得する。
   ```bash
   git clone https://github.com/NarYuki/zenbook-s16-um5606wa-hackintosh.git
   ```
2. USBは作成済みなのでそのまま使える。EFIを入れ直す場合はUSBを挿して次を実行する（`sda1` はUSBのEFIパーティション。`lsblk` で確認すること）。
   ```bash
   udisksctl mount -b /dev/sda1 && cp -r EFI /run/media/$USER/EFI/ && sync && udisksctl unmount -b /dev/sda1
   ```
3. BIOSで Secure Boot と Fast Boot を無効にする（初期化では変わらないはず）。
4. 起動時に Esc → USB → OpenCoreピッカーで `Install macOS Tahoe` を選ぶ。
5. インストール先は外付けSSDを推奨。内蔵に入れる場合は、初期化のときに空き領域を確保しておく。
6. 止まったら、画面の写真とUSB直下の `opencore-*.txt` を残す。

## 注意

- macOSのディスクユーティリティで内蔵NVMe（Micron 2500）を消去すると、WindowsもLinuxも消える。
- OpenCoreはファームウェアのブート順を書き換えない設定（`LauncherOption=Disabled`）。USBを抜けば元の起動に戻る。
