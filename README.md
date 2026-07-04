# STM32 FPGA Impedance Meter

最后更新：2026-07-04 15:55:57 +08:00

基于 STM32F407 与 FPGA 的双通道阻抗测量和信号采集原型。系统使用 FPGA 完成 AD9238 双通道高速采样、RAM 缓存、SPI 数据输出和 AD9767 DDS 波形生成，STM32 侧读取采样数据并执行 FFT、相位测量和阻抗计算。

## Key Features

- FPGA 侧：AD9238 双通道 ADC 采集、双端口 RAM、SPI 从机发送和 AD9767 双通道 DDS 输出。
- STM32 侧：SPI 主机读取 FPGA 数据，执行 1024 点 FFT、相位计算、阻抗模值/角度计算并通过 LCD 显示。
- 工程文档：包含系统架构、时序、关键模块、引脚分配、问题记录和优化建议。
- 联调目标：验证“信号生成 -> 双通道采集 -> SPI 回读 -> 频域分析 -> 阻抗结果显示”完整链路。

## Tech Stack

| Subsystem | Technologies |
|---|---|
| FPGA | Verilog, Quartus, Altera Cyclone IV, AD9238, AD9767, PLL, RAM IP |
| MCU | STM32F407, C, STM32 HAL, CMSIS-DSP, Keil MDK |
| Communication | SPI master/slave, GPIO ready/interrupt signal |
| Signal processing | 1024-point FFT, phase calculation, impedance modulus/angle calculation |

## Repository Layout

```text
.
├── src/             # FPGA Verilog source
├── ip/              # Quartus IP configuration retained for project reconstruction
├── 06A_STM32/       # STM32 firmware project
├── doc/             # Technical documentation
├── AD9238.qpf       # Quartus project file
└── AD9238.qsf       # Quartus settings file
```

## Getting Started

### FPGA Project

1. Open `AD9238.qpf` in Quartus.
2. Review top-level module `src/ad9238_TOP.v`.
3. Re-generate or verify PLL/RAM IP if Quartus reports missing generated files.
4. Compile and program the FPGA board.

### STM32 Project

1. Open the STM32 project under `06A_STM32/06A` with Keil MDK.
2. Confirm SPI pins and GPIO ready signal match the FPGA board wiring.
3. Build and flash the firmware.
4. Use LCD output and serial/debug logs to validate sampling and impedance calculation.

## Architecture

```text
DDS output via AD9767
    -> analog measurement target
    -> AD9238 dual-channel sampling
    -> FPGA RAM buffering
    -> SPI frame output
    -> STM32F407 SPI receive
    -> CMSIS-DSP FFT / phase / impedance
    -> LCD display
```

## Documentation

Start with `doc/技术文档_AD9238采集与DDS输出系统.md`. It documents the FPGA top-level structure, SPI frame behavior, STM32 processing flow, pin mapping, known issues and optimization direction.

## Public Release Notes

This repository excludes Quartus databases, ModelSim waveforms, Keil build outputs, generated binaries and local IDE/cache files. It keeps source files, project configuration and documentation needed to understand and rebuild the prototype.

## Verification Notes

- Source snapshot cleaned for GitHub publication.
- Full functional validation requires the FPGA board, STM32 board, AD9238/AD9767 analog front end and matching toolchains.

