module ad9238_ctrl (
    clk_50m,          // 系统时钟 50MHz
    rst_n,            // 系统复位信号,低电平有效
    // 采集侧完成指示
    sample_done,      // 采样完成标志,来自采集模块
    // 触发采集信号
    start_sample,     // 采样启动信号,输出到采集模块
    sample_count,     // 采样深度,指定每次采集的样本数量
    // 存储器读口数据
    ram_data_a,       // 从RAM读出的通道A数据,12位
    ram_data_b,       // 从RAM读出的通道B数据,12位
    // 存储器读控制
    ram_rd_en,        // RAM读使能信号,高电平有效
    ram_rd_addr,      // RAM读地址,10位地址线(0-1023)
    // SPI 完成一帧的握手信号
    spi_word_done,    // SPI完成一个字(24位)传输的标志

    // 输出给串行接口的数据
    data_out_a,       // 输出到SPI的通道A数据,12位
    data_out_b,       // 输出到SPI的通道B数据,12位
    data_valid        // 数据有效标志,高电平表示data_out有效
);

    input wire clk_50m;            // 系统时钟 50MHz
    input wire rst_n;              // 系统复位信号,低电平有效
    input wire sample_done;        // 采样完成标志
    output reg start_sample;       // 采样启动信号
    output wire [10:0] sample_count;   // 采样深度,固定为1024
    input wire [11:0] ram_data_a;      // 从RAM读出的通道A数据
    input wire [11:0] ram_data_b;      // 从RAM读出的通道B数据
    output reg ram_rd_en;              // RAM读使能信号
    output reg [9:0] ram_rd_addr;      // RAM读地址
    input wire spi_word_done;          // SPI完成一个字传输的标志
    output reg [11:0] data_out_a;      // 输出到SPI的通道A数据
    output reg [11:0] data_out_b;      // 输出到SPI的通道B数据
    output reg data_valid;             // 数据有效标志

    reg sampling_busy;      // 采样触发占用标志,高电平表示采样正在进行
    reg pending_read;       // 等待触发读取的挂起标志,高电平表示有待处理的读请求
    reg reading_active;     // 当前是否正在读取RAM,高电平表示读取流程活跃
    reg [31:0] counter;     // 采样触发间隔计数器,32位计数器
    parameter TRIGGER_INTERVAL = 25000000;  // 采样触发间隔参数,单位为时钟周期(25000000个50MHz时钟=500ms)
                                             // 注意: 该值必须大于SPI传输时间(1024字×24μs≈24.6ms)以避免数据丢失

    reg sample_done_sync1, sample_done_sync2;    // sample_done跨时钟域同步寄存器(从65MHz到50MHz)
    reg [10:0] read_addr;                        // 下一次读取的RAM地址,11位宽
    reg [10:0] words_left;                       // 尚未输出的样本数,剩余待发送的字数
    reg fetch_in_progress;                       // 正在等待RAM输出数据的标志,高电平表示已发起读取等待数据
    reg fetch_delay;                             // RAM读取延迟周期,用于匹配2级流水线RAM的时序
    reg waiting_ack;                             // 等待SPI确认已取走当前数据的标志,高电平表示等待SPI握手

    // sample_done 同步到系统时钟域
    always @(posedge clk_50m or negedge rst_n) begin
        if(!rst_n) begin
            sample_done_sync1 <= 1'b0;
            sample_done_sync2 <= 1'b0;
        end else begin
            sample_done_sync1 <= sample_done;
            sample_done_sync2 <= sample_done_sync1;
        end
    end

    wire sample_done_rising = sample_done_sync1 & ~sample_done_sync2;

    // 固定采样深度
    assign sample_count = 11'd1024;

    // 修复：计数与触发合并处理，仅在读取流程空闲时发起采样
    always @(posedge clk_50m or negedge rst_n) begin
        if(!rst_n) begin
            counter <= 32'd0;
            start_sample <= 1'b0;
            sampling_busy <= 1'b0;
        end else begin
            start_sample <= 1'b0;

            if(counter >= TRIGGER_INTERVAL-1) begin
                counter <= 32'd0;
                if(!sampling_busy && !reading_active && !pending_read) begin
                    start_sample <= 1'b1;
                    sampling_busy <= 1'b1;
                end
            end else begin
                counter <= counter + 32'd1;
            end

            if(sample_done_rising)
                sampling_busy <= 1'b0;
        end
    end

    // 修订后的存储器读控制：支持挂起新帧、按 SPI 请求逐字输出
    // 修复: 增加fetch_delay状态，匹配2级流水线RAM的2周期延迟
    always @(posedge clk_50m or negedge rst_n) begin
        if (!rst_n) begin
            ram_rd_en <= 1'b0;
            ram_rd_addr <= 10'b0;
            data_out_a <= 12'b0;
            data_out_b <= 12'b0;
            data_valid <= 1'b0;
            reading_active <= 1'b0;
            pending_read <= 1'b0;
            read_addr <= 11'd0;
            words_left <= 11'd0;
            fetch_in_progress <= 1'b0;
            fetch_delay <= 1'b0;
            waiting_ack <= 1'b0;
        end else begin
            data_valid <= 1'b0;
            ram_rd_en <= 1'b0;

            if(sample_done_rising) begin
                if(reading_active || fetch_in_progress || fetch_delay || waiting_ack)
                    pending_read <= 1'b1;
                else begin
                    reading_active <= 1'b1;
                    pending_read <= 1'b0;
                    read_addr <= 11'd0;
                    words_left <= sample_count;
                end
            end

            if(!reading_active && pending_read) begin
                reading_active <= 1'b1;
                pending_read <= 1'b0;
                read_addr <= 11'd0;
                words_left <= sample_count;
            end

            if(reading_active) begin
                if(!fetch_in_progress && !fetch_delay && !waiting_ack && words_left != 11'd0) begin
                    ram_rd_en <= 1'b1;
                    ram_rd_addr <= read_addr[9:0];
                    fetch_in_progress <= 1'b1;
                    read_addr <= read_addr + 11'd1;
                end

                if(fetch_in_progress) begin
                    fetch_in_progress <= 1'b0;
                    fetch_delay <= 1'b1;  // 进入延迟状态，等待RAM数据准备
                end else if(fetch_delay) begin
                    fetch_delay <= 1'b0;
                    data_out_a <= ram_data_a;  // 延迟1周期后采样，匹配RAM 2周期延迟
                    data_out_b <= ram_data_b;
                    data_valid <= 1'b1;
                    waiting_ack <= 1'b1;
                    if(words_left != 11'd0)
                        words_left <= words_left - 11'd1;
                end else if(waiting_ack && spi_word_done) begin
                    waiting_ack <= 1'b0;
                    if(words_left == 11'd0)
                        reading_active <= 1'b0;
                end
            end
        end
    end

endmodule
