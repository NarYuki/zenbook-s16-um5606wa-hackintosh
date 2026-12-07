# 音声（内蔵スピーカー・マイク・ヘッドホン）: 調査結果と計画

状態 2026-12-07: **手順 1・2 は実装済み、実機では未確認**（`post-install/audio-install.sh`、`post-install/audio/build.sh` +
`post-install/audio-amp-install.sh`）。手順 3 は未着手。入れる前の macOS Tahoe 26.7.2 では音声デバイスが 1 つも無い
（`system_profiler SPAudioDataType` が空）。

## 1. ハードウェア（この機種で確認したもの）

| 部品 | 値 | 出どころ |
|---|---|---|
| HD Audio コントローラ | `1022:15e3`（ACPI `GPPA.AZAL@0,6`） | ioreg |
| コーデック | Realtek **ALC294** | README（Linux で確認済みの記録）。macOS では未確認 |
| スピーカーアンプ | Cirrus Logic **CS35L56 ×4**、`\_SB.I2CB.SPKR`、`_HID CSC3556`、`_SUB 10431DF3` | DSDT |
| アンプの I2C | `I2CB`（AMDI0010）、アドレス **0x30 0x31 0x32 0x33**（`cirrus,dev-index`）、0x3A も宣言（役割不明）、400 kHz | DSDT `_CRS` / `_DSD` |
| アンプの GPIO | リセット **GPIO 9**（出力、4 個共通）、割り込み **GPIO 11**（両エッジ、共有） | DSDT `_CRS`（speaker-ID の GPIO は無い） |
| `cirrus,boost-type` | 0, 0, 0, 0 | DSDT `_DSD` |
| ACP（AMD Audio Coprocessor） | `1022:15e2` | ioreg。macOS のドライバ無し。DMIC がこちら経由かは未確認 |
| HDMI/DP 音声 | `1002:1640`（HDAU） | ioreg |

I2CB は VoodooI2C（EFI に入っている）が持つので、I2C の通り道は既にある。

## 2. アンプのファームウェア（linux-firmware にこの機種専用がある）

- `cirrus/cs35l56-b0-dsp1-misc-10431df3.wmfw` → `cs35l56/CS35L56_Rev3.11.16.wmfw`
- `cirrus/cs35l56-b0-dsp1-misc-10431df3-amp{1,2,3,4}.bin`（チューニング。ASUS UM5606 用、2024-08-21、
  プロジェクト名 `UM5606_Jamerson_tuning_onsystemV10_0821_31116_PICL_enable`）
- Cirrus のライセンスで再配布可だが、リポジトリには入れずビルド時に取ってくる（GA403 側の方針に合わせる）

各アンプの役割とチューニングで有効なブロック（.bin 内の JSON から）:

| amp | チャンネル | 有効なブロック |
|---|---|---|
| 1 | Right_Tweeter | Input Conditioner, Crossover=Tweeter, PEQ=Tweeter_EQ_4, Rattle Limiter ×2, Protect Lite, PICL |
| 2 | Right_Woofer | Input Conditioner=Full_Range_Right, PEQ=Woofer_EQ_4, Rattle Limiter ×2, Protect Lite, PICL |
| 3 | Left_Woofer | 同上（Left） |
| 4 | Left_Tweeter | amp1 と同じ（Left） |

Hardware Configuration は全部 `I2S_Int_17pt5_IRQ_AEC_1025_I2Sdriver`（音声はコーデックから I2S で来る）。

ファームウェアを入れると I2C で読める値（wmfw の名前）: `TEMP_COIL_EST`（ボイスコイル推定温度）、`MAX_TEMP`、
`OVER_EXC_COUNT` / `MAX_EXC_BEFO_LIM` / `EXC_AFTER_LIM`（振幅）、`CAL_R` / `CAL_STATUS`（スピーカー抵抗の校正）、
`SDCA_SAPU29_PROTECTION_STATUS`、DRC の出力レベル、`AUDIO_SYSTEM_CURRENT_CPU_LOAD` など。
保護のしきい値も書けるが **触らない（読むだけ）**。

未確認: アンプが ASUS により secured（ホストから書き込み不可）になっていないか。動いたら最初にレジスタで確認する。

## 3. macOS 側の構成（GA403WM で動いた方式をこの機種に移す）

参照: `~/strix890m/hub`（thanhnndev/ga403wm-hackintosh）ブランチ `origin/audio/strixamp-rogaudio`
（`docs/AUDIO-ROG.md`、`docs/AUDIO-TAHOE.md`、`kexts/StrixAmp`、`tools/strixampctl.c`、`macos/RogAudio`、`patches/applealc`）。
GA403 は ALC285 + CS35L56 ×2 で、内蔵スピーカーの音出しまで確認済み。

```
アプリ → 仮想出力デバイス（BetterAudio、AudioServerPlugIn）→ 常駐 DSP（SpeakerDsp）→ Built-in Output
       → AppleHDA（SimpleHDA で復活）→ ALC294 → I2S → CS35L56 ×4（ファームウェア: 保護 + 基本補正）→ スピーカー
```

### 手順 1: AppleHDA を戻す（再起動 1 回）
- Tahoe 26 は AppleHDA.kext 自体が無い。**SimpleHDA**（laobamac/SimpleHDA、最新 v1.0.3）が Sequoia の AppleHDA を
  OpenCore 経由で読み込む（/System は触らない）。HAL プラグイン pkg（Apple 署名の AppleHDAHALPlugIn）も入れる。
- **AppleALC**（最新 1.9.8）。ALC294 のレイアウト: 11 12 13 15 21 22 24 28 44 66 99。ASUS のものを選び、
  起動後にコーデックダンプでピンを合わせる（必要なら独自レイアウト、GA403 の `patches/applealc` の方式）。
- 要件: Lilu ≥ 1.7.1（入っている）、`DisableLinkeditJettison = true`、順番 Lilu → AppleALC → SimpleHDA、`shda-lang=en`。
- 既知の問題（GA403 調べ）: ALC285 でジャックのノイズ（coef 0x10）、`AFGLowPowerState=3` でアイドル割り込みが増える（+3 W）。
  この機種でも消費電力と一緒に確認する。
- ここでヘッドホン・内蔵マイク・HDMI 音声は動く見込み。内蔵スピーカーはアンプが寝ているので鳴らない見込み。

### 手順 2: アンプ（再起動 1 回）
- StrixAmp を移植（ZenbookAmp）: アドレスを 0x30–0x33（書き込み可）+ 0x3A（読むだけ）、リセット GPIO 9、speaker-ID 無し。
  カーネルは仕組みだけ（I2C 操作列の実行と書き込み範囲の制限）、手順はユーザー側（strixampctl の移植）。
- 起動時: リセット解除 → wmfw + amp1..4.bin を書き込み → ASP（I2S 受け口）設定 → 再生。スリープ復帰でもやり直す。
- 0 dB を超える音量、昇圧などの危ないレジスタは禁止のまま。

### 手順 3: 音作り（BetterAudio を移植）
- 元: `~/Downloads/betterAudio.zip`（Windows の APO 版。このPC用に作ったもの）。`src/dsp/SpeakerDsp.h`（1066 行、
  確保なしのリアルタイム処理、OS 非依存）をそのまま使う。設定は `betteraudio.ini` をそのまま読む。
- 仮想出力デバイス + 常駐 DSP（GA403 の RogAudio / rogaudiod と同じ形。既定デバイスの付け替え、Built-in を 0 dB に固定して
  音量を仮想デバイス側で持つ、の 2 点は GA403 で必要だった）。
- 保護（振幅・熱）はアンプのファームウェアがスピーカーごとにやるので、BetterAudio 側の保護段は予備と監視にする。
  熱モデルの入力を筐体温度の推定から、アンプの `TEMP_COIL_EST` の実測値に替える。
- Mac の AppleHDA の DSP（AppleALC レイアウトの SoftwareDSP）も使えるが、パラメータは MacBook Pro のスピーカー向け。
  比較用に作る程度。

## 3.5 実機で分かったこと（2026-12-07）
- コーデックは ALC294 で確定（`0x10EC0294`、レイアウト 44 で認識）。アンプ 4 個はファームウェア + 機種専用チューニングで再生状態。
- **こもった音（耳に水が入った感じ）の原因**: スピーカーのピンが 2 本（0x17 と 0x15）あり、レイアウト 44 は 0x17（DAC 0x03）しか
  使わない。Linux の `ALC294_FIXUP_BASS_SPEAKER_15` と同じく 0x15 も同じ DAC で鳴らすと直った（手で試して確認）。
  `zbampctl daemon` が 0x15 を 0x17 の写し（電源・接続・ピン制御・EAPD・ミュートと音量）に 0.5 秒ごとに保つ。
  verb は本家 AppleALC 1.9.8 の ALCUserClientProvider 経由（`audio-install.sh --verbs`。SimpleHDA 内蔵の AppleALC には口が無い）。
- **48 kHz**: アンプは 48 kHz 前提（GLOBAL_SAMPLE_RATE）。内蔵出力を 48 kHz にした（CoreAudio の設定、ユーザーごとに保存）。
- **工場校正**: Windows の UEFI 変数 `CirrusSmartAmpCalibrationData` に 4 個分の calR が残っている（約 6290 ×2、約 3640 ×2）。
  起動時に silicon ID で照合して CAL_AMBIENT / CAL_R / CAL_STATUS / CAL_CHECKSUM に書き、AUDIO_REINIT（Linux cs-amp-lib と同じ）。
- 温度: `sudo zbampctl temps`（TEMP_COIL_EST、MAX_TEMP、振幅の制御値。読むだけ）。

## 3.6 手順 3 の実装（zbdsp、2026-12-07）
- `post-install/audio/zbdsp/`: BetterAudio の `SpeakerDsp.h` / `SharedState.h` と `betteraudio.ini` をそのまま使う。
- 仮想デバイスは作らない。CoreAudio のプロセスタップ（全アプリ、タップ中はミュート）→ 非公開の集約デバイス → DSP → Built-in Output。
  既定の出力が内蔵スピーカー（データソース `ispk`）のときだけタップを張り、ヘッドホン・HDMI・Bluetooth では外す。
  zbdsp が落ちるとタップも消えて素通しに戻る。macOS の音量は DSP の後でかかる（hwVolume = true として模型を音量で縮める）。
- 入れ方: `bash post-install/audio-dsp-install.sh`（sudo 不要、LaunchAgent）。「画面とシステムオーディオ収録」→
  「システムオーディオ収録のみ」に `~/Library/Application Support/zbdsp/zbdsp` を手で足す（launchd からは許可ダイアログが出ない）。
- 温度: アンプの `TEMP_COIL_C` は Q15 の ℃（実測 23〜32 ℃。`TEMP_COIL_EST` は抵抗の推定値で、CAL_R 比 +5% ≒ +12 K と合う）。
  zbampctl daemon が 3 秒ごとに読み `/var/run/zbamp-status.plist` の `coilC` に出す。100 ℃ で記録、130 ℃ で非常停止。
  zbdsp は一番熱いコイルの実測値を熱模型の周囲温度に使う（模型の発熱分を上乗せするので安全側）。
- zbdsp はログインキーチェーンの自己署名証明書 `zenbook-local-codesign` で署名する（作り直しても録音の許可が残る）。

## 4. 未確認・注意
- コーデックが本当に ALC294 か（手順 1 の後に `IOHDACodecVendorID` で確認）。
- アンプが secured かどうか。
- 内蔵マイクが HDA（ALC294 の DMIC ピン）か ACP 経由か。ACP 経由なら macOS にドライバが無い。
- SimpleHDA と NMX（GPU スタック）の組み合わせは未試験。
