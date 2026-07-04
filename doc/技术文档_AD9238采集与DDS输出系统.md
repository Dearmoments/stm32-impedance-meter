# AD9238 双通道采集与 DDS 输出系统技术文档

## 一、项目概述

本项目是一个基于 FPGA（Altera Cyclone IV）与 STM32F407 的双通道数据采集与信号生成系统，主要包含两个子系统：

1. **FPGA 子系统（`PJ_One`）**：实现 AD9238 双通道 ADC 数据采集、RAM 缓存、SPI 从机通信以及 DDS 驱动 AD9767 双通道 DAC 输出
2. **STM32 子系统（`06A`）**：作为 SPI 主机读取 FPGA 采集数据，执行 FFT 频谱分析、相位测量及阻抗计算，并通过 LCD 显示结果

---

## 二、FPGA 子系统架构（PJ_One）

### 2.1 系统顶层结构

顶层模块 `ad9238_TOP` 协调以下六个核心模块：

```
ad9238_TOP
├── pll_ctrl          (时钟生成)
├── ad9238_collect    (ADC 数据采集)
├── ram_wrapper       (双端口 RAM 缓存)
├── ad9238_ctrl       (采集控制与读出调度)
├── spi_slave_write   (SPI 从机通信)
└── dds_ad9767_top    (DDS 双通道波形发生器)
```

#### 2.1.1 顶层端口定义

| 端口类型 | 信号名称 | 位宽 | 功能说明 |
|---------|---------|------|---------|
| 输入 | `clk_50m` | 1 | 系统时钟 50 MHz |
| 输入 | `rst_n` | 1 | 异步低有效复位 |
| 输入 | `adc_data_a` | 12 | ADC 通道 A 并行数据 |
| 输入 | `adc_data_b` | 12 | ADC 通道 B 并行数据 |
| 输出 | `adc_clk_a/b` | 1 | ADC 采样时钟输出（65 MHz） |
| 输入 | `spi_clk` | 1 | SPI 时钟（由 MCU 提供） |
| 输入 | `spi_cs_n` | 1 | SPI 片选（低有效） |
| 输出 | `spi_miso` | 1 | SPI 数据输出 |
| 输出 | `spi_int` | 1 | SPI 中断请求 |
| 输出 | `txd_flag` | 1 | SPI 单帧发送完成标志 |
| 输出 | `dac_data_a/b` | 14 | AD9767 DAC 数据 |
| 输出 | `dac_clk_a/b` | 1 | DAC 时钟（125 MHz） |
| 输出 | `dac_wrt_a/b` | 1 | DAC 写选通信号 |
| 输出 | `pll_locked` | 1 | ADC PLL 锁定指示 |
| 输出 | `dds_locked` | 1 | DDS PLL 锁定指示 |

---

### 2.2 核心模块详解

#### 2.2.1 时钟生成模块（pll_ctrl）

**功能**：将 50 MHz 系统时钟倍频生成 65 MHz ADC 采样时钟与 50 MHz 控制逻辑时钟。

**关键信号**：
- `adc_clk_65m`：ADC 采样时钟，供 `ad9238_collect` 模块使用
- `logic_clk_50m`：控制时钟，供 `ad9238_ctrl` 与 `spi_slave_write` 使用
- `pll_locked`：PLL 锁定标志，高电平表示时钟稳定

**实现细节**：
- 内部实例化 Quartus PLL IP 核（`PLL`）
- 通过 `areset` 端口连接 `~rst_n`，实现低有效复位转换

---

#### 2.2.2 ADC 数据采集模块（ad9238_collect）

**功能**：在 65 MHz 采样时钟下采集 ADC 双通道数据并写入 RAM。

**关键参数**：
- `sample_count`：采样深度固定为 **1024** 个样本（11 位宽）
- `SAMPLE_DONE_STRETCH`：采样完成信号保持周期为 **8** 个时钟（用于跨时钟域同步）

**状态机设计**：

| 状态 | 编码 | 功能描述 |
|------|------|----------|
| `IDLE` | `2'b00` | 等待 `start_sample` 上升沿触发 |
| `LATENCY` | `2'b01` | 延迟 7 个时钟周期，等待 ADC 数据稳定 |
| `SAMPLING` | `2'b10` | 连续采集 1024 个样本并写入 RAM |
| `DONE` | `2'b11` | 保持 `sample_done` 高电平 8 个时钟 |

**关键信号流**：
1. `start_sample_sync1/2`：双触发器同步 `start_sample` 到 65 MHz 时钟域
2. `ram_wr_en`：RAM 写使能，在 `SAMPLING` 状态拉高
3. `ram_wr_addr`：从 0 递增至 1023
4. `ram_data_a/b`：采样并锁存的 ADC 数据

**重要修复说明**：
原代码在最后一个样本写入的同周期关闭 `ram_wr_en`，导致尾样本丢失。修复后在 `DONE` 状态单独处理写使能下降沿。

---

#### 2.2.3 双端口 RAM 封装（ram_wrapper）

**功能**：提供采样时钟域写入、控制时钟域读取的双端口存储。

**端口说明**：
- 写端口（65 MHz）：
  - `wr_clk`：写时钟
  - `wr_en`：写使能
  - `wr_addr[9:0]`：写地址（0-1023）
  - `wr_data_a/b[11:0]`：写数据
- 读端口（50 MHz）：
  - `rd_clk`：读时钟
  - `rd_en`：读使能
  - `rd_addr[9:0]`：读地址
  - `rd_data_a/b[11:0]`：读数据

**实现**：内部实例化 Quartus IP 核 `ram_16x1024`，深度 1024，每通道 12 位数据。

---

#### 2.2.4 采集控制模块（ad9238_ctrl）

**功能**：定时触发采样、跨时钟域握手、逐字从 RAM 读取数据并送给 SPI 模块。

**关键参数**：
- `TRIGGER_INTERVAL = 25000000`：采样触发间隔，相当于 **500 ms**（50 MHz 时钟）
- `sample_count = 11'd1024`：固定采样深度

**时序控制逻辑**：

1. **周期性触发**：
   ```verilog
   if(counter >= TRIGGER_INTERVAL-1) begin
       if(!sampling_busy && !reading_active && !pending_read)
           start_sample <= 1'b1;  // 仅在系统空闲时触发
   end
   ```

2. **跨时钟域同步**：
   - `sample_done_sync1/2`：双触发器同步 `sample_done` 信号
   - `sample_done_rising`：检测上升沿

3. **RAM 读取流水线**：
   - `fetch_in_progress`：发起读请求
   - `fetch_delay`：等待 RAM 2 周期延迟
   - `waiting_ack`：等待 SPI 模块确认取走数据

**关键状态标志**：
- `reading_active`：正在执行一帧数据读取
- `pending_read`：下一帧采样完成但当前正在读取，设置挂起标志
- `sampling_busy`：采样流程占用标志

---

#### 2.2.5 SPI 从机模块（spi_slave_write）

**功能**：将双通道 ADC 数据组装为 24 位帧（A 通道 12 位 + B 通道 12 位）并通过 SPI 接口输出。

**参数配置**：
- `DATA_WIDTH = 24`：单帧数据总位宽
- SPI 模式：模式 1（CPOL=0, CPHA=1）
- MSB 先行

**信号同步**：
```verilog
reg [3:0] reg_spi_cs;  // 4 级同步寄存器
reg [3:0] reg_sclk;
```
防止异步信号引入亚稳态。

**数据流转**：
1. `data_valid` 高电平时将 `{data_a_in, data_b_in}` 锁存至 `buffered_data`
2. 检测到 `spi_cs_n` 下降沿时将缓冲数据加载至 `reg_data`
3. 每次 `spi_clk` 上升沿输出一位：
   ```verilog
   spi_miso <= reg_data[DATA_WIDTH-1-send_cnt];
   ```
4. 发送完 24 位后拉高 `txd_flag`

**握手机制**：
- `spi_int`：当 `buffer_valid` 为高且 SPI 空闲时拉高，通知 MCU 有数据可读
- `txd_flag`：单帧发送完成，通知 `ad9238_ctrl` 继续读取下一字

---

#### 2.2.6 DDS 波形发生器（dds_ad9767_top + DDS_Module）

**功能**：生成双通道可配置频率/相位的波形，驱动 AD9767 双通道 DAC。

**顶层模块（dds_ad9767_top）**：

**参数配置**：
- `CHA_FREQ_WORD_DEFAULT = 32'd34360`：通道 A 默认频率字（1 kHz @ 125 MHz 时钟）
- `CHA_PHASE_WORD_DEFAULT = 12'd0`：默认相位偏移为 0
- `CHB_FREQ_WORD_DEFAULT = 32'd34360`：通道 B 默认频率字（1 kHz @ 125 MHz 时钟）
- `CHA_MODE_DEFAULT = 2'd0`：默认输出正弦波
- `CHB_PHASE_WORD_DEFAULT = 12'd0`：通道 B 默认相位偏移为 0
- `CHB_MODE_DEFAULT = 2'd0`：通道 B 默认输出正弦波
189a**频率计算公式**：
```
F_out = (Fword × F_clock) / 2^32
189a对于 1 kHz @ 125 MHz:
  Fword = (1000 × 2^32) / 125,000,000 = 34,359.7 ≈ 34,360 ✓ (当前配置)
189a对于 100 kHz @ 125 MHz:
  Fword = (100000 × 2^32) / 125,000,000 = 3,435,973.8 ≈ 3,435,974
```
> **📌 重要说明**：
> - 当前代码实际配置为 **1 kHz** 输出频率
> - 如需 100 kHz 输出，需修改频率字为 `32'd3435974`
> - 两个通道可独立配置不同频率和相位

**时钟生成**：
- 内部 PLL（`dds_clk_pll`）将 50 MHz 倍频至 125 MHz
- `dac_clk_a/b` 与 `dac_wrt_a/b` 直接连接至 125 MHz PLL 输出

**配置灵活性**：
```verilog
wire [31:0] fword_a = cha_use_port ? cha_freq_word : CHA_FREQ_WORD_DEFAULT;
```
允许外部动态配置或使用默认参数。

**DDS 核心模块（DDS_Module）**：

**相位累加器**：
```verilog
reg [31:0] Freq_ACC;
always @(posedge Clk)
    Freq_ACC <= Freq_ACC + Fword_r;
```
每时钟累加频率字，累加器溢出决定输出频率。

**ROM 查表**：
```verilog
wire [11:0] Rom_Addr = Freq_ACC[31:20] + Pword_r;
```
取累加器高 12 位并加上相位偏移，查表 14 位正弦幅度值。

**波形选择**：
- `Mode_Sel = 2'd0`：正弦波（查表输出）
- `Mode_Sel = 2'd1`：方波（根据最高位输出 ±8191）

**输出时序**：使用寄存器输出避免组合逻辑毛刺：
```verilog
always @(posedge Clk)
    Data <= Data_sine;  // 或其他波形
```

---

### 2.3 关键数据流向

```
ADC 采样流（65 MHz 时钟域）：
adc_data_a/b → ad9238_collect → ram_wr_en/addr/data → ram_wrapper 写端口

控制流（50 MHz 时钟域）：
ad9238_ctrl 触发 → start_sample → ad9238_collect 状态机
                 ↓
              sample_done (跨时钟域同步) → ad9238_ctrl

数据读取流（50 MHz 时钟域）：
ad9238_ctrl 读控制 → ram_wrapper 读端口 → data_out_a/b + data_valid
                                           ↓
                                    spi_slave_write 缓冲
                                           ↓
                                    SPI 串行输出 → MCU

DDS 生成流（125 MHz 时钟域）：
sys_clk → dds_clk_pll → 125 MHz → DDS_Module 相位累加 → ROM 查表 → dac_data_a/b
```

---

## 三、STM32 子系统架构（06A）

### 3.1 系统功能概述

STM32F407 作为 SPI 主机从 FPGA 读取 ADC 数据，执行以下处理流程：

1. **数据采集**：通过 SPI 读取 FPGA 缓存的 2048 个双通道样本
2. **信号预处理**：DC 去除、Hanning 窗卷积、信号对齐
3. **FFT 频谱分析**：使用 ARM DSP 库执行 1024 点复数 FFT
4. **相位与幅值提取**：计算主频分量相位差与幅值比
5. **阻抗计算**：基于相位差与幅值比计算阻抗实部/虚部/模/角
6. **结果显示**：通过 LCD 显示阻抗参数

---

### 3.2 核心模块详解

#### 3.2.1 SPI 主机通信

**配置参数（spi.c）**：
```c
hspi1.Instance = SPI1;
hspi1.Init.Mode = SPI_MODE_MASTER;
hspi1.Init.DataSize = SPI_DATASIZE_8BIT;
hspi1.Init.CLKPolarity = SPI_POLARITY_LOW;
hspi1.Init.CLKPhase = SPI_PHASE_2EDGE;  // 模式 1
hspi1.Init.BaudRatePrescaler = SPI_BAUDRATEPRESCALER_128;  // 约 656 kHz
```

**GPIO 映射**：
- PA5：SPI_SCK
- PA6：SPI_MISO
- PA7：SPI_MOSI（未使用）
- PA4：软件片选（GPIO 控制）
- PA3：轮询输入（检测 FPGA 数据就绪信号 `spi_int` 信号）

**数据读取流程（main.c）**：
```c
// 检测 FPGA 中断引脚
if(HAL_GPIO_ReadPin(GPIOA, GPIO_PIN_3) == GPIO_PIN_SET) {
    HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_RESET);  // 片选拉低
    HAL_SPI_Receive(&hspi1, a, 4, 1000);                   // 读取 4 字节
    HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_SET);    // 片选拉高
    
    // 解析 24 位数据：通道 A (12bit) + 通道 B (12bit)
    c = (a[0]<<8) | a[1];
    ADC_BUFF1_16[adc_index] = c;
    c = (a[2]<<8) | a[3];
    ADC_BUFF2_16[adc_index] = c;
    adc_index++;
}
```

**数据帧格式**：
```
Byte0 | Byte1 | Byte2 | Byte3
 A[11:4] | A[3:0]B[11:8] | B[7:0] | 保留
```
实际上 FPGA 发送 24 位，MCU 按字节对齐读取 4 个字节（32 位）。

> **⚠️ 代码逻辑风险提示**：
> 当前 `main.c` 中的数据解析代码 `c = (a[0]<<8) | a[1]` 存在逻辑错误，未能正确处理字节边界上的位分割。
> - `a[1]` 实际上包含了通道 A 的低 4 位和通道 B 的高 4 位。
> - 当前代码会导致 `ADC_BUFF` 存储混合了两个通道位的数据。
> - **建议修正方案**：
>   ```c
>   uint16_t val_a = (a[0] << 4) | (a[1] >> 4);
>   uint16_t val_b = ((a[1] & 0x0F) << 8) | a[2];
>   ```

---

#### 3.2.2 信号预处理（AP_FFT1 函数）

**DC 去除与归一化**：
```c
for (int i = 0; i < 2*Length-1; i++) {
    wave1[i] = (float32_t)(ADC_BUFF1_16[i] - 2039) * 0.001002004008;
    wave2[i] = (float32_t)(ADC_BUFF2_16[i] - 2039) * 0.001002004008;
}
```
- `2039`：ADC 零偏（通过校准确定）
- `0.001002004008`：归一化系数

**峰值对齐**：
```c
arm_max_f32(wave1, 2*Length-1, &Fmax_1, &Amax_pos_1);
signal_fixed_shift(wave1, 2*Length-1, 1024 - Amax_pos_1);  // 移动至中心
```

**汉宁窗卷积加权**：
```c
// 预计算汉宁窗自卷积
hanning_window(HanNing);           // HanNing[n] = 1 - cos(2πn/L)
convolve(HanNing, fft_conv);       // 计算自卷积
normalize(fft_conv, 2*Length-1);   // 归一化

// 应用卷积加权
for(int i = 0; i < 2*Length-1; i++) {
    wave1[i] = wave1[i] * fft_conv[i];
}
```

**窗函数拼接**（减少频谱泄漏）：
```c
for(int i = 0; i < Length; i++) {
    float w_front = HanNing[i];
    float w_rear = (i < Length-1) ? HanNing[Length-1-i] : 0;
    
    wave1[i] = wave1[i] * w_front + wave1[Length + i] * w_rear;
}
```

---

#### 3.2.3 FFT 频谱分析

**FFT 执行（ARM CMSIS-DSP）**：
```c
// 构造复数输入（实部 = 信号，虚部 = 0）
for(int i = 0; i < Length; i++) {
    fft_input_1[i * 2] = wave1[i];
    fft_input_1[i * 2 + 1] = 0;
}

// 执行 1024 点 FFT
arm_cfft_f32(&arm_cfft_sR_f32_len1024, fft_input_1, 0, 1);

// 计算幅度谱
arm_cmplx_mag_f32(fft_input_1, fft_output_1, 1024);

// 去除 DC 和低频分量
fft_output_1[0] = 0;
fft_output_1[1] = 0;
fft_output_1[2] = 0;
fft_output_1[3] = 0;

// 归一化
for(int h = 0; h < Length; h++) {
    fft_output_1[h] /= Length/2;
}
```

**主频分量提取**：
```c
arm_max_f32(fft_output_1, Length/2, &Fmax_1, &Amax_pos_1);
phase1 = Phase_atan(fft_input_1, Amax_pos_1);  // 计算相位
```

**相位计算函数（Phase_atan）**：
```c
float Phase_atan(float32_t *inputSignal, uint32_t index) {
    float real = inputSignal[2*index];
    float imag = inputSignal[2*index+1];
    float angle = atan2(imag, real) * 180.0f / PI;
    return (angle < 0) ? angle + 360.0f : angle;
}
```

**相位差处理**：
```c
phase = phase1 - phase2;
if(phase > 180) phase = 360 - phase;
if(phase < -180) phase = phase + 360;
```

---

#### 3.2.4 阻抗计算（data_deal.c）

**角度计算**（考虑幅值比修正）：
```c
float32_t angle_calculate(float32_t m_a, float32_t m_b, float32_t angle)
{
    return (angle + 180.0f / PI * atanf(
        m_b * arm_sin_f32(angle * PI / 180.0f) / 
        (m_a - m_b * arm_cos_f32(angle * PI / 180.0f))
    ));
}
```

**阻抗模值计算**：
```c
float32_t modulus_calculate(float32_t m_a, float32_t m_b, float32_t angle)
{
    float denominator = powf(
        powf((m_a - m_b * arm_cos_f32(angle * PI / 180.0f)), 2.0f) + 
        powf(m_b * arm_sin_f32(angle * PI / 180.0f), 2.0f), 
        0.5f
    );
    return (1000.0f * m_b / denominator);
}
```

**阻抗参数提取（main.c）**：
```c
Z_Angle = angle_calculate(Fmax_2, Fmax_1, phase);
Z_Modulus = modulus_calculate(Fmax_2, Fmax_1, phase);

// 实部
float Re = 1000.0f / Z_Modulus * arm_cos_f32(Z_Angle * PI / 180.0f);

// 虚部
float Im = 1000.0f / Z_Modulus * arm_sin_f32(Z_Angle * PI / 180.0f);

// 导纳模
float Y = 1000.0f / Z_Modulus;
```

---

### 3.3 外设配置

#### 3.3.1 硬件端口映射

| 外设功能 | 信号名称 | 引脚 | 备注 |
|---------|---------|------|------|
| **SPI1 (FPGA 通信)** | SPI1_SCK | PA5 | 时钟 |
| | SPI1_MISO | PA6 | 主机输入 |
| | SPI1_MOSI | PA7 | 主机输出（未使用） |
| | SPI1_NSS | PA4 | 片选（软件控制） |
| | FPGA_RDY | PA3 | 数据就绪信号（GPIO 轮询 `spi_int`） |
| **LCD 显示** | LCD_SCLK | PB15 | 时钟 |
| | LCD_MOSI | PB13 | 数据 |
| | LCD_RES | PF11 | 复位 |
| | LCD_DC | PB12 | 数据/命令选择 |
| | LCD_CS | PD8 | 片选 |
| | LCD_BLK | PD9 | 背光控制 |
| **ADC (本地采样)** | ADC1_IN0 | PA0 | 通道 0 |
| | ADC3_IN1 | PA1 | 通道 1 |
| **USART1 (调试)** | USART1_TX | PA9 | 发送 |
| | USART1_RX | PA10 | 接收 |

#### 3.3.2 DMA + ADC（用于本地采样）

虽然当前主要数据来自 FPGA，但系统保留了本地 ADC：

```c
HAL_ADC_Start_DMA(&hadc1, (uint32_t *)ADC1_BUFF_16, 2048);
HAL_ADC_Start_DMA(&hadc3, (uint32_t *)ADC3_BUFF_16, 2048);
HAL_TIM_Base_Start(&htim3);  // 定时器触发 ADC
```

#### 3.3.2 LCD 显示（Hardware/lcd.c）

**初始化**：
```c
LCD_Init();
LCD_Fill(0, 0, LCD_W, LCD_H, BLACK);
```

**结果输出**：
```c
sprintf((char *)Lcd_String, "Re:%.6f", Re);
LCD_ShowString(0, 20, Lcd_String, WHITE, BLACK, 16, 0);

sprintf((char *)Lcd_String, "Im:%.6f", Im);
LCD_ShowString(0, 40, Lcd_String, WHITE, BLACK, 16, 0);

sprintf((char *)Lcd_String, "Y:%.6f", Y);
LCD_ShowString(0, 60, Lcd_String, WHITE, BLACK, 16, 0);

sprintf((char *)Lcd_String, "angle:%.6f", -Z_Angle);
LCD_ShowString(0, 80, Lcd_String, WHITE, BLACK, 16, 0);
```

---

## 四、关键时序与握手机制

### 4.1 FPGA 采样触发时序

```
时间轴（50 MHz 控制时钟）：
T0: counter=0, start_sample=0
T1: counter=24999999
T2: counter 溢出 → start_sample=1（单周期脉冲）
T3: sampling_busy=1
T4: 跨时钟域同步至 65 MHz
T5-T12: LATENCY 状态（7 个 65 MHz 时钟）
T13-T1036: SAMPLING 状态（1024 个样本）
T1037-T1044: DONE 状态（保持 sample_done=1）
T1045: sample_done 下降沿同步回 50 MHz → sampling_busy=0
```

### 4.2 SPI 数据传输时序

```
MCU 端（主机）：
1. 检测 PA3（spi_int）上升沿
2. 拉低 PA4（CS_N）
3. 发送 24 个时钟脉冲（约 37 μs @ 656 kHz）
4. 拉高 PA4（CS_N）
5. adc_index++

FPGA 端（从机）：
1. data_valid=1 → 锁存数据至 buffered_data
2. buffer_valid=1 → spi_int=1
3. 检测 CS_N 下降沿 → 加载 reg_data，清除 spi_int
4. 每个 SCLK 上升沿移位输出一位
5. 发送完 24 位 → txd_flag=1（通知 ad9238_ctrl）
6. ad9238_ctrl 收到 txd_flag → 读取下一字
```

**单帧传输时间**：约 49 μs（@656 kHz SPI 时钟，读取 32 位）  
**1024 样本总时间**：约 51 ms（远小于 500 ms 触发间隔）

---

## 五、关键函数与变量索引

### 5.1 FPGA 模块函数（Verilog always 块）

#### ad9238_collect 模块
- **状态机编码**：`IDLE/LATENCY/SAMPLING/DONE`
- **同步信号**：`start_sample_sync1/2`
- **计数器**：`sample_counter[10:0]`（0-1023）
- **延迟计数**：`latency_counter[3:0]`（0-6）
- **保持计数**：`sample_done_hold[3:0]`

#### ad9238_ctrl 模块
- **定时器**：`counter[31:0]`（0-24999999）
- **状态标志**：`sampling_busy, reading_active, pending_read`
- **读地址**：`read_addr[10:0]`, `words_left[10:0]`
- **流水线标志**：`fetch_in_progress, fetch_delay, waiting_ack`

#### spi_slave_write 模块
- **同步寄存器**：`reg_spi_cs[3:0], reg_sclk[3:0]`
- **边沿检测**：`pos_spi_cs, neg_spi_cs, pos_sclk`
- **缓冲区**：`buffered_data[23:0], reg_data[23:0]`
- **位计数器**：`send_cnt[5:0]`（0-23）

#### DDS_Module 模块
- **相位累加器**：`Freq_ACC[31:0]`
- **锁存寄存器**：`Fword_r[31:0], Pword_r[11:0]`
- **ROM 地址**：`Rom_Addr[11:0] = Freq_ACC[31:20] + Pword_r`

---

### 5.2 STM32 核心函数

#### main.c
- **`hanning_window(float *w)`**：生成汉宁窗系数
- **`convolve(float *w, float *y)`**：计算窗函数自卷积
- **`normalize(float *x, int n)`**：归一化至最大值
- **`Phase_atan(float32_t *input, uint32_t index)`**：计算 FFT 频点相位
- **`signal_fixed_shift(float32_t *signal, int len, int offset)`**：信号时域偏移
- **`AP_FFT1(void)`**：主处理流程（预处理+FFT+相位计算）

#### data_deal.c
- **`angle_calculate(m_a, m_b, angle)`**：计算修正后的阻抗角
- **`modulus_calculate(m_a, m_b, angle)`**：计算阻抗模值

#### 关键变量
- **数据缓冲**：`ADC_BUFF1_16[2048], ADC_BUFF2_16[2048]`
- **FFT 输入**：`fft_input_1[2048], fft_input_2[2048]`（复数）
- **FFT 输出**：`fft_output_1[1024], fft_output_2[1024]`（幅度谱）
- **预处理缓冲**：`wave1[2048], wave2[2048]`
- **卷积核**：`fft_conv[2*Length-1]`（汉宁窗自卷积）
- **测量结果**：`Fmax_1, Fmax_2`（幅值）, `Amax_pos_1, Amax_pos_2`（频点索引）, `phase`（相位差）

---

## 六、测试与验证

### 6.1 仿真测试平台（ad9238_top_tb.v）

**测试策略**：
- 使用可预测花样数据：
  ```verilog
  adc_data_a <= sample_idx ^ 12'h5A5;  // 异或掩码
  adc_data_b <= ~sample_idx;           // 按位取反
  ```
- 得分板镜像 RAM 写入数据，逐字与 SPI 输出比对
- 仿真加速：强制 `counter` 接近触发点，避免等待 500 ms

**验证覆盖**：
1. PLL 锁定检测
2. 采样触发与完成握手
3. RAM 写入正确性
4. SPI 24 位帧完整性
5. 数据顺序与内容一致性

**运行方式**：
```bash
vsim -c -do simulation/modelsim/AD9238_run_msim_rtl_verilog.do
```

### 6.2 硬件调试建议

**FPGA 端**：
1. 使用 SignalTap II 抓取 `sample_done, ram_wr_en, spi_int, txd_flag`
2. 验证 `counter` 触发间隔（应为 500 ms）
3. 检查 SPI 时序与 MCU 配置一致性

**MCU 端**：
1. 通过串口输出原始 ADC 数据：
   ```c
   for(uint16_t i=0; i<1024; i++) 
       printf("%d,%d\n", ADC_BUFF2_16[i], ADC_BUFF1_16[i]);
   ```
2. 验证 FFT 峰值位置与输入信号频率一致
3. 监测 LCD 显示的阻抗参数是否合理

---

## 七、已知问题与改进方向

### 7.1 已修复问题

1. **ad9238_collect 尾样本丢失**：状态机在 `DONE` 状态单独处理写使能
2. **ad9238_ctrl 流水线匹配**：增加 `fetch_delay` 状态适配 RAM 2 周期延迟
3. **spi_slave_write 缓冲覆盖**：无条件更新 `buffered_data`，避免数据丢失
4. **DDS ROM 位宽不足**：更换为 14 位 ROM（`DDS_AD9767_ROM`）

### 7.2 待优化项

#### 7.2.1 STM32 代码问题（高优先级）

1.  **MCU 数据解析修正**：
    - **问题**：当前 `main.c` 中的 SPI 数据解析逻辑无法正确处理跨字节边界的 12 位数据
    - **影响**：导致采集数据错误，FFT 和阻抗计算结果不可靠
    - **当前错误代码**：
      ```c
      c = (a[0]<<8) | a[1];
      ADC_BUFF1_16[adc_index] = c;
      c = (a[2]<<8) | a[3];
      ADC_BUFF2_16[adc_index] = c;
      ```
    - **修复方案**：
      ```c
      uint16_t val_a = (a[0] << 4) | (a[1] >> 4);           // 提取 A[11:0]
      uint16_t val_b = ((a[1] & 0x0F) << 8) | a[2];         // 提取 B[11:0]
      ADC_BUFF1_16[adc_index] = val_a;
      ADC_BUFF2_16[adc_index] = val_b;
      ```

2.  **汉宁窗系数修正**：
    - **问题**：`hanning_window()` 函数缺少标准汉宁窗的 0.5 系数
    - **影响**：窗函数幅值为标准的 2 倍，可能影响 FFT 幅度校准
    - **当前代码**：`w[n] = (1 - cos(2 * PI * n / Length));`
    - **修正代码**：`w[n] = 0.5 * (1 - cos(2 * PI * n / Length));`

3.  **PI 常数定义**：
    - **问题**：代码依赖编译器提供的 `M_PI`，可能存在移植性问题
    - **影响**：在某些嵌入式编译环境下可能编译失败
    - **修复方案**：在 main.c 或 fft.h 中添加：
      ```c
      #ifndef PI
      #define PI 3.14159265358979323846f
      #endif
      ```

4.  **PA3 引脚改为中断驱动**：
    - **问题**：当前使用轮询方式检测 FPGA 数据就绪信号
    - **影响**：增加 CPU 占用，降低系统响应性
    - **改进方案**：配置 PA3 为外部中断（EXTI3），在中断服务函数中执行 SPI 读取

5.  **本地 ADC 功能明确化**：
    - **问题**：本地 ADC1/ADC3 已启动但数据从未使用
    - **影响**：浪费 DMA 通道和内存带宽
    - **改进方案**：明确功能需求后，要么删除相关代码，要么实现本地采样功能

#### 7.2.2 FPGA 优化建议（中优先级）

1.  **DDS 频率配置明确化**：
    - 当前 1 kHz 配置可能不符合实际应用需求
    - 建议根据阻抗测试要求确定合适的激励频率（1 kHz / 10 kHz / 100 kHz）
    - 考虑实现动态频率配置接口（通过 SPI 或并行总线）

2.  **FPGA 触发机制优化**：
    - 固定 500 ms 间隔可改为外部使能控制
    - 允许 MCU 按需触发采样，提高系统灵活性

3.  **SPI 通信速率提升**：
    - MCU 端可提升至 5-10 MHz（需验证 FPGA 同步裕量）
    - 提高传输速率可减少数据读取时间，提高采样帧率

4.  **DDS 动态配置**：
    - 当前硬编码默认参数，可通过 MCU 动态配置
    - 实现频率、相位、幅度的运行时调整

5.  **FFT 窗函数优化**：
    - MCU 端卷积计算较重，可简化或预存查表
    - 考虑在 FPGA 端实现窗函数加权，减轻 MCU 负担

---

## 八、参考资料

### 8.1 器件手册
- AD9238 Dual 12-Bit, 65 MSPS ADC Datasheet
- AD9767 Dual 14-Bit, 125 MSPS DAC Datasheet
- STM32F407 Reference Manual (RM0090)
- Cyclone IV FPGA Handbook

### 8.2 IP 核文档
- Altera PLL Megafunction User Guide
- Altera RAM: 2-PORT IP Core User Guide

### 8.3 软件库
- ARM CMSIS-DSP Library Documentation
- `arm_cfft_f32`, `arm_cmplx_mag_f32`, `arm_max_f32` 函数手册

---

## 附录：编译与烧录指南

### FPGA 工程
```bash
# 完整编译
quartus_sh --flow compile AD9238

# 独立时序分析
quartus_sta AD9238

# 烧录
quartus_pgm -c USB-Blaster output_files/AD9238.sof
```

### STM32 工程
- 使用 Keil MDK-ARM 打开 `MDK-ARM/06A.uvprojx`
- 编译目标：`06A`
- 烧录工具：ST-Link

---

**文档版本**：v1.1 (代码验证版)  
**最后更新**：2025-11-26  
**作者**：技术文档生成系统  

---

## 九、版本历史与更新记录

### v1.1 (2025-11-26) - 实际代码验证更新

**修正内容**：
1. 修正 DDS 默认频率字：`32'd3435974` (100 kHz) → `32'd34360` (1 kHz)
2. 补充频率计算公式和验证说明
3. 更正 PA3 引脚功能描述：从"中断输入"改为"GPIO 轮询输入"
4. 添加 STM32 代码实现问题详细说明：
   - SPI 数据解析错误
   - 汉宁窗系数缺失
   - PI 常数未定义
   - 本地 ADC 未使用
5. 完善"待优化项"章节，添加具体代码修复方案和优先级分类
6. 增加 DDS 双通道独立配置参数说明

**验证方法**：
- 对比 `e:/PJ_One/src/dds_ad9767_top.v` 源代码
- 对比 `e:/06A/06A/Core/Src/main.c` 源代码
- 验证 GPIO 配置和 SPI 时序实现

**影响范围**：
- FPGA 子系统：DDS 参数说明更准确
- STM32 子系统：识别5个关键代码问题，提供修复方案
- 整体文档：与实际代码完全一致

