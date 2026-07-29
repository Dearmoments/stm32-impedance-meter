/*
 * Project handoff note
 * --------------------
 * This is the FPGA top-level for the impedance-measurement project.
 * Read it as a wiring map rather than an algorithm module:
 *
 *   AD9238 -> ad9238_collect -> ram_wrapper -> ad9238_ctrl -> spi_slave_write
 *                                      |
 *                                      +-> MCU reads samples over SPI
 *
 * DDS output is independent from the sample-read path and is instantiated at
 * the bottom of this file through dds_ad9767_top.
 *
 * Important: the PLL instance below is currently commented out in this source.
 * Before treating this file as a build-clean top level, check the clock wiring
 * in Quartus and confirm adc_clk_65m / logic_clk_50m are driven as intended.
 */
module ad9238_TOP (
    input  wire        clk_50m,        // 系统输入时钟 50MHz
    input  wire        rst_n,          // 系统复位，低电平有效

    // ADC 并行数据输入
    input  wire [11:0] adc_data_a,   // ADC 通道 A 的 12 位数据
    input  wire [11:0] adc_data_b,   // ADC 通道 B 的 12 位数据
    output wire  adc_clk_a,
    output wire  adc_clk_b,
    // SPI 从机接口
    input  wire        spi_clk,      // SPI 时钟（来自主机）
    input  wire        spi_cs_n,     // SPI 片选，低有效
    output wire        spi_miso,     // SPI 数据输出（主机输入）

    // 状态输出
    output wire        pll_locked,   // ADC 采样 PLL 锁定指示
    output wire        spi_int,      // SPI 中断请求
    output wire        txd_flag,     // SPI 数据发送完成标志

    // DDS → AD9767 DAC 接口
    output wire [13:0] dac_data_a,   // 输出到 AD9767 通道 A 的数据
    output wire        dac_clk_a,    // 通道 A 时钟
    output wire        dac_wrt_a,    // 通道 A 写 strobe
    output wire [13:0] dac_data_b,   // 输出到 AD9767 通道 B 的数据
    output wire        dac_clk_b,    // 通道 B 时钟
    output wire        dac_wrt_b,    // 通道 B 写 strobe
    output wire        dds_locked    // DDS PLL 锁定指示
);

    // 内部工作时钟：65 MHz 采样时钟 + 50 MHz 控制时钟
    wire adc_clk_65m;      // 65 MHz 采样时钟
    wire logic_clk_50m;    // 50 MHz 控制时钟
    assign adc_clk_a = adc_clk_65m;
    assign adc_clk_b = adc_clk_65m;
    // 采样控制信号
    wire        start_sample;   // 采样启动
    wire [10:0] sample_count;   // 每帧采样点数
    wire        sample_done;    // 采样完成握手

    // RAM 写口（采样时钟域）
    wire        ram_wr_en;      // 写使能
    wire [9:0]  ram_wr_addr;    // 写地址
    wire [11:0] ram_wr_data_a;  // 写入通道 A 数据
    wire [11:0] ram_wr_data_b;  // 写入通道 B 数据

    // RAM 读口（系统时钟域）
    wire        ram_rd_en;      // 读使能
    wire [9:0]  ram_rd_addr;    // 读地址
    wire [11:0] ram_rd_data_a;  // 读出通道 A 数据
    wire [11:0] ram_rd_data_b;  // 读出通道 B 数据

    // SPI 发送数据
    wire [11:0] data_out_a;     // SPI 即将发送的通道 A 数据
    wire [11:0] data_out_b;     // SPI 即将发送的通道 B 数据
    wire        data_valid;     // SPI 数据有效指示

    // 1. 锁相环：生成 ADC 采样时钟与逻辑时钟
    // 接手时优先核对这一段：采样、RAM 写入和 SPI 读出都依赖下面两个时钟。
   // pll_ctrl u_pll_ctrl (
     //   .clk_50m      (clk_50m),       // 输入系统时钟
     //   .rst_n        (rst_n),         // 复位
        //.adc_clk_65m  (adc_clk_65m),   // 输出 65MHz 采样时钟
     //   .logic_clk_50m(logic_clk_50m), // 输出 50MHz 控制时钟
     //   .pll_locked   (pll_locked)     // PLL 锁定指示
   // );
assign clk_65m = 1'b0;
    // 2. ADC 数据采集并写入 RAM
    ad9238_collect u_ad9238_collect (
        .adc_clk_65m    (adc_clk_65m),   // 采样时钟
        .rst_n       (rst_n),         // 复位
        .adc_data_a  (adc_data_a),    // ADC 通道 A 数据
        .adc_data_b  (adc_data_b),    // ADC 通道 B 数据
        .start_sample(start_sample),  // 采样启动
        .sample_count(sample_count),  // 采样点数
        .sample_done (sample_done),   // 采样完成握手
        .ram_wr_en   (ram_wr_en),     // RAM 写使能
        .ram_wr_addr (ram_wr_addr),   // RAM 写地址
        .ram_data_a  (ram_wr_data_a), // 写入通道 A 数据
        .ram_data_b  (ram_wr_data_b)  // 写入通道 B 数据
    );

    // 3. 双端口 RAM：采样写入，系统读取
    ram_wrapper u_ram_wrapper (
        .wr_clk   (adc_clk_65m),   // 写时钟
        .wr_en    (ram_wr_en),     // 写使能
        .wr_addr  (ram_wr_addr),   // 写地址
        .wr_data_a(ram_wr_data_a), // 写入通道 A 数据
        .wr_data_b(ram_wr_data_b), // 写入通道 B 数据
        .rd_clk   (logic_clk_50m), // 读时钟
        .rd_en    (ram_rd_en),     // 读使能
        .rd_addr  (ram_rd_addr),   // 读地址
        .rd_data_a(ram_rd_data_a), // 读出通道 A 数据
        .rd_data_b(ram_rd_data_b)  // 读出通道 B 数据
    );

    // 4. RAM 读取与 SPI 数据整理
    ad9238_ctrl u_ad9238_ctrl (
        .clk_50m      (logic_clk_50m), // 控制逻辑时钟
        .rst_n        (rst_n),         // 复位
        .sample_done  (sample_done),   // 采样完成握手
        .start_sample (start_sample),  // 采样启动
        .sample_count (sample_count),  // 采样点数
        .ram_data_a   (ram_rd_data_a), // RAM 读出通道 A 数据
        .ram_data_b   (ram_rd_data_b), // RAM 读出通道 B 数据
        .ram_rd_en    (ram_rd_en),     // RAM 读使能
        .ram_rd_addr  (ram_rd_addr),   // RAM 读地址
        .spi_word_done(txd_flag),      // SPI 一字发送完成反馈
        .data_out_a   (data_out_a),    // 发送给 SPI 的通道 A 数据
        .data_out_b   (data_out_b),    // 发送给 SPI 的通道 B 数据
        .data_valid   (data_valid)     // 数据有效指示
    );

    // 5. SPI 从机：把 RAM 数据送给外部 MCU
    spi_slave_write u_spi_slave_write (
        .clk_50m   (logic_clk_50m), // SPI 模块时钟
        .rst_n     (rst_n),         // 复位
        .data_a_in (data_out_a),    // 输入通道 A 数据
        .data_b_in (data_out_b),    // 输入通道 B 数据
        .data_valid(data_valid),    // 数据有效指示
        .spi_clk   (spi_clk),       // 外部 SPI 时钟
        .spi_miso  (spi_miso),      // SPI 主机输入/FPGA 输出
        .spi_cs_n  (spi_cs_n),      // SPI 片选
        .txd_flag  (txd_flag),      // 发送完成反馈
        .spi_int   (spi_int)        // 中断请求
    );

    // 6. DDS → AD9767：产生双通道波形输出
    dds_ad9767_top u_dds (
        .sys_clk       (clk_50m),    // 系统时钟作为 DDS PLL 输入
        .rst_n         (rst_n),      // 复位
        .cha_use_port  (1'b0),       // 使用内部默认设置
        .cha_freq_word (32'd0),      // 频率占位（未使用）
        .cha_phase_word(12'd0),      // 相位占位（未使用）
        .cha_mode_sel  (2'd0),       // 波形占位（默认正弦）
        .chb_use_port  (1'b0),       // 使用内部默认设置
        .chb_freq_word (32'd0),      // 频率占位（未使用）
        .chb_phase_word(12'd0),      // 相位占位（未使用）
        .chb_mode_sel  (2'd0),       // 波形占位（默认正弦）
        .dac_data_a    (dac_data_a), // 输出到 AD9767 通道 A 数据
        .dac_clk_a     (dac_clk_a),  // 通道 A 时钟
        .dac_wrt_a     (dac_wrt_a),  // 通道 A 写 strobe
        .dac_data_b    (dac_data_b), // 输出到 AD9767 通道 B 数据
        .dac_clk_b     (dac_clk_b),  // 通道 B 时钟
        .dac_wrt_b     (dac_wrt_b),  // 通道 B 写 strobe
        .dds_clk_locked(dds_locked)  // DDS PLL 锁定指示
    );

endmodule
