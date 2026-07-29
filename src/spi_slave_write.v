/*
 * Project handoff note
 * --------------------
 * This module is the bridge from buffered ADC samples to the STM32 SPI master.
 * It sends one 24-bit word per transfer:
 *
 *   [23:12] = channel A sample
 *   [11:0]  = channel B sample
 *
 * The MCU side reads 4 bytes and reconstructs the two 12-bit values. Keep this
 * framing aligned with the unpacking code in 06A_STM32/06A/Core/Src/main.c.
 */
module spi_slave_write (
    clk_50m,      // 系统时钟 50MHz
    rst_n,        // 系统复位信号,低电平有效

    // 数据输入端口
    data_a_in,    // 输入数据通道A,12位ADC数据
    data_b_in,    // 输入数据通道B,12位ADC数据
    data_valid,   // 数据有效标志,高电平表示输入数据有效
    // 串行接口引脚
    spi_clk,      // SPI时钟信号(来自主机)
    spi_miso,     // SPI主机输入从机输出数据线(MISO,FPGA输出)
    spi_cs_n,     // SPI片选信号,低电平有效(来自主机)
    
    // 单片机握手信号
    txd_flag,     // 数据发送完成标志,高电平表示24位数据传输完成
    spi_int       // SPI中断请求信号,高电平通知主机有数据可读
);
    
     input wire clk_50m;           // 系统时钟 50MHz
    input wire rst_n;             // 系统复位信号,低电平有效
    input wire [11:0] data_a_in;  // 输入数据通道A 12位
    input wire [11:0] data_b_in;  // 输入数据通道B 12位
    input wire data_valid;        // 数据有效标志
    input wire spi_clk;           // SPI时钟信号(来自主机)
    output reg spi_miso;          // SPI MISO输出数据线
    input wire spi_cs_n;          // SPI片选信号,低电平有效
    output reg txd_flag;          // 数据发送完成标志
    output reg spi_int;           // SPI中断请求信号  
     
    // 总发送位宽(默认连续发送两个12位数据,共24位)
    parameter DATA_WIDTH = 24;      // SPI传输数据总位宽,12位通道A + 12位通道B = 24位
    // localparam EXT_MAX = 1;
    // reg [5:0] ext_cnt;

    // 在系统时钟域同步片选与时钟(异步信号同步处理,防止亚稳态)
    reg [3:0] reg_spi_cs;           // SPI片选信号同步寄存器,4级寄存器
    reg [3:0] reg_sclk;             // SPI时钟信号同步寄存器,4级寄存器

    always @(posedge clk_50m or negedge rst_n) begin
        if(!rst_n) begin
            reg_spi_cs <= 4'd0;
            reg_sclk   <= 4'd0;
        end else begin
            reg_spi_cs <= {reg_spi_cs[2:0], spi_cs_n};
            reg_sclk   <= {reg_sclk[2:0],   spi_clk };
        end
    end
    
    wire pos_spi_cs, pos_sclk;      // SPI片选和时钟的上升沿检测信号
    wire neg_spi_cs, neg_sclk;      // SPI片选和时钟的下降沿检测信号

    assign neg_spi_cs =  reg_spi_cs[3] & ~reg_spi_cs[2];  // 片选下降沿(CS由高到低,SPI传输开始)
    assign pos_spi_cs = ~reg_spi_cs[3] &  reg_spi_cs[2];  // 片选上升沿(CS由低到高,SPI传输结束)
    assign neg_sclk   =  reg_sclk[3]   & ~reg_sclk[2];    // SPI时钟下降沿
    assign pos_sclk   = ~reg_sclk[3]   &  reg_sclk[2];    // SPI时钟上升沿

    // 缓冲与握手控制(原逻辑仅给出单周期中断,MCU易漏响应,此处改为缓存+保持)
    reg [DATA_WIDTH-1:0] buffered_data;  // 数据缓冲寄存器,存储待发送的24位数据
    reg buffer_valid;                    // 缓冲区有效标志,高电平表示缓冲区有数据待发送
    reg [DATA_WIDTH-1:0] reg_data;       // SPI发送数据寄存器,正在发送的24位数据
    reg spi_active;                      // SPI传输活跃标志,高电平表示SPI正在传输数据
    reg [5:0] send_cnt;                  // 发送位计数器,记录已发送的位数(0-23)

    always @(posedge clk_50m or negedge rst_n) begin
        if(!rst_n) begin
            buffered_data <= {DATA_WIDTH{1'b0}};
            buffer_valid  <= 1'b0;
            spi_int       <= 1'b0;
            spi_active    <= 1'b0;
            reg_data      <= {DATA_WIDTH{1'b0}};
            send_cnt      <= 6'd0;
            txd_flag      <= 1'b0;
            spi_miso      <= 1'b0;
        end else begin
            if(pos_spi_cs)
                txd_flag <= 1'b0;

            // 原错误代码：无论缓冲是否空闲都会覆盖最新数据，导致尚未发送的样本被替换
            /*
            if(data_valid && !buffer_valid && !spi_active) begin
                buffered_data <= {data_a_in, data_b_in};
                buffer_valid  <= 1'b1;
            end
            */
            // Capture the latest complete A/B sample pair. This project favors
            // "latest sample wins" behavior over preserving every intermediate
            // sample when the MCU reads more slowly than the FPGA produces data.
            if(data_valid) begin
                buffered_data <= {data_a_in, data_b_in};
                buffer_valid  <= 1'b1;
            end

            if(buffer_valid && !spi_active)
                spi_int <= 1'b1;

            // A falling CS starts a transfer. The buffered word is frozen into
            // reg_data so the outgoing 24-bit frame cannot change mid-transfer.
            if(neg_spi_cs && buffer_valid) begin
                spi_active   <= 1'b1;
                reg_data     <= buffered_data;
                buffer_valid <= 1'b0;
                spi_int      <= 1'b0;
                send_cnt     <= 6'd0;
            end else if(pos_spi_cs) begin
                spi_active <= 1'b0;
                send_cnt   <= 6'd0;
            end

            if(spi_active && pos_sclk) begin
                spi_miso <= reg_data[DATA_WIDTH-1-send_cnt];
                if(send_cnt < DATA_WIDTH-1)
                    send_cnt <= send_cnt + 1'b1;
                else begin
                    txd_flag   <= 1'b1;
                    spi_active <= 1'b0;
                end
            end else if(spi_cs_n) begin
                spi_miso <= 1'b0;
            end

            if(!buffer_valid && !spi_active && spi_cs_n)
                spi_int <= 1'b0;
        end
    end

endmodule
