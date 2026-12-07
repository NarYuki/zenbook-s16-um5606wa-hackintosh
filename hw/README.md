# このPCの画面・GPUの実測値（Linuxで取得、2026-12-07）

GPUドライバの移植で参照する値。

| 項目 | 値 |
|---|---|
| GPU | Radeon 890M `1002:150e`、PCI `c4:00.0`（macOSでは `PciRoot(0x0)/Pci(0x8,0x1)/Pci(0x0,0x0)`） |
| IP | GC 11.5.0 / DCN 3.5 / VCN 4.0.5 / PSP 14.0.0 / SMU 14.0.0 |
| UMA（専用VRAM） | **512MB**（BIOS既定。Linuxでは別にGTT 15.6GBをメインメモリから共有） |
| 内蔵パネル | Samsung `ATNA60CL10-0`（SDC 0x41AF）、eDP、OLED、2880x1800、48〜120Hz、10bit、最大616cd/m² |
| バックライト | `amdgpu_bl1`（type raw、最大400000）。OLEDなのでAUX/DPCD経由の輝度制御 |
| 外部出力 | HDMI-A x1、DP x7（USB-C/USB4経由）。HDMIのDIG番号は未確認（macOS上で `phxhdmi status` で調べる） |
| Wi-Fi | MT7925 `14c3:7925`（PCI `c3:00.0`） |
| Bluetooth | USB `13d3:3608` |

- `edid-card1-eDP-1.bin` / `edid-eDP-1.txt`: 内蔵パネルのEDID
- BIOSには「UMA Frame Buffer Size」の設定項目がある（`AsusUmaFrameBufferSetup`）が、設定画面に表示されるかは未確認
