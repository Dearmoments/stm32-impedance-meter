module dds_ad9767_top #(
    parameter [31:0] CHA_FREQ_WORD_DEFAULT = 32'd3435974,  // 通道A的默认频率控制字，精确对应 1 kHz @ 125 MHz DDS时钟
    parameter [11:0] CHA_PHASE_WORD_DEFAULT = 12'd0,       // 通道A的默认相位偏移，0 表示不偏移
    parameter [1:0]  CHA_MODE_DEFAULT      = 2'd0,         // 通道A的默认波形选择，目前 0=正弦，其他值可扩展
    parameter [31:0] CHB_FREQ_WORD_DEFAULT = 32'd3435974,  // 通道B默认频率控制字，对应 1 kHz @ 125 MHz DDS时钟
    parameter [11:0] CHB_PHASE_WORD_DEFAULT = 12'd0,       // 通道B默认相位偏移
    parameter [1:0]  CHB_MODE_DEFAULT      = 2'd0          // 通道B默认波形选择
)(
    input  wire        sys_clk,        // 系统时钟（50MHz），作为 DDS PLL 输入
    input  wire        rst_n,          // 低有效复位
    input  wire        cha_use_port,   // 1 表示通道 A 使用外部频率/相位配置
    input  wire [31:0] cha_freq_word,  // 通道 A 外部频率控制字
    input  wire [11:0] cha_phase_word, // 通道 A 外部相位控制字
    input  wire [1:0]  cha_mode_sel,   // 通道 A 外部波形选择
    input  wire        chb_use_port,   // 1 表示通道 B 使用外部设置
    input  wire [31:0] chb_freq_word,  // 通道 B 外部频率控制字
    input  wire [11:0] chb_phase_word, // 通道 B 外部相位控制字
    input  wire [1:0]  chb_mode_sel,   // 通道 B 外部波形选择
    output wire [13:0] dac_data_a,     // 输出到 AD9767 通道 A 的数据
    output wire        dac_clk_a,      // 通道 A 时钟
    output wire        dac_wrt_a,      // 通道 A 写 strobe
    output wire [13:0] dac_data_b,     // 输出到 AD9767 通道 B 的数据
    output wire        dac_clk_b,      // 通道 B 时钟
    output wire        dac_wrt_b,      // 通道 B 写 strobe
    output wire        dds_clk_locked  // DDS PLL 锁定指示
);

    // PLL 产生 AD9767 所需的 125 MHz 写时钟
    wire clk_125m;
    dds_clk_pll pll_inst (
        .areset(~rst_n),       // 复位取反，按 IP 要求为高有效
        .inclk0(sys_clk),      // 输入系统时钟
        .c0(clk_125m),         // 输出 125 MHz DDS 时钟
        .locked(dds_clk_locked)// PLL 锁定指示输出
    );

    // AD9767 的写时钟与 WR* 信号直接使用 PLL 输出
    assign dac_clk_a = clk_125m;
    assign dac_clk_b = clk_125m;
    assign dac_wrt_a = clk_125m;
    assign dac_wrt_b = clk_125m;

    // 允许在外部没有提供设置时退回默认参数
    wire [31:0] fword_a = cha_use_port ? cha_freq_word  : CHA_FREQ_WORD_DEFAULT;   // 通道 A 实际使用的频率控制字
    wire [11:0] pword_a = cha_use_port ? cha_phase_word : CHA_PHASE_WORD_DEFAULT;  // 通道 A 实际使用的相位控制字
    wire [1:0]  mode_a  = cha_use_port ? cha_mode_sel   : CHA_MODE_DEFAULT;        // 通道 A 实际使用的波形模式

    wire [31:0] fword_b = chb_use_port ? chb_freq_word  : CHB_FREQ_WORD_DEFAULT;   // 通道 B 频率控制字
    wire [11:0] pword_b = chb_use_port ? chb_phase_word : CHB_PHASE_WORD_DEFAULT;  // 通道 B 相位控制字
    wire [1:0]  mode_b  = chb_use_port ? chb_mode_sel   : CHB_MODE_DEFAULT;        // 通道 B 波形模式

    DDS_Module u_dds_a (
        .Clk    (clk_125m),    // DDS 通道 A 工作时钟
        .Reset_n(rst_n),       // 低有效复位
        .Mode_Sel(mode_a),     // 波形选择
        .Fword  (fword_a),     // 频率控制字
        .Pword  (pword_a),     // 相位控制字
        .Data   (dac_data_a)   // 输出到 AD9767 的 14 位数据
    );

    DDS_Module u_dds_b (
        .Clk    (clk_125m),    // DDS 通道 B 工作时钟
        .Reset_n(rst_n),       // 低有效复位
        .Mode_Sel(mode_b),     // 波形选择
        .Fword  (fword_b),     // 频率控制字
        .Pword  (pword_b),     // 相位控制字
        .Data   (dac_data_b)   // 输出到 AD9767 的 14 位数据
    );

endmodule
