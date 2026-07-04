`timescale 1ns/1ps
module dds_ad9767_tb;
    reg sys_clk = 1'b0;          // 50MHz 输入时钟模拟
    reg rst_n   = 1'b0;          // 复位信号

    // 50MHz 时钟
    always #10 sys_clk = ~sys_clk;

    // 外部配置控制
    reg        cha_use_port = 1'b1;
    reg [31:0] cha_freq_word = 32'd3435974;   // 默认约 100kHz
    reg [11:0] cha_phase_word = 12'd0;
    reg [1:0]  cha_mode_sel = 2'd0;

    reg        chb_use_port = 1'b1;
    reg [31:0] chb_freq_word = 32'd3435974;
    reg [11:0] chb_phase_word = 12'd0;
    reg [1:0]  chb_mode_sel = 2'd0;

    wire [13:0] dac_data_a;
    wire        dac_clk_a;
    wire        dac_wrt_a;
    wire [13:0] dac_data_b;
    wire        dac_clk_b;
    wire        dac_wrt_b;
    wire        dds_clk_locked;

    // 被测 DDS 顶层
    dds_ad9767_top uut (
        .sys_clk       (sys_clk),
        .rst_n         (rst_n),
        .cha_use_port  (cha_use_port),
        .cha_freq_word (cha_freq_word),
        .cha_phase_word(cha_phase_word),
        .cha_mode_sel  (cha_mode_sel),
        .chb_use_port  (chb_use_port),
        .chb_freq_word (chb_freq_word),
        .chb_phase_word(chb_phase_word),
        .chb_mode_sel  (chb_mode_sel),
        .dac_data_a    (dac_data_a),
        .dac_clk_a     (dac_clk_a),
        .dac_wrt_a     (dac_wrt_a),
        .dac_data_b    (dac_data_b),
        .dac_clk_b     (dac_clk_b),
        .dac_wrt_b     (dac_wrt_b),
        .dds_clk_locked(dds_clk_locked)
    );

    initial begin
        // 释放复位
        #200 rst_n = 1'b1;
        // 一段时间后改变频率和相位，观察输出
        #200000;
        cha_freq_word = 32'd6871948;   // 约 200kHz
        chb_phase_word = 12'd1024;     // 通道B相位偏移 90°
        #200000;
        cha_mode_sel = 2'd1;           // 切换其它波形（示例）
        #200000;
        $stop;
    end
endmodule