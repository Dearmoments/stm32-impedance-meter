module DDS_Module(
    input  wire        Clk,        // DDS 工作时钟
    input  wire        Reset_n,    // 低有效复位
    input  wire [1:0]  Mode_Sel,   // 波形选择：0-正弦 波，其它模式可扩展
    input  wire [31:0] Fword,      // 频率控制字，决定相位累加步进
    input  wire [11:0] Pword,      // 相位控制字，用于相位偏移
    output reg  [13:0] Data        // 输出到 DAC 的 14 位数据
);

    // 同步锁存外部频率/相位控制字，避免跨时钟毛刺
    reg [31:0] Fword_r;
    always @(posedge Clk or negedge Reset_n) begin
        if (!Reset_n)
            Fword_r <= 32'd0;
        else
            Fword_r <= Fword;
    end

    reg [11:0] Pword_r;
    always @(posedge Clk or negedge Reset_n) begin
        if (!Reset_n)
            Pword_r <= 12'd0;
        else
            Pword_r <= Pword;
    end

    // 32 位相位累加器，根据频率控制字不断进位
    reg [31:0] Freq_ACC;
    always @(posedge Clk or negedge Reset_n) begin
        if (!Reset_n)
            Freq_ACC <= 32'd0;
        else
            Freq_ACC <= Freq_ACC + Fword_r;
    end

    // 取累加器高位并加上相位字，作为 ROM 地址
    wire [11:0] Rom_Addr = Freq_ACC[31:20] + Pword_r;

    wire [13:0] Data_sine;

    // 原来的 ROM 只有 10 位输出，会导致 DAC 高位悬空
    /*
    rom rom_inst0 (
        .address(Rom_Addr),
        .clock  (Clk),
        .q      (Data_sine)
    );
    */

    // 使用 14 位的 DDS_AD9767_ROM，查表数据来自 sine_wave.mif
    DDS_AD9767_ROM rom_inst0 (
        .address(Rom_Addr),
        .clock  (Clk),
        .q      (Data_sine)
    );

    // Waveform select: sine (mode0) or square wave (mode1)
    // 使用时序逻辑避免组合逻辑毛刺，确保DAC输出稳定
    always @(posedge Clk or negedge Reset_n) begin
        if (!Reset_n)
            Data <= 14'd0;
        else begin
            case (Mode_Sel)
                2'd0: Data <= Data_sine;                                   // 正弦波
                2'd1: Data <= Freq_ACC[31] ? 14'sd8191 : -14'sd8192;      // 方波: ±最大幅值
                default: Data <= Data_sine;
            endcase
        end
    end

endmodule
