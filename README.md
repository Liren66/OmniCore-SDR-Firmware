# OmniCore-SDR-Firmware

**English** · [简体中文](README.zh-CN.md)

Board firmware and flashing tools for OmniCore SDR. OmniCore SDR is a USB 3.0 software-defined radio built on AD9361 + Zynq-7020 + CH32H417, with 2 receive and 2 transmit channels at up to 61.44 MS/s (and **1R1T overclock up to 122.88 MS/s** on `CH32H417_IP 1.3 / 0x01030003+`). This repository contains:

- **Zynq-7020 + AD9361**: PL logic (Vivado) and PS bare-metal software (Xilinx SDK, no-OS + FSBL). The part is `xc7z020clg400-2`; the tools are **Vivado / SDK 2018.3**.
- **CH32H417 USB 3.0 bridge**: dual-core RISC-V (V3F + V5F) firmware that connects to the Zynq over UHSIF, built with **MounRiver Studio 2 / RISC-V Embedded GCC15**.
- **FT2232 JTAG configuration tool**: Windows EEPROM programmer, FTDI .NET library, and EEPROM image; see the [tool notes](FIDI_EEPROM_Download_Tool/README.md).

The host driver, command-line tool, and C API are in [OmniCore-SDR-Host](https://github.com/Liren66/OmniCore-SDR-Host) (OCH).

![OmniCore SDR system block diagram](docs/images/system-architecture.svg)

Modules, clocks, and interfaces are described in [docs/architecture.md](docs/architecture.md).

> The documents under `docs/` and the tool notes are currently in Chinese.

## Features

| Area | Details |
|---|---|
| RF | AD9361 2R2T (chip LO range 70 MHz – 6 GHz), sample rate up to 61.44 MS/s (1R1T overclock up to **122.88 MS/s** with FIR bypassed & wideband BBF); external RX/TX LO (J11/J10), programmable FIR (off by default since `v2026.12.02`), RX DC/IQ tracking correction |
| Frequency hopping | Hardware PL fastlock engine `OC_HOP_ENGINE_AXI` v1.1 (`0x43C40000`) stepping 70 MHz – 6 GHz on sample-exact boundaries: up to 10,000 hops/s in dual-direction FDD (`100–100,000 µs`), up to 20,000 hops/s in single-direction RX/TX (`50–100,000 µs`), with glitch-free live timing hot-switching (disabled during >61.44 MS/s overclock) |
| Data transfer | USB 3.0; every 16 KiB block has a 16-byte header (sequence number, valid sample count, 64-bit timestamp) and holds a whole number of samples; 12-bit or **all-mode IQ8** (`1R/1T/2R/2T/1T1R/2R1T/2T1R/2T2R`, single-channel FIFOs deepened to `4096×96`) |
| Throughput | **All IQ8 modes at 61.44 MS/s** (`1R/1T/2R/2T/1T1R/2R1T/2T1R/2T2R`, 0 errors); **122.88 MS/s 1R1T overclock**: 1R/1T 12-bit (`367.7 MB/s`), 1R/1T 8-bit (`245.1 MB/s`), 1T1R 8-bit full duplex (`245.19 + 245.19 = 490.38 MB/s`, 0 errors); 1T2R 58.5 MS/s, 2T1R 58 MS/s; 2T2R 12-bit 44 MS/s (the UHSIF bus tops out at ~533 MB/s) |
| Time and sync | 64-bit sample counter; time set from external PPS (J6) or internal PPS; timed RX and timed TX bursts; exact count of samples lost on overflow; timestamped TX done / late / underflow events |
| Multi-board sync | Without an external reference, daisy chain: REF_OUT (J13) outputs this board's 40 MHz divided by four (10 MHz) to the next board's J3, and the master's TRIG (J9) fans out to every board's AD9361_SYNC (J1). A shared 10 MHz + PPS for all boards also works. Lock checks, AD9361 multi-chip sync, and common time load; see [Multi-board sync](docs/multi-board-sync.md) |
| Reference clock | On-board 40 MHz VCTCXO; can lock to an external 10 MHz on J3 through the ADF4002, or be disciplined to PPS by the CH32 in closed loop |
| Firmware update | The CH32 bridge firmware has a bootloader and updates over USB with `och firmware update`; the Zynq boots `BOOT.bin` from SD card or QSPI |
| Board | RGB status LED, temperature-controlled fan, Zynq temperature, RSSI, digital interface self-test |

## Current release

**[v2026.12.25](https://github.com/Liren66/OmniCore-SDR-Firmware/releases/tag/v2026.12.25)**: Updates both the FPGA bitstream (`CH32H417_IP` 1.3 **`0x01030003`**) and Zynq no-OS application (**`SDK_CMD_1.4_20261225_OC122_IQ8ALL`**) inside `BOOT.bin`; CH32 bridge firmware (**1.0.1**) is unchanged. Pair with **[OmniCore Host 1.1.0](https://github.com/Liren66/OmniCore-SDR-Host/releases/tag/v1.1.0)** to use all-mode IQ8 and 122.88 MS/s 1R1T overclock (otherwise backward compatible with OCH 0.6.0+):
- **All-mode USB 3.0 8-bit IQ (`iq8_all_modes=1`)**: single-channel FIFOs upgraded (`ch417_std_adc_single` `24×16384 → 96×4096`, `ch417_std_dac_single` `96×4096 → 24×16384`), supporting `8184` samples/block on `1R`/`1T`/`1T1R`/`2R1T`/`2T1R` in addition to `4092` frames/block on `2R`/`2T`/`2T2R`.
- **AD9361 122.88 MS/s 1R1T Overclock (`overclock_122m=1`)**: automatic `MODE_1x1` switch in LVDS DDR (`DATA_CLK = 2×Fs = 245.76 MHz`, `RX_FRAME_PULSE_MODE = 1` / `0x010 = 0xC8`, FIR bypassed, wideband BBF overrides, `0x3F6 = 0x03`, restored to `0x00` on exit).
- **Vivado 2018.3 timing & utilization (`build_hop/`)**: **`WNS = +0.089 ns`, `TNS = 0.000 ns`**, **`WHS = +0.020 ns`, `THS = 0.000 ns`**, **`WPWS = +0.264 ns`**, 0 failing endpoints, 0 DRC errors; LUT `18,991 / 53,200` (35.70%), FF `33,532 / 106,400` (31.52%), BRAM `109 / 140` (77.86%), DSP `28 / 220` (12.73%).
- **Verification**: Vivado `xsim` sections A–M **`TB RESULT: PASS`**; live hardware `live_verify_all` **PASS (0 failures)** across 6 SC8 loopbacks + 80/100/122.88 MS/s (`ch1` & `ch2`) + exact 40 MHz internal PPS spacing (`80,000,000` / `100,000,000` / `122,880,000`) + regression to `2T2R 30.72 MS/s`; `och bench` (5 s × 16 modes) **16/16 PASS (0 OVF / 0 UDF / 0 ERR)**; `hw_timestamp_test` (30.72 / 61.44 MS/s) **PASS (0 failures)**; live MATLAB R2025a MEX **PASS**.

Previous release: **[v2026.12.07](https://github.com/Liren66/OmniCore-SDR-Firmware/releases/tag/v2026.12.07)** (`CH32H417_IP` 1.3 `0x01030002` rev16 `round12to8`, `WNS = +0.037 ns`, `WHS = +0.029 ns`, eliminating the `-45 dBFS` 8-bit RX DC spike).

| Component | Version | OmniCore Host required |
|---|---|---|
| Zynq `BOOT.bin` | v2026.12.25 (`CH32H417_IP` 1.3 `0x01030003` + `OC_SYNC_AXI` 1.0 + `OC_HOP_ENGINE_AXI` 1.1; `SDK_CMD_1.4_20261225_OC122_IQ8ALL`) | **0.6.0 or later**; hardware hopping needs **0.9.0+**; UHSIF training needs **1.0.1+**; zero-bias 8-bit IQ needs **1.0.3+**; **all-mode IQ8 & 122.88 MS/s 1R1T overclock need 1.1.0+** |
| CH32 bridge | 1.0.1 | USB update needs 0.5.0 or later; reading USB-C current on every query needs 0.7.1 |

If you need the old behavior (OCH 0.5.x), use v2026.11.03. Past releases and their matching versions are in the [changelog](docs/changelog.md).

## Documentation

| Document | Contents |
|---|---|
| [docs/architecture.md](docs/architecture.md) | System block diagram, data path, clocks, UHSIF bandwidth, AXI addresses, interrupts, key pins |
| [docs/hw-timestamps.md](docs/hw-timestamps.md) | Time base, frame format, timed RX/TX, registers, multi-device sync, measurements and throughput comparison |
| [docs/multi-board-sync.md](docs/multi-board-sync.md) | Multi-board sync: wiring, OC_SYNC_AXI, SDK commands, sync sequence, and limits |
| [docs/sdk-commands.md](docs/sdk-commands.md) | Current SDK commands, transaction envelope, async events, typical flows |
| [docs/build.md](docs/build.md) | Simulation, IP packaging, bitstream, SDK, BOOT.bin, JTAG load, ILA debugging, release checklist |
| [docs/changelog.md](docs/changelog.md) | Version history and firmware / host compatibility table |
| [OmniCore-SDR-Bridge/README.md](OmniCore-SDR-Bridge/README.md) | CH32 bridge firmware: USB endpoints, flash layout, bootloader, update protocol |
| [COMMAND_PROTOCOL_V1.txt](OmniCore-SDR-Firmware.sdk/COMMAND_PROTOCOL_V1.txt) | History of SDK command protocol extensions (including removed mechanisms) |
| [FIDI_EEPROM_Download_Tool/README.md](FIDI_EEPROM_Download_Tool/README.md) | FT2232 JTAG interface EEPROM configuration |

## Quick start

1. Download the assets of one release from [Releases](https://github.com/Liren66/OmniCore-SDR-Firmware/releases) and check them against `SHA256SUMS.txt`.
2. Put `BOOT.bin` in the root of the SD card's boot partition (or write it to QSPI flash) and power on.
3. Install [OmniCore Host](https://github.com/Liren66/OmniCore-SDR-Host/releases) 0.6.0 or later, connect the USB 3.0 port, and run:

   ```bash
   och find
   och info
   ```

   If `och info` opens the device, the Zynq firmware and host versions match.
4. Run `och firmware info` to check the CH32 bridge firmware; if it is older than the current release, update it as described below.

## Downloads and flashing

| File | Target | Contents and use |
|---|---|---|
| `BOOT.bin` | Zynq-7020 | FSBL + FPGA bitstream + no-OS application (framed transfer since v2026.11.07; needs OmniCore Host 0.6.0+). For SD boot, put it in the root of the boot partition and keep the name `BOOT.bin`; for on-board flash boot, write it with the Xilinx SDK flash programming flow. |
| `Merge.bin` | CH32H417 | Full CH32 image: V3F stage-0 (`0x0`), V5F application (`0x20000`, header at `0x3FF00`), V5F bootloader (`0x40000`), gaps filled with `0xFF`. Flash it with a WCH-Link at start address `0x08000000` for a first install or a bootloader update. |
| `OmniCore-Bridge-<version>.ocfw` | CH32H417 | USB update package for the V5F application only (64-byte header + image, with CRC). If the device already has firmware 1.0.0 or later, run `och firmware update OmniCore-Bridge-<version>.ocfw` (OmniCore Host 0.5.0+). |
| `FIDI_EEPROM_Download_Tool.zip` | FT2232 JTAG interface | Windows EEPROM configuration tool and its files; unzip and follow the [tool notes](FIDI_EEPROM_Download_Tool/README.md). |
| `SHA256SUMS.txt` | Checksums | SHA-256 of the firmware images, update package, and tool archive, to confirm the downloads are intact. |

Each image is for its own chip; they are not interchangeable. Update with images from the same release.
On Windows, compare with the checksum file using `Get-FileHash .\BOOT.bin, .\Merge.bin, .\*.ocfw, .\FIDI_EEPROM_Download_Tool.zip -Algorithm SHA256`.
CH32 firmware older than 1.0.0 has no bootloader; flash `Merge.bin` once with a WCH-Link, after which USB updates work.

For debugging you can skip SD/flash and load the bitstream and program into RAM over JTAG; it is gone after power-off. See [Build and debug](docs/build.md#8-jtag-加载到-ram不写-flash).

### Updating the CH32 bridge firmware

**Step 1: check the firmware on the device.** Install [OmniCore Host](https://github.com/Liren66/OmniCore-SDR-Host/releases) 0.5.0 or later,
close any other software using the SDR, and run:

```bash
och firmware info
```

| Output | Meaning | Next |
|---|---|---|
| `Mode: application`, `Bootloader: 1.0.0` or later | Bootloader present | Go straight to step 3 |
| `Mode: legacy`, or `Bootloader: none` | Old firmware, or only a MounRiver debug image was flashed | Do step 2 first (once only) |
| `Mode: bootloader` | Device is waiting in the bootloader (for example, a previous update was interrupted) | Go straight to step 3 |

**Step 2 (once only): flash `Merge.bin` with a WCH-Link.**

1. Connect the WCH-Link SWDIO/SWCLK to CH32 PB9/PB8. These pins are also the USB2 D-/D+ of the Type-C port,
   so you need a cable or test points that bring D+/D- out to the WCH-Link.
2. In the MounRiver Studio 2 download tool or WCH-LinkUtility, choose chip CH32H417, file `Merge.bin`,
   start address `0x08000000`, then download and verify. When building from source you can also run `make flash` in `OmniCore-SDR-Bridge/`.
3. Three seconds after the bridge firmware starts, it hands these pins to USB2 and the WCH-Link can no longer connect. With firmware 1.0.0 or later,
   run `och firmware enter` first to put the device in the bootloader (which uses USB3 and leaves SWD free), then download;
   with older firmware, start the download within 3 seconds of power-on.
4. After the download, restore the normal USB connection and run `och firmware info`; it should show `Bootloader: 1.0.0`.

**Step 3: update over USB.** Download `OmniCore-Bridge-<version>.ocfw` from the release and run:

```bash
och firmware update OmniCore-Bridge-<version>.ocfw
```

It shows Entering bootloader, Erasing, Writing, Verifying, and Restarting, and after about 5 seconds reports
`Bridge firmware <version> installed.`. Do not unplug, power off, or close the window during the update.
With several devices connected, add `--serial <serial>` (serials are shown by `och find`); `och firmware check FILE.ocfw` validates a file offline first.

**Interruptions and recovery.**

- Power lost, cable pulled, or program closed mid-update: reconnect and run `och firmware update` again; the device waits in the bootloader.
- Device is in the bootloader and you don't want to update: run `och firmware boot` to return to the existing application.
- While the device is in the bootloader, `och info` and the streaming commands tell you to use `och firmware` first; this is expected.
- The Windows driver and Linux udev rules need no changes: the bootloader uses the same USB IDs as the application.

The USB device ID is `1a86:5537`: EP1 IN/OUT carries IQ data, EP2 IN/OUT carries the USART1 control channel,
and EP3 IN outputs diagnostics. The bridge firmware, bootloader, and USB update protocol are described in the [Bridge README](OmniCore-SDR-Bridge/README.md).

## Board connectors

| Connector | Use |
|---|---|
| USB 3.0 Type-C | Data and control (CH32H417, `1a86:5537`) |
| J3 | External 10 MHz reference input (ADF4002 disciplines the on-board 40 MHz) |
| J6 | External PPS input (silkscreen says `10M_EXT`; the net is actually `PPS_EXT`) |
| J10 / J11 | TX / RX external LO input (frequency is 2 × RF) |
| JTAG (FT2232) | Zynq debug and download; the FT2232 EEPROM configuration tool is in `FIDI_EEPROM_Download_Tool/` |
| SD card / QSPI | Zynq boot image `BOOT.bin` |

## Layout

```text
OmniCore-SDR-Firmware.xpr          Vivado project
OmniCore-SDR-Firmware.srcs/        block design (system.bd), top-level wrapper, constraints (constrain.xdc)
ip_repo/adi/                       ADI hdl_2018_r2 IP (axi_ad9361, etc.)
ip_repo/user/CH32H417_IP/ip_repo/
  CH32H417_IP_1.0/                 In-house CH32H417_IP 1.3 (UHSIF framed transfer, time base)
    src/                           Framing state machine, time base, async FIFO, clock-domain handshake, FIFO Generator sub-IP
    hdl/                           IP top level and AXI-Lite registers
    drivers/                       SDK driver (copied when the BSP is generated)
    sim/                           Self-checking simulation (run_sim.sh, Vivado xsim)
    scripts/                       IP repackaging (package_ip.tcl)
  BOARD_CTRL_AXI_1.0/              RGB LED and fan PWM
scripts/
  build_time_base_bitstream.tcl    Upgrade IP in the BD, generate bitstream, export hdf and reports
  jtag_run.tcl                     Load bitstream and ELF into RAM over JTAG (no flash write)
docs/                              Architecture, timestamps, commands, build, and changelog
OmniCore-SDR-Firmware.sdk/
  system_wrapper_hw_platform_0/    Hardware platform (hdf, bitstream, ps7_init)
  OmniCore-SDR-no-OS/              AD9361 driver, SDK commands (src/console_commands/), and bootimage/
  OmniCore-SDR-FSBL/               FSBL
  *_bsp/                           Two BSPs
  COMMAND_PROTOCOL_V1.txt          History of SDK command protocol extensions
OmniCore-SDR-Bridge/
  UHSIF_DEVICE.wvsln               MounRiver Studio 2 solution (V3F, V5F; for debugging)
  Makefile                         Command-line build of the three images plus Merge.bin and .ocfw (for releases)
  V3F/                             V3F core: stage-0, chooses whether V5F boots the application or the bootloader
  V5F/                             V5F core application
  Boot/                            V5F bootloader (USB update)
  Common/                          Shared code (USB stack, ocfw update protocol), linker scripts, libUHSIF.a
  SRC/                             CH32H417 peripheral library, core, and startup files
  tools/ocfw_pack.py               Builds the .ocfw update package and Merge.bin
FIDI_EEPROM_Download_Tool/         FT2232 JTAG EEPROM configuration program, FTDI library, and image
```

## Building

The full procedure (simulation, IP packaging, ILA debugging, and release checklist) is in [docs/build.md](docs/build.md). In short:

### Zynq: BOOT.bin

1. **Bitstream**: open `OmniCore-SDR-Firmware.xpr` in Vivado 2018.3 and run Generate Bitstream, or from the command line run
   `vivado -mode batch -source scripts/build_time_base_bitstream.tcl -tclargs <output dir>`.
   The IP repositories are `$PPRDIR/ip_repo/adi` and `$PPRDIR/ip_repo/user`; block design generated products are not in the repository and are regenerated at build time.
2. **SDK**: export the new bitstream and hdf to `OmniCore-SDR-Firmware.sdk`, start the SDK with that folder as the workspace,
   import the two BSPs, FSBL, and no-OS (four projects) with File → Import → Existing Projects, and build. If you only changed SDK code, skip step 1.
3. **Package**: `OmniCore-SDR-no-OS/bootimage/output.bif` packs the FSBL, `system_wrapper.bit`, and the no-OS application in that order.
   The BIF uses absolute paths; update them if you cloned elsewhere. Use Create Boot Image in the SDK, or run this in a terminal with the Xilinx tools on the path:

```text
bootgen -image OmniCore-SDR-Firmware.sdk/OmniCore-SDR-no-OS/bootimage/output.bif -arch zynq -o BOOT.bin -w on
```

An image built from the SDK GUI is usually at `OmniCore-SDR-Firmware.sdk/OmniCore-SDR-no-OS/bootimage/BOOT.bin`.
When packaging and releasing, check the three input files that image used so you don't pick up a stale copy from the SDK workspace root.

### CH32H417: Merge.bin and .ocfw

Release images are built from the command line (needs MounRiver Studio 2 and Python 3 installed). In Git Bash, run:

```bash
cd OmniCore-SDR-Bridge && make
```

This produces `Merge.bin`, `OmniCore-Bridge-<version>.ocfw`, and the ELF/BIN of the three cores under `build/`. The version number is in
`Common/fw_version.h`; the build number comes from `git describe`. `make flash` flashes `Merge.bin` with a WCH-Link.

For day-to-day debugging you can still open `UHSIF_DEVICE.wvsln` in MounRiver Studio 2 (two projects, V3F and V5F; the `mate` path must point to your local checkout).
The `V5F/obj/Merge.Bin` that MRS produces has no bootloader or application header; it is for debugging only and is not a release file.
Stage-0 boots an already programmed application as usual, so debug downloads still work.

## Version control and releases

The former OmniCore-SDR-Bridge project now lives in `OmniCore-SDR-Bridge/` in this repository as an ordinary source folder.
It has no separate Git metadata and is not a submodule; the Bridge history was not merged into the Firmware Git history. The Zynq and CH32 firmware are released together from this repository.

`.runs`, `.cache`, `.ip_user_files`, block design generated products, SDK `.metadata`, `Debug/`,
the Bridge `obj/`, `build/`, `.mrs/`, the IP simulation folder `sim/xsim_work/`, and the local `dist/` release folder are all ignored.
`system_wrapper_hw_platform_0/system_wrapper.bit` is a packaging input and stays in the repository.

Prebuilt `BOOT.bin`, `Merge.bin`, `OmniCore-Bridge-<version>.ocfw`, `FIDI_EEPROM_Download_Tool.zip`, and `SHA256SUMS.txt` are distributed as GitHub release assets.
A release tag (`vYYYY.MM.DD`) marks one source version for everything; the release notes record where the images came from, the host version required, and what was verified.

The FT2232 tool is checked into Git as existing binaries and supporting files; this repository does not yet include its application source.

## License

Original code and documentation in this project that the copyright holders can license themselves, and that are not marked otherwise, are released under
**GNU General Public License v3.0 only (SPDX: `GPL-3.0-only`)**.
See [LICENSE](LICENSE) for the full text.

Third-party code, libraries, tools, and files derived from them keep their original copyright notices and license terms. This project's GPL-3.0 notice
does not replace those terms and grants no rights to third-party material beyond its original license. See the
[third-party notices](THIRD_PARTY_NOTICES.md) for the details.

Some third-party components carry restrictions on which chips they may be used with, and the FT2232 tool comes without application source. So adding GPL-3.0
does not mean the whole repository and all prebuilt assets are licensed under GPL-3.0, or that GPL compatibility of the combined firmware has been confirmed.

## Third-party code

- `ip_repo/adi/` comes from [ADI hdl](https://github.com/analogdevicesinc/hdl) `hdl_2018_r2` and follows its original license.
- The AD9361 driver in the application (`ad9361*.c/h` and others) is modified from ADI no-OS `2018_R2` and keeps and follows its original copyright notices.
- Parts of `OmniCore-SDR-Bridge/SRC/` and `Common/`, and `libUHSIF.a`, come from the WCH CH32H417 EVT examples and, per their notice, may only be used with microcontrollers made by WCH.
