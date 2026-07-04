module pll_ctrl (
    clk_50m,       // 输入时钟 50MHz,系统参考时钟
    rst_n,         // 系统复位信号,低电平有效

    adc_clk_65m,   // 输出时钟 65MHz,用于ADC采样时钟
    logic_clk_50m, // 输出时钟 50MHz,用于逻辑控制时钟
    pll_locked     // PLL锁定指示,高电平表示PLL已锁定并输出稳定时钟
);
    
	 input wire clk_50m;        // 输入参考时钟 50MHz
    input wire rst_n;          // 系统复位信号,低电平有效

    output wire adc_clk_65m;   // ADC采样时钟 65MHz
    output wire logic_clk_50m; // 逻辑控制时钟 50MHz
    output wire pll_locked;    // PLL锁定标志
	 
    PLL	PLL_inst (
	.areset ( ~rst_n ),
	.inclk0 ( clk_50m ),
	.c0 ( adc_clk_65m ),
	.c1 ( logic_clk_50m ),
	.locked ( pll_locked )
	);


endmodule
