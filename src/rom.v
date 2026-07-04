
module dds_1khz(
    input clk,                  // FPGA 时钟输入 (50 MHz)
    input reset,                // 复位信号,高电平有效
    output reg [15:0] dac_data  // 输出给 D/A 转换器的数据 16位
);

    // 参数
    localparam FREQ_OUT = 1000;      // 输出频率 1 kHz
    localparam FREQ_CLK = 50000000;  // 时钟频率 50 MHz
    localparam N = 32;               // 相位累加器位宽 32位
    localparam ROM_SIZE = 1024;      // ROM 大小 1024个地址
    localparam ROM_WIDTH = 10;       // ROM 数据位宽 10位

    // 计算 FWORD (频率控制字)
localparam FWORD = (FREQ_OUT * (64'd1 << N)) / FREQ_CLK;

    reg [N-1:0] phase_accumulator = 0;  // 相位累加器 32位
    reg [9:0] rom_addr = 0;             // ROM 地址 10位

    wire [9:0] rom_data;  // 从 ROM 中读取的数据 10位(修正:原来错误地定义为16位)
 rom	rom_inst (
	.address ( rom_addr ),
	.clock ( clk ),
	.q ( rom_data )
	);

    // 从 ROM 中加载正弦波数据,并传递到 DAC
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            phase_accumulator <= 0;
            rom_addr <= 0;
        end else begin
            // 更新相位累加器
            phase_accumulator <= phase_accumulator + FWORD;
            // 通过相位累加器的高位生成 ROM 地址 (取bit[31:22]作为10位地址)
            rom_addr <= phase_accumulator[N-1:N-10];
        end
    end

    // 输出 DAC 数据 (将10位ROM数据扩展到16位)
    always @(posedge clk) begin
        dac_data <= {rom_data, 6'b0};  // 10位数据左移6位,扩展到16位
    end

endmodule
