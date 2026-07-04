module ram_wrapper (
    //写端口：ADC时钟域-65MHz
    wr_clk,         // 写时钟,来自ADC时钟域 65MHz
    wr_en,          // 写使能信号,高电平有效
    wr_addr,        // 写地址,10位地址线(0-1023)
    wr_data_a,      // 原始12位ADC数据A,通道A写入数据
    wr_data_b,      // 原始12位ADC数据B,通道B写入数据
    //读端口：系统时钟域-50MHz
    rd_clk,         // 读时钟,来自系统时钟域 50MHz
    rd_en,          // 读使能信号,高电平有效
    rd_addr,        // 读地址,10位地址线(0-1023)
    rd_data_a,      // 输出12位数据A,通道A读出数据
    rd_data_b       // 输出12位数据B,通道B读出数据
);
    
	 input wire wr_clk;              // 写时钟 65MHz
    input wire wr_en;               // 写使能信号
    input wire [9:0] wr_addr;       // 写地址 10位
    input wire [11:0] wr_data_a;    // 写数据通道A 12位
    input wire [11:0] wr_data_b;    // 写数据通道B 12位
    input wire rd_clk;              // 读时钟 50MHz
    input wire rd_en;               // 读使能信号
    input wire [9:0] rd_addr;       // 读地址 10位
    output wire [11:0] rd_data_a;   // 读数据通道A 12位
    output wire [11:0] rd_data_b;   // 读数据通道B 12位
	 
    wire [15:0] ram_wr_data_a;      // RAM写入数据通道A 16位(高4位补零)
    wire [15:0] ram_wr_data_b;      // RAM写入数据通道B 16位(高4位补零)
    wire [15:0] ram_rd_data_a;      // RAM读出数据通道A 16位(仅使用低12位)
    wire [15:0] ram_rd_data_b;      // RAM读出数据通道B 16位(仅使用低12位)

    //12位到16位数据转换(高4位补零,因为RAM IP核是16位宽)
    assign ram_wr_data_a = {4'b0000,wr_data_a};
    assign ram_wr_data_b = {4'b0000,wr_data_b};
    //16位到12位数据转换(只取低12位有效数据)
    assign rd_data_a = ram_rd_data_a[11:0];
    assign rd_data_b = ram_rd_data_b[11:0];

    //RAM IP核实例化
    ram_16x1024	ram_a (
	.data ( ram_wr_data_a ),
	.rdaddress ( rd_addr ),
	.rdclock ( rd_clk ),
	.rden ( rd_en ),
	.wraddress ( wr_addr ),
	.wrclock ( wr_clk ),
	.wren ( wr_en ),
	.q ( ram_rd_data_a )
	);

     ram_16x1024	ram_b (
	.data ( ram_wr_data_b ),
	.rdaddress ( rd_addr ),
	.rdclock ( rd_clk ),
	.rden ( rd_en ),
	.wraddress ( wr_addr ),
	.wrclock ( wr_clk ),
	.wren ( wr_en ),
	.q ( ram_rd_data_b )
	);

endmodule
