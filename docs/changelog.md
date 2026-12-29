# 更新记录

发布版本以日期命名（`vYYYY.MM.DD`），附件见 [GitHub Releases](https://github.com/Liren66/OmniCore-SDR-Firmware/releases)。

## 版本对应关系

| 发布 | FPGA `CH32H417_IP` | SDK 标识 | CH32 桥接 | OmniCore Host |
|---|---|---|---|---|
| **v2026.12.29** | 1.3（`0x01030003`）+ OC_SYNC_AXI 1.0 + **OC_HOP_ENGINE_AXI 1.1** + **`axi_ad9361` 硬件双门控 IQ8** | `SDK_CMD_1.4_20261225_OC122_IQ8ALL`（不变） | 1.0.1 | 0.6.0+；47 MHz – 6.2 GHz 内部 LO 需 1.1.2；以太网 libiio 8-bit IQ 需 **OmniCore-SDR-Linux 1.6.0+** |
| v2026.12.26 | 1.3（`0x01030003`，位流不变）+ OC_SYNC_AXI 1.0 + **OC_HOP_ENGINE_AXI 1.1** | `SDK_CMD_1.4_20261225_OC122_IQ8ALL`（拓展内部 LO 至 **47 MHz – 6.2 GHz** + RFPLL 修复） | 1.0.1 | 0.6.0+；跳频 0.9.0+；UHSIF 训练 1.0.1+；全模式 IQ8 与 122.88 MS/s 超频 1.1.0+/1.1.1；**47 MHz – 6.2 GHz 内部 LO 需 1.1.2** |
| v2026.12.25.1 | 1.3（`0x01030003`，位流不变）+ OC_SYNC_AXI 1.0 + **OC_HOP_ENGINE_AXI 1.1** | `SDK_CMD_1.4_20261225_OC122_IQ8ALL`（修复超频下宽带 BBF/TIA/TX2 与 `0x3F6` 保持） | 1.0.1 | 0.6.0+；跳频 0.9.0+；UHSIF 训练 1.0.1+；全模式 IQ8 与 122.88 MS/s 1R1T 超频推荐 **1.1.1** |
| v2026.12.25 | 1.3（`0x01030003`，全模式 IQ8 单通道 4096×96 FIFO + 1R1T 122.88 MS/s 超频）+ OC_SYNC_AXI 1.0 + **OC_HOP_ENGINE_AXI 1.1** | `SDK_CMD_1.4_20261225_OC122_IQ8ALL` | 1.0.1 | 0.6.0+；跳频 0.9.0+；UHSIF 训练 1.0.1+；全模式 IQ8 与 122.88 MS/s 1R1T 超频需 **1.1.0+** |
| v2026.12.07 | 1.3（`0x01030002` rev16，RX IQ8 对称奇偶舍入 `round12to8` 消除 -45 dBFS 直流偏置）+ OC_SYNC_AXI 1.0 + **OC_HOP_ENGINE_AXI 1.1** | `SDK_CMD_1.3_20261202_HOP` | 1.0.1 | 0.6.0+；跳频 0.9.0+；`och uhsif-train` 1.0.1+；8-bit 零偏置收发推荐 **1.0.3+** |
| v2026.12.03.1 | 1.3（`0x01030002`，逐位 IDELAYE2 训练 + RX PRBS-32）+ OC_SYNC_AXI 1.0 + **OC_HOP_ENGINE_AXI 1.1** | `SDK_CMD_1.3_20261202_HOP`（新增 `uhsif_train=1`） | 1.0.1 | 0.6.0+；跳频需 0.9.0+；`och uhsif-train` 需 **1.0.1+** |
| v2026.12.03 | 1.3（`0x01030001`，IDELAYE2 校准 + 时序优化）+ OC_SYNC_AXI 1.0 + **OC_HOP_ENGINE_AXI 1.1** | `SDK_CMD_1.3_20261202_HOP` | 1.0.1 | 0.6.0 及以上；硬件跳频需 **0.9.0+**（推荐 **0.9.1**） |
| v2026.12.02 | 1.3（`0x01030001`）+ OC_SYNC_AXI 1.0 + **OC_HOP_ENGINE_AXI 1.1** | `SDK_CMD_1.3_20261202_HOP` | 1.0.1 | 0.6.0 及以上；硬件跳频需 **0.9.0+**（推荐 **0.9.1**） |
| v2026.11.08 | 1.3（`0x01030001`）+ OC_SYNC_AXI 1.0（`BOOT.bin` 同 v2026.11.07.2） | `SDK_CMD_1.2_20261107_SYNC` | **1.0.1** | 0.6.0 及以上；每次查询 USB-C 电流需 0.7.1 |
| v2026.11.07.2 | 1.3（`0x01030001`）+ OC_SYNC_AXI 1.0 | `SDK_CMD_1.2_20261107_SYNC` | 1.0.0 | 0.6.0 及以上；多板同步 `och sync` 需 0.7.0 |
| v2026.11.07.1 | 1.3（`0x01030001`，位流不变） | `SDK_CMD_1.1_20261107_EVTCOUNT` | 1.0.0 | 0.6.0 及以上（0.6.1 读取事件 `count`） |
| v2026.11.07 | 1.3（`0x01030001`） | `SDK_CMD_1.1_20261107_FRAMED` | 1.0.0 | **0.6.0 及以上** |
| v2026.11.03 | 1.1 | `SDK_CMD_1.0_20261026_VCXO` | 1.0.0 | 0.5.x（USB 升级需 0.5.0+） |
| v2026.10.29 / .1 | 1.1 | `SDK_CMD_1.0_20261026_VCXO` | 无版本号、无 Bootloader | 0.5.x 及以前 |

`BOOT.bin` 与 OmniCore Host 必须按上表配套；CH32 桥接固件对数据内容透明，与 Zynq 固件版本无关。

## v2026.12.29：`axi_ad9361` 硬件双门控 8-bit IQ 模式（供 Linux libiio 使用）

仅更新 `BOOT.bin` 中的 FPGA 位流（`bit-9f77092d32c6`，SHA-256 `9f77092d32c6d2e87d911176ffbaf9698e13c377e2e00c7c017d52104c19ae26`）；`CH32H417_IP`（`0x01030003`）、Zynq no-OS 应用（`SDK_CMD_1.4_20261225_OC122_IQ8ALL`）与 CH32 桥接固件（`1.0.1`）均保持不变。以太网 `libiio` 8-bit IQ 传输需配合 **[OmniCore-SDR-Linux v1.6.0](https://github.com/Liren66/OmniCore-SDR-Linux/releases/tag/v1.6.0)** 使用。

- **RTL 改动（均在 `axi_ad9361` IP 内部，无外部 BD 端口变更）**：
  - `ip_repo/adi/common/up_adc_common.v`：`REG_CNTRL (0x0044)` 新增 `BIT(16)` `up_adc_iq8_en`，经 `up_xfer_cntrl #(.DATA_WIDTH(38))` 跨时钟域输出 `adc_iq8_en`。
  - `ip_repo/adi/axi_ad9361/axi_ad9361_rx.v`：引出 `adc_iq8_en`。
  - `ip_repo/adi/common/up_dac_common.v`：`REG_CNTRL_2 (0x0048)` 新增 `BIT(16)` `up_dac_iq8_en`，经 `up_xfer_cntrl #(.DATA_WIDTH(24))` 跨时钟域输出 `dac_iq8_en`。
  - `ip_repo/adi/axi_ad9361/axi_ad9361_tx_channel.v`：新增 `dac_force_dma` 输入，在不改变 `dac_enable_int` 的前提下将数据多路选择切至 `dma_data[15:4]`。
  - `ip_repo/adi/axi_ad9361/axi_ad9361_tx.v`：双门控 `dac_iq8_ch0_active_s = dac_iq8_en_s & dac_enable_i0 & ~dac_enable_q0`（ch1 同理），将 `{dac_data_i0[7:0], 8'h00}` 与 `{dac_data_i0[15:8], 8'h00}` 扩展送往 I/Q 通道。
  - `ip_repo/adi/axi_ad9361/axi_ad9361.v`：双门控 `adc_iq8_ch0_active_s = adc_iq8_en_s & adc_enable_i0 & ~adc_enable_q0`（ch1 同理），采用与 `CH32H417_Fsm.v` 一致的对称奇偶舍入打包 `{round12to8(adc_data_q0_s[11:0]), round12to8(adc_data_i0_s[11:0])}`。
  - 新增 `scripts/build_iio_iq8_bitstream.tcl`（刷新 `component.xml` 校验、清理 IP 缓存并重编位流）。
- **时序与实板验证（Vivado 2018.3）**：
  - 布线后时序：`WNS = +0.085 ns`（`0 / 77,558` 违例）、`WHS = +0.026 ns`（`0 / 75,920` 违例）、`WPWS = +0.264 ns`（`0 / 34,620` 违例）。
  - 实机验证（搭配 Linux `6.1.70-OmniCore-SDR`）：`iq_mode=8bit` 下 `TX16→RX8` / `TX8→RX8` 数字回环 **0 误码**、单音 FFT 杂散干净（DC `-156.5 / -168.6 dBc`）、双门控保护下 16-bit 采集 `err_I=0, err_Q=0`；千兆网口连续采集 1R **50.0 MSPS** / 2R **25.0 MSPS**（134.2 MB）**0 断档**。
  - 回归验证：16-bit libiio `iio_integrity.ps1`（`13.5 MSPS 4ch` 0 错误 / 0 断档）、`iio_tx_loopback.ps1`（RX1 `+316.5 dB` / RX2 `+316.3 dB`）、USB 3.0 `och selftest`（PASS）与 `och bench`（`2T2R 30.72M 12-bit 5s`，`368.64 MB/s`，0 故障）。

## v2026.12.26：拓展 AD9361 内部本振范围至 `47 MHz – 6.2 GHz`（含 RFPLL 修复）

仅更新 `BOOT.bin` 中的 Zynq no-OS 应用；FPGA 位流（`CH32H417_IP` 1.3 `0x01030003`）与 CH32 桥接固件（`1.0.1`）均保持不变。外部本振（`EXT_LO`）仍按 UG-570 保持 `70 MHz – 4 GHz`。推荐配合 **[OmniCore Host 1.1.2](https://github.com/Liren66/OmniCore-SDR-Host/releases/tag/v1.1.2)** 使用。

- **RFPLL 底层修复与范围拓展（`ad9361.h`、`ad9361.c`、`ad9361_api.c`、`command.c`、`sdr_hop.c`）**：
  - 将 `MIN_CARRIER_FREQ_HZ` / `MAX_CARRIER_FREQ_HZ`、控制台命令 `rx_lo_freq=` / `tx_lo_freq=` 及跳频字典边界统一更新为 `47 MHz – 6.2 GHz`。
  - 修复 `ad9361_calc_rfpll_int_divder()`：严格限定 `vco_div ∈ [0, 6]`（`÷2 .. ÷128`），避免 `>6 GHz` 算出 `-1` 以及 `<46.875 MHz` 算出 `7`（关闭 LO 分频器）。
  - 钳位 `ad9361_rfpll_vco_init()` 中 `SynthLUT` 查表索引防止越界；将 `ad9361_adi_gt_info[]` 高端完整/分离增益表 `.end` 扩展到 `MAX_CARRIER_FREQ_HZ`。
  - 将 `ad9361_check_cal_done()` 对 VCO 锁相状态的超时由 `2.4 s` 收紧至 `~120 ms`；在 `ad9361_rfpll_int_set_rate()` 失败时恢复 `cached_*_rfpll_div`、`current_*_lo_freq` 并重锁至上一有效频点。
  - `ad9361_api.c` 保持 `EXT_LO` 严格限制在 `70 MHz – 4 GHz`。
- **板上实测（`OMNICORE1972907D`，AD9361 `20.2–21.9 °C`）**：
  - 探索扫频确认硬失锁悬崖为 `42.75 MHz` / `6490–6500 MHz`；最终选取零电荷泵过压的稳健区间 **`47 MHz – 6200 MHz`**（全程 `0x247=0x02`, `0x287=0x02`，5/5 往返调谐锁定，回读精度 `±2 Hz`）。
  - `46 MHz` / `6250 MHz` 干净拒绝；`47 MHz` 下切 `EXT_LO` 干净拦截并保持内部 LO 锁定。
  - `och rx`（`10 MS/s / sc16 / 0.1 s`）于 `47 MHz`、`6200 MHz` 均 0 错误。
  - 2 s `och bench`（`122.88 MS/s 1R1T 8-bit`）：`47 MHz` `244.01 / 243.89 MB/s`、`6200 MHz` `243.89 / 244.02 MB/s`，**0 溢出 / 0 欠流 / 0 错误**；`och selftest` PASS。

## v2026.12.25.1：修复 `122.88 MS/s` 超频下宽带模拟 BBF / TIA / TX 二级滤波器保持

仅更新 `BOOT.bin` 中的 Zynq no-OS 应用；FPGA 位流（`CH32H417_IP` 1.3 `0x01030003`）与 CH32 桥接固件（`1.0.1`）均保持不变。推荐配合 **[OmniCore Host 1.1.1](https://github.com/Liren66/OmniCore-SDR-Host/releases/tag/v1.1.1)** 使用。

- **修复（`ad9361.c`、`sdr_fir.c`）**：
  - `ad9361_update_rf_bandwidth()`、`ad9361_tx_quad_calib()`、`TX_QUAD_CAL` 与 `sdr_fir_program()` 在 `oc_122m_active` 时固定以 `56 MHz` 最宽基线校准（`0x0D0=0x57, 0x0D1=0x0C, 0x1DB=0x20`），结束后重应用 `ad9361_apply_oc_122m_regs(true)`（`0x0C2..0x0C6=0x9F, 0x0C7..0x0C9=0x00, 0x1E2=0x00, 0x3F6=0x03`），同时保留 `current_rx_bw_Hz`/`current_tx_bw_Hz` 供回读与退出恢复。
  - `ad9361_bist_prbs()` 在 `oc_122m_active` 时保留 `0x3F6[1:0]=0x03`。
- **板上实测（Windows 11 + USB 3.0 + OCH 1.1.1）**：
  - 超频态下显式执行 `rx/tx_rf_bandwidth=28M,18M` 全部 22 个相关寄存器逐位不变。
  - `och selftest`（`122.88 MS/s`）通过并保留 `0x3F6=0x03`。
  - 3 s `1T1R 8-bit @ 122.88 MS/s`：`244.59 / 244.61 MB/s`，**0 溢出 / 0 欠流 / 0 错误**。
  - 接收噪底 PSD（`122.88 MS/s`, 逻辑带宽 `18 MHz`）：`±5..±20 MHz` 平坦（`-0.99..+0.40 dB`），`±25 MHz` 仅 `-1.47 / -2.07 dB`，退出后干净恢复 `30.72 MS/s 2R2T bw=18M`（`0x3F6=0x00, 0x1DB=0x60, 0x0D0=0x56`）。

## v2026.12.25：全模式 8-bit USB IQ 与 AD9361 122.88 MS/s 1R1T 超频（SDK `SDK_CMD_1.4_20261225_OC122_IQ8ALL`）

同时更新 `BOOT.bin` 中的 FPGA 位流（`CH32H417_IP` 1.3 `0x01030003`）与 Zynq no-OS 应用（`SDK_CMD_1.4_20261225_OC122_IQ8ALL`）；CH32 桥接固件（`1.0.1`）保持不变。使用全模式 IQ8 与 122.88 MS/s 1R1T 超频请配套 **[OmniCore Host 1.1.0](https://github.com/Liren66/OmniCore-SDR-Host/releases/tag/v1.1.0)**（其余功能与 OCH 0.6.0+ 向下兼容）。

- **FPGA `CH32H417_IP` 1.3（`0x01030003`）**：
  - 将单通道异步 FIFO 深化（`ch417_std_adc_single` `24×16384 → 96×4096`，`ch417_std_dac_single` `96×4096 → 24×16384`），除双通道 `2R/2T/2T2R`（4092 帧/块）外，全面开放 `1R/1T/1T1R/2R1T/2T1R`（单通道 8184 样点/块）的 8-bit USB IQ 通路，并保留 rev16 `round12to8` 奇偶舍入。
  - Vivado 2018.3 实现收敛：**`WNS = +0.089 ns`、`TNS = 0.000 ns`**，**`WHS = +0.020 ns`、`THS = 0.000 ns`**，**`WPWS = +0.264 ns`**，0 违例、0 DRC 错误；LUT `18,991 / 53,200`（35.70%）、FF `33,532 / 106,400`（31.52%）、BRAM `109 / 140`（77.86%）、DSP `28 / 220`（12.73%）。
- **Zynq SDK `SDK_CMD_1.4_20261225_OC122_IQ8ALL`**：
  - `system_info?` 上报 `iq8_all_modes=1` 与 `overclock_122m=1`，`iq_format?` 上报 `scope=all`；放开 `CH32H417_IP.c`（`>= 0x01030003U`）对 `IQ8` 的 `2T2R` 限制。
  - 新增 AD9361 122.88 MS/s `1R1T` LVDS DDR 超频（`MODE_1x1`，`DATA_CLK = 2×Fs = 245.76 MHz`，保持 `RX_FRAME_PULSE_MODE = 1` / `0x010 = 0xC8`，旁路 FIR，写入宽带 BBF 与 `0x3F6 = 0x03`，退出超频自动恢复 `0x00`），并修复 `1R1T` 下调节 `rx1/rx2_gc_mode` 与 `rx1/rx2_rf_gain` 时意外开启非活动通道位的问题。
- **仿真与板上实测（Windows 11 + USB 3.0 + OCH 1.1.0）**：
  - `tb_ch32h417_time.sv`（A–M 全段）Vivado `xsim` 仿真输出 `TB RESULT: PASS`。
  - `live_verify_all`：**PASS（0 失败）**——6 种标准 SC8 BIST 回环（`1T1R ch1/ch2`、`2R1T`、`2T1R`、`2T2R`，`bad=0`）与 `80/100/122.88 MS/s`（`ch1` 与 `ch2`）超频回环、40 MHz 内部 PPS 间隔精确对齐（`80,000,000`、`100,000,000`、`122,880,000`）并干净回归 `2T2R @ 30.72 MS/s`（`0x3F6=0x00`）。
  - `och bench`（5 s × 16 项）：**16/16 PASS（0 溢出 / 0 欠流 / 0 错误）**，含 61.44 MS/s 全部 8-bit 组合与 122.88 MS/s 1R/1T 12-bit（`367.71 / 367.69 MB/s`）、1R/1T 8-bit（`244.77 / 245.14 MB/s`）、1T1R 8-bit 全双工（`245.19 / 245.19 MB/s`）。
  - `hw_timestamp_test`（30.72 / 61.44 MS/s）**PASS（0 失败）**；MATLAB R2025a MEX 实机验证 **PASS**。

## v2026.12.07：RX `IQ8` 对称奇偶舍入（消除 8-bit 截断直流偏置峰）

仅更新 `BOOT.bin` 中的 FPGA 位流（`CH32H417_IP` 1.3 `0x01030002` rev16）；Zynq no-OS 应用（`SDK_CMD_1.3_20261202_HOP`）与 CH32 桥接固件（`1.0.1`）均保持不变。若需同时消除 TX 发射端在 `8-bit` 模式下的截断本振泄露，请配套使用 **[OmniCore Host 1.0.3](https://github.com/Liren66/OmniCore-SDR-Host/releases/tag/v1.0.3)**（其他功能与 OCH 0.6.0+ 向下兼容）。

- **根因与修复（`CH32H417_Fsm.v` `round12to8`）**：
  - 原先 `iq8_active_u` 模式直接截取高 8 位 `[11:4]`（等价向 $-\infty$ 取整的地板截断），导致零均值热噪声在 `[-8..-1]` 全部塌缩到 `-1`、在 `[0..+7]` 塌缩到 `0`，从而在 RX 接收端产生固定约 `-0.45 ~ -0.5 LSB₈`（约 `-45 dBFS`、高出底噪 `+30 dB` 以上）的直流尖峰。
  - 新增饱和奇偶舍入（round-half-to-even）函数 `round12to8(input [11:0] s)`：`[-8..+8]` 严格归零、`+2047` 饱和钳位不溢回，实现与实现后 `WNS = +0.037 ns`、`WHS = +0.029 ns`，CDC 保持全安全收敛。
- **仿真与板上实测（`OMNICORE68AA950A`，`44 MS/s` 2T2R + 配套 OCH 1.0.3）**：
  - `tb_ch32h417_time.sv`（更新 `mode == 2` IQ8 期望断言）Vivado `xsim` 仿真输出 `TB RESULT: PASS`。
  - JTAG 加载实测：`och selftest` 全通过；`8-bit 61.44 MS/s 2T2R` 双向满速 0 溢出 / 0 欠流；`44 MS/s` 8-bit RX 纯噪声直流均值由 `(-0.45, -0.41) LSB₈`（`-46.4 dBFS`，`+30.4 dB` 尖峰）降至 `(+0.00, +0.00) LSB₈`（`-89.0 dBFS`，`+0.3 dB` 完全没入底噪）。

## v2026.12.03.1：CH32H417 UHSIF 逐位 IDELAYE2 自动训练与硬件 RX PRBS-32 校验

更新 `BOOT.bin` 中的 FPGA 位流（`CH32H417_IP` 1.3 `0x01030002`）与 Zynq no-OS 应用（新增 `uhsif_train=1`）；CH32 桥接固件保持 1.0.1。自动训练功能需配合 **[OmniCore Host 1.0.1](https://github.com/Liren66/OmniCore-SDR-Host/releases/tag/v1.0.1)**，其余功能向下兼容。

- **FPGA `CH32H417_IP` v1.3（`0x01030002`）**：
  - 保留全部 38 路 `IDELAYE2` 上电默认值 `24`，通过 AXI `0x5C..0x70` 开放 38 路逐位 `IDELAYE2` 读写、TX PRBS-32 硬件误码校验器（533 MB/s 线速无射频发射）与 RX PRBS-32 硬件测试源。
  - `tb_ch32h417_time.sv` 仿真通过；实现时序：**WNS = +0.293 ns**、**TNS = 0.000 ns**、**WHS = +0.025 ns**、`ch32h417_clk` **WNS = +0.511 ns**、`IDELAYE2 = 45`、`IDELAYCTRL = 2`、`ZHOLD_DELAY = 0`，CDC 146/146 Safe。
- **Zynq SDK**：新增 `sdr_uhsif_train.c/.h`，`system_info?` 上报 `uhsif_train=1`，提供 `uhsif_delay?`、`uhsif_delay=`、`uhsif_train_en=`、`uhsif_train_clear!`、`uhsif_train_status?`。
- **板上实测（Windows 11 + USB 3.0 + OmniCore Host 1.0.1）**：
  - `och uhsif-train`（136 ms）与 `--per-bit`（466 ms）扫描 0..31 全通过、默认抽头 `24` 保持不变，TX/RX 64/64 块 PRBS-32 校验均 0 误码；训练后 `2TX 61.44M`（368.776 MB/s）与 `2T2R 44M`（264.240 / 264.017 MB/s）30 秒连跑 0 异常。

## v2026.12.03：CH32H417 UHSIF 输入 IDELAYE2 校准与 FPGA 时序余量优化

仅更新 `BOOT.bin` 中的 FPGA 位流；Zynq no-OS 应用（`SDK_CMD_1.3_20261202_HOP`）与 CH32 桥接固件（1.0.1）均保持不变，上位机兼容性同 v2026.12.02（0.6.0+ 通用，硬件跳频需 0.9.0+ / 推荐 0.9.1）。

- **修复长时间高吞吐 TX / 2T2R 偶发 `tx_header_error` 丢帧**：
  - 根因定位：在 133.333 MHz CH32H417 UHSIF 接口下，Vivado 原先对 `tx_pin_*` 输入 IOB 寄存器自动插入未校准 `ZHOLD_DELAY`（Slow 角延迟 `+6.250 ns`），热态漂移后使部分数据线采样窗口逼近周期边界，引起连续流块头校验偶发失败（`code=5`）并导致丢帧。
  - 修复方案：在 `CH32H417_Fsm.v` 综合分支中为 32 位 `CH32H417_DATA` 显式例化 `IOBUF`，并为全部 38 路 CH32H417 输入信号（32 位数据 + `SEL[1:0]` / `OE_n` / `RD_n` / `WR_n` / `CS_n`）例化 `IODELAY_GROUP = "dev_if_delay_group"` 的 200 MHz `IDELAYCTRL` 实时 PVT 校准 `IDELAYE2`（`VAR_LOAD`，默认抽头 `24`），彻底清除 `ZHOLD_DELAY`（routed DCP 中为 0），并通过 AXI 寄存器 `0x5C`（`0x43C1005C`）暴露 5-bit 在线抽头读/写用于产线/硬件眼图调试。
- **FPGA 时序余量（WNS）大幅提升**：
  - 对 `CH32H417_Fsm` 与 `OC_HOP_ENGINE_AXI` 关键组合路径实施流水寄存器化、扇出收敛与 `rdne_out`/`wrnf_out` IOB 打包，并在 `constrain.xdc` 与 `scripts/build_hop_bitstream.tcl` 中补充 `SLEW FAST`、异步复位 `set_max_delay` 及实现阶段临时过约束优化（布线后清除恢复正常 Clock Uncertainty）。
  - 最终实现收敛：全局 / `rx_clk`（245.761 MHz）**WNS = +0.370 ns**（较 v2026.12.02 的 `+0.207 ns` 提升 **+79%**），**TNS = 0.000 ns**，**WHS = +0.036 ns**，**THS = 0.000 ns**；`ch32h417_clk` WNS **+0.846 ns**；`clk_fpga_0` WNS **+1.873 ns**。
- **验证与实测（Windows 11 + USB 3.0 5.0 Gbit/s + OmniCore Host 0.9.1）**：
  - `CH32H417_IP` 与 `OC_HOP_ENGINE_AXI` 的 `xsim` 仿真均输出 `TB RESULT: PASS`（0 错误）。
  - 板上硬件眼图扫描 `tap = 0, 4, 8, 12, 16, 20, 24, 28, 31` 全程 0 `tx_header_error` / 0 `tx_underflow`。
  - 默认 `tap=24` 连续 6×600 秒（共 1 小时）热态长稳压测：`2T2R 44 MS/s`（×2）、`2TX 61.44 MS/s`（×2）、`2RX 61.44 MS/s`（×2）全部达到线速满带宽且 **0 溢出、0 欠流、0 `tx_header_error`**。
  - `hop_benchmark` 第 1–4 项（10k 跳 UWB FDD + 定时 RX/TX 流、缓存快装、变采样率/变掩码及 IQ8）与 `--diag`（20–70 µs 全守护时间扫描）均 **0 underruns / 0 unlocks** 通过。

## v2026.12.02：硬件超宽带高速跳频与默认关闭 FIR（SDK `SDK_CMD_1.3_20261202_HOP`）

更新 FPGA 位流与 Zynq no-OS 应用（`BOOT.bin`）；CH32 桥接固件 1.0.1 不变，`CH32H417_IP` 1.3 与 `OC_SYNC_AXI` 1.0 保持兼容。硬件跳频功能需要 OmniCore Host **0.9.0 及以上**（推荐 **[0.9.1](https://github.com/Liren66/OmniCore-SDR-Host/releases/tag/v0.9.1)**）；不使用跳频时与 v2026.11.08 兼容，且 AD9361 FIR 默认关闭（可通过 `fir_enable=1` 或 `och fir ... on` 按需开启）。

- **FPGA 新增 `OC_HOP_ENGINE_AXI` v1.1**（`0x43C40000`）：直接接管 AD9361 SPI（可选 MUX，默认透传给 PS）与 `CTRL_IN[3:0]` fastlock 信号，在 70 MHz – 6 GHz 范围按样点节拍精确跳频。
  - **高速与热切换**：单向 RX/TX 支持 `50–100,000 µs`（最高 `20,000` 跳/秒），双向 FDD 支持 `100–100,000 µs`（最高 `10,000` 跳/秒，默认 100 µs 驻留 / 20 µs 保护时间）；支持在运行过程中通过 `CMD_UPDATE_TIMING` 于下一个 `dwell` 边界不停流原子热切换，并通过 `EFF_TIME`/`EFF_HOP` 上报精确生效时刻与跳号。
  - 仿真 `tb_oc_hop_engine_axi.sv`（A–E 全节）PASS；时序收敛：WNS **+0.207 ns**，WHS **+0.019 ns**。
- **SDK 改动**：
  - 新增 `sdr_hop.c/.h` 与系列命令：`hop_begin=`、`hop_ch=`、`hop_raw=`、`hop_seq=`、`hop_commit=`、`hop_cal!`、`hop_dict_read?`、`hop_arm=`、`hop_timing=`/`hop_timing?`、`hop_stop!`、`hop_status?`、`hop_spi_test?`。
  - `system_info?` 上报 `firmware=SDK_CMD_1.3_20261202_HOP` 与 `hop=1 max_dict=1024 max_seq=8192 hot_timing=1`。
  - `sdr_fir_boot()` 初始化后默认调用 `ad9361_set_trx_fir_en_dis(phy, 0)` 关闭内部可编程 FIR，保留平坦通带响应并避免高采样率冲突。
- **板上实测（Windows 11 + USB 3.0 + OmniCore Host 0.9.1）**：
  - `hw_timestamp_test` 全项 PASS；`och selftest`（`rx_prbs`/`tx_loopback`）PASS；`och bench` 1RX/2RX/1T1R/2T2R-IQ8 61.44 MS/s、1R2T 58 MS/s、2R2T 12-bit 44 MS/s 均 0 错误通过。
  - `hop_benchmark` 8/8 项全部通过（16 频 UWB FDD 万跳、缓存快装 44 ms、变采样率/变通道掩码、四天线空口隔离、单向 `50 µs` / 20k 跳与双向 FDD 在线热切换、停跳恢复）。
  - `hop_sweep` 60 秒 100 µs（3,750 遍 / 603,772 跳）与 60 秒 50 µs（7,500 遍 / 1,207,541 跳）长稳压测全程 `RX gaps 0`、`unlocks 0`、`underruns 0`。

## v2026.11.08：CH32 桥接 1.0.1（EP3 诊断查询）

只更新 CH32 应用（`OmniCore-Bridge-1.0.1.ocfw`、`Merge.bin`），Bootloader 与 Zynq `BOOT.bin` 与 v2026.11.07.2 相同。

- **修复**：`och info` 只有上电后第一次能显示 USB-C 3 A。原因是 HD3SS3220 状态只在上电时打印一次到 EP3 日志，第一个读取的主机把它读走后就没有了。
- **新增 EP3 OUT（0x03）**：主机发送 `typec?`，桥接固件现场读取 HD3SS3220 并在 EP3 IN 回复 `HD3SS3220: 08=.. 09=.. 0A=..`。只在查询时读一次，不轮询。Bootloader 描述符不变。
- 配套 OmniCore Host 0.7.1；旧版 OCH 仍可用（不使用 EP3 OUT）。

## v2026.11.07.2：多板同步（SDK `SDK_CMD_1.2_20261107_SYNC`）

位流与 Zynq 应用都有更新，CH32 桥接固件不变；`CH32H417_IP` 仍为 1.3。配套 OmniCore Host 0.7.0（`och sync`）。

- **FPGA**：新增 IP `OC_SYNC_AXI` 1.0（`0x43C30000`）。REF_OUT（T9→J13）由 CLK_FB_FPGA（H17）四分频输出 10 MHz；TRIG（Y6→J9）支持命令、周期、在 PPS 时触发；AD9361_SYNC（U20）与 PPS_EXT 的沿计数和间隔测量；时间基准的 PPS 输入可在 PPS_EXT 和 AD9361_SYNC 之间切换。时序收敛：WNS +0.217 ns，WHS +0.036 ns。
- **SDK**：新增 `sync_status?`、`ref_out=`、`trig_*`、`sync_loopback=`、`sync_clear!`、`mcs_step=`、`mcs_run!`、`time_source=sync` 和 `EVT type=sync_in`。上电默认关闭输出，时间基准 PPS 仍取 PPS_EXT，原有行为不变。
- **已测**（单板、无外部参考）：IP 仿真通过；`och sync --loopback --no-mcs --monitor 1` 时间在 TRIG 沿装载，1 s 周期下 SYNC 间隔恒为 40000000，相邻沿的样点时间相差恰好 30720000；MCS 0–5 步与 `mcs_run!` 后，`hw_timestamp_test` 通过，bench 2T2R 44、2T1R 58、1T2R 58.5、2RX 61.44 MS/s 均无故障。
- **未测**：需要两块以上的板子才能验证 REF_OUT 波形与从板锁定、线缆上的 SYNC、MCS 的实际对齐效果，以及公共参考模式。

## v2026.11.07.1：过载事件合并

只更新 Zynq 应用（`BOOT.bin`），位流与 CH32 桥接固件不变。

- **修复**：TX/RX 过载（例如 2T2R 12 位 50 MS/s）时 `tx_underflow`/`rx_overflow_gap` 事件刷满控制串口，命令回复（包括停止命令）排队、事件 FIFO 溢出丢失 RX GAP 事件。SDK 现在合并这两类事件：第一条立即输出，之后每 250 ms 最多一条带 `count=` 的汇总行（见 [SDK 命令](sdk-commands.md#异步事件)）。停止某个方向时立即补报剩余汇总。行格式向后兼容 OCH 0.6.0；OCH 0.6.1 读取 `count`。仅 SDK 改动，位流不变。
- **吞吐实测更正**：以前的档位搜索（61.44/56/50/46/42）跳过了中间速率。按 0.5 MS/s 细扫并做 300 秒长测后，2T2R 12 bit 最高 **44 MS/s**（原记 42），1T2R 最高 **58.5 MS/s**、2T1R 最高 **58 MS/s**（原记均为 56）；上限仍是 UHSIF 总线约 532 MB/s（RX + TX）。

## v2026.11.07：成帧 USB 传输与硬件时间戳

Zynq 固件更新，CH32 桥接固件不变。**不兼容旧上位机。**

- **新增**
  - 64 位样点时间基准，1 tick = 1 个样点；可立即设置或在下一个 PPS 沿装载。
  - PPS 源：外部（J6 `PPS_EXT`）或内部（AD9361 `CLK_OUT` 40 MHz 经 FPGA 分频）。为此开启 AD9361 `CLK_OUT`，FPGA 新增 U10 输入。
  - 成帧传输：每个 16 KiB 块 = 16 字节头 + 16368 字节载荷，块内整数个样点，无相位拼接。
  - RX：时间戳、定时开始、指定样点数、停止命令；溢出时补零并在下一块标 GAP，丢样数精确可知。
  - TX：按块头时间在指定样点开始突发；迟到突发丢弃；突发完成、迟到、欠流均以带时间的事件上报。
  - SDK 命令：`time_*`、`rx_timed=`、`rx_stream=`、`rx_stream_stop!`、`bist_loopback=`；`system_info?` 给出 FPGA IP 版本。
  - IP 版本寄存器（`0x54`），自检仿真测试平台，位流构建与 JTAG 加载脚本。
- **删除**
  - 16 KiB 递增起始头、溢出后关闭再打开 RX_EN 的重同步、TX 预填门槛、`usb_framing=` 命令。
  - STATUS0 的 ADC 溢出、DAC 欠流错误位（恒为 0，改由事件上报）。
- **吞吐**：与旧模式相同，详见 [hw-timestamps.md](hw-timestamps.md#11-吞吐对比windowsusb32026-11-07)。

## v2026.11.03：CH32 桥接 1.0.0 与 USB 升级

- CH32 桥接固件 1.0.0：版本号、V5F Bootloader、`.ocfw` 升级包，可用 `och firmware update` 通过 USB 升级。
- 修复：Bootloader 擦写 Flash 时，固件信息查询在 USB 中断中读 Flash 导致控制传输失败；改为从 RAM 缓存应答。
- 加入 GPL-3.0 许可证与第三方许可说明。
- README 增加逐步的 CH32 升级说明。

## v2026.10.29.1

- 加入 FT2232 JTAG 接口的 EEPROM 配置工具。
- 更正 `Merge.bin` 的发布命名。

## v2026.10.29：统一仓库

- 原 OmniCore-SDR-Bridge 工程并入本仓库的 `OmniCore-SDR-Bridge/`，Zynq 与 CH32 固件统一发布。

## 发布前的主要提交（2026-10-26 / 27）

- Vivado / SDK 2018.3 工程初始版本：AD9361 2R2T LVDS、CH32H417 UHSIF 桥、IQ8 双通道模式。
- 提交 BD 的 IP `.xci` 与 `system.bxml`，修复 clone 后 BD 41-967 警告。
- PPS 驯服晶振模式（`clock_ref_source` + 2 × `pps_input_en`）与 CH32 PA4 握手；控制台 UART 改为中断接收。
