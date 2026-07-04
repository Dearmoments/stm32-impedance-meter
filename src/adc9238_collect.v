module ad9238_collect (
     adc_clk_65m,      // ADC采样时钟 65MHz
    rst_n,            // 系统复位信号,低电平有效
    // 模拟前端数据输入
    adc_data_a,       // ADC通道A的12位并行数据输入
    adc_data_b,       // ADC通道B的12位并行数据输入
    // 采样控制接口
    start_sample,     // 采样启动信号,高电平触发一次采样
    sample_count,     // 采样深度,表示本次采集的样本数量
    sample_done,      // 采样完成标志,高电平表示采样完成
    // 存储器写口
    ram_wr_en,        // RAM写使能信号,高电平有效
    ram_wr_addr,      // RAM写地址,10位地址线(0-1023)
    ram_data_a,       // 写入RAM的通道A数据,12位
    ram_data_b        // 写入RAM的通道B数据,12位
);

     input wire adc_clk_65m;         // ADC采样时钟 65MHz
    input wire rst_n;               // 系统复位信号,低电平有效
    input wire [11:0] adc_data_a;   // ADC通道A的12位并行数据输入
    input wire [11:0] adc_data_b;   // ADC通道B的12位并行数据输入
    input wire start_sample;        // 采样启动信号,高电平触发一次采样
    // input wire [9:0] sample_count;
    input wire [10:0] sample_count; // 采样深度,11位宽支持最大2048个样本
    output reg sample_done;         // 采样完成标志,高电平表示采样完成
    output reg ram_wr_en;           // RAM写使能信号,高电平有效
    output reg [9:0] ram_wr_addr;   // RAM写地址,10位地址线(0-1023)
    output reg [11:0] ram_data_a;   // 写入RAM的通道A数据,12位
    output reg [11:0] ram_data_b;   // 写入RAM的通道B数据,12位

    // 内部控制信号
    // reg [9:0] sample_counter;
    reg [10:0] sample_counter;          // 采样计数器,记录当前已采集的样本数
    reg sampling_active;                // 采样活动标志,高电平表示正在采样
    // reg start_sample_d1;
    reg start_sample_sync1;             // start_sample信号同步寄存器第一级
    reg start_sample_sync2;             // start_sample信号同步寄存器第二级
    reg [3:0] latency_counter;          // 延迟计数器,用于ADC数据稳定等待
    reg latency_phase;                  // 延迟阶段标志,高电平表示处于延迟阶段
    reg [3:0] sample_done_hold;         // sample_done信号保持计数器,延长脉冲宽度
    localparam SAMPLE_DONE_STRETCH = 4'd8;  // sample_done信号保持时长参数(8个时钟周期)

    // 状态编码
    reg [1:0] state;                    // 状态机当前状态寄存器
    parameter IDLE      = 2'b00;        // 空闲状态,等待采样触发
    parameter LATENCY   = 2'b01;        // 延迟状态,等待ADC数据稳定
    parameter SAMPLING  = 2'b10;        // 采样状态,正在采集并写入RAM
    parameter DONE      = 2'b11;        // 完成状态,采样结束并保持完成信号

    // 将 start_sample 同步到采样时钟域
    always @(posedge adc_clk_65m or negedge rst_n) begin
        if (!rst_n) begin
            start_sample_sync1 <= 1'b0;
            start_sample_sync2 <= 1'b0;
        end else begin
            start_sample_sync1 <= start_sample;
            start_sample_sync2 <= start_sample_sync1;
        end
    end

    wire start_sampling_rising = start_sample_sync1 & ~start_sample_sync2;

    // 修订后的采样状态机（原逻辑最后一个样本同拍关闭 ram_wr_en，导致尾样本丢失，此处延长写入流程）
    always @(posedge adc_clk_65m or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            sampling_active <= 1'b0;
            latency_phase <= 1'b0;
            latency_counter <= 4'd0;
            sample_counter <= 11'd0;
            ram_wr_en <= 1'b0;
            ram_wr_addr <= 10'd0;
            ram_data_a <= 12'd0;
            ram_data_b <= 12'd0;
            sample_done <= 1'b0;
            sample_done_hold <= 4'd0;
        end else begin
            case (state)
                IDLE: begin
                    sample_done <= 1'b0;
                    ram_wr_en <= 1'b0;
                    latency_counter <= 4'd0;
                    sample_counter <= 11'd0;
                    sample_done_hold <= 4'd0;

                    if (start_sampling_rising) begin
                        state <= LATENCY;
                        sampling_active <= 1'b1;
                        latency_phase <= 1'b1;
                    end
                end

                LATENCY: begin
                    ram_wr_en <= 1'b0;
                    latency_counter <= latency_counter + 4'd1;

                    if (latency_counter >= 4'd6) begin
                        state <= SAMPLING;
                        latency_phase <= 1'b0;
                        sample_counter <= 11'd0;
                    end
                end

                SAMPLING: begin
                    ram_wr_en <= 1'b1;
                    ram_wr_addr <= sample_counter[9:0];
                    ram_data_a <= adc_data_a;
                    ram_data_b <= adc_data_b;

                // 原错误代码：采样结束时与写使能同周期拉低，最后一个样本无法写入
                /*
                    if (sample_counter >= (sample_count - 10'd1)) begin
                        state <= DONE;
                        sampling_active <= 1'b0;
                        ram_wr_en <= 1'b0;
                    end
                */
                    if (sample_counter < sample_count - 11'd1)
                        sample_counter <= sample_counter + 11'd1;
                    else begin
                        state <= DONE;
                        sampling_active <= 1'b0;
                        sample_done_hold <= SAMPLE_DONE_STRETCH;
                    end
                end

                DONE: begin
                    ram_wr_en <= 1'b0;
                    if (sample_done_hold != 4'd0) begin
                        sample_done <= 1'b1;
                        sample_done_hold <= sample_done_hold - 4'd1;
                    end else begin
                        sample_done <= 1'b1;
                        state <= IDLE;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
