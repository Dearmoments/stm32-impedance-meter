`timescale 1ns/1ps

// ==============================================================================
// ad9238_top_tb
// ------------------------------------------------------------------------------
// 1) 以 50 MHz 系统时钟驱动 ad9238_TOP，内部自动产生 65 MHz 采样时钟
// 2) ADC 输入使用可预测的花样数据，方便与 SPI 输出做一一比对
// 3) 通过简单 SPI 主机读取 24bit 帧（A/B 通道各 12bit），并用得分板校验
// ==============================================================================
module ad9238_top_tb;
    // ---------------------------------------------
    // 可调参数，集中管理便于阅读
    // ---------------------------------------------
    localparam integer CLK50_PERIOD_NS      = 20;    // 50 MHz
    localparam integer SPI_HALF_PERIOD_NS   = 200;   // SPI=2.5 MHz
    localparam integer SPI_FRAME_BITS       = 24;    // 24bit = 2×12bit
    localparam integer NUM_SAMPLES_TO_CHECK = 10;   // 每轮验证样本数
    localparam integer SCOREBOARD_DEPTH     = 8192;  // 得分板深度

    // ---------------------------------------------
    // 50MHz 系统时钟 & 复位
    // ---------------------------------------------
    reg clk_50m = 1'b0;
    always #(CLK50_PERIOD_NS/2) clk_50m = ~clk_50m;

    reg rst_n = 1'b0;
    initial begin
        rst_n = 1'b0;
        repeat (20) @(posedge clk_50m);
        rst_n = 1'b1;
    end

    // ---------------------------------------------
    // DUT 连接接口
    // ---------------------------------------------
    reg [11:0] adc_data_a = 12'd0;
    reg [11:0] adc_data_b = 12'd0;

    reg spi_clk  = 1'b0;
    reg spi_cs_n = 1'b1;
    wire spi_miso;

    wire pll_locked;
    wire spi_int;
    wire txd_flag;
    wire [13:0] dac_data_a;
    wire [13:0] dac_data_b;
    wire dac_clk_a, dac_clk_b, dac_wrt_a, dac_wrt_b;
    wire dds_locked;

    ad9238_TOP dut (
        .clk_50m   (clk_50m),
        .rst_n     (rst_n),
        .adc_data_a(adc_data_a),
        .adc_data_b(adc_data_b),
        .spi_clk   (spi_clk),
        .spi_cs_n  (spi_cs_n),
        .spi_miso  (spi_miso),
        .pll_locked(pll_locked),
        .spi_int   (spi_int),
        .txd_flag  (txd_flag),
        .dac_data_a(dac_data_a),
        .dac_clk_a (dac_clk_a),
        .dac_wrt_a (dac_wrt_a),
        .dac_data_b(dac_data_b),
        .dac_clk_b (dac_clk_b),
        .dac_wrt_b (dac_wrt_b),
        .dds_locked(dds_locked)
    );

    // 采样时钟直接复用 DUT 内部 PLL 输出，保证与真实硬件一致
    wire adc_clk_65m = dut.adc_clk_65m;

    // ---------------------------------------------
    // ADC 输入激励：使用可计算花样，便于后续做期望值
    // ---------------------------------------------
    reg [11:0] sample_idx;
    always @(posedge adc_clk_65m or negedge rst_n) begin
        if(!rst_n) begin
            sample_idx <= 12'd0;
            adc_data_a <= 12'd0;
            adc_data_b <= 12'hFFF;
        end else begin
            sample_idx <= sample_idx + 12'd1;
            adc_data_a <= sample_idx ^ 12'h5A5; // 简单花样：异或固定掩码
            adc_data_b <= ~sample_idx;          // B 通道取反，易识别
        end
    end

    // ---------------------------------------------
    // 得分板：镜像 RAM 写入的数据，供 SPI 输出比对
    // ---------------------------------------------
    reg [11:0] expected_a [0:SCOREBOARD_DEPTH-1];
    reg [11:0] expected_b [0:SCOREBOARD_DEPTH-1];
    integer wr_ptr;
    integer rd_ptr;
    integer error_count;

    initial begin
        wr_ptr = 0;
        rd_ptr = 0;
        error_count = 0;
    end

    // 通过层次引用拉取采集模块写 RAM 的握手信号
    always @(posedge adc_clk_65m or negedge rst_n) begin
        if(!rst_n) begin
            wr_ptr <= 0;
        end else if(dut.u_ad9238_collect.ram_wr_en) begin
            expected_a[wr_ptr] <= adc_data_a;
            expected_b[wr_ptr] <= adc_data_b;
            if(wr_ptr == SCOREBOARD_DEPTH-1)
                wr_ptr <= 0;
            else
                wr_ptr <= wr_ptr + 1;
        end
    end

    task automatic fetch_expected(output reg [11:0] exp_a,
                                  output reg [11:0] exp_b);
        begin
            exp_a = expected_a[rd_ptr];
            exp_b = expected_b[rd_ptr];
            if(rd_ptr == SCOREBOARD_DEPTH-1)
                rd_ptr = 0;
            else
                rd_ptr = rd_ptr + 1;
        end
    endtask

    // ---------------------------------------------
    // SPI 小工具：等待数据、按 24bit 帧读取
    // ---------------------------------------------
    task automatic wait_spi_ready;
        integer timeout;
        begin
            timeout = 0;
            while(spi_int !== 1'b1) begin
                @(posedge clk_50m);
                timeout = timeout + 1;
                if(timeout > 200000)
                    $fatal(1, "[TB] SPI ready timeout after %0d cycles", timeout);
            end
        end
    endtask

    task automatic spi_read_word(output reg [SPI_FRAME_BITS-1:0] payload);
        integer bit_idx;
        reg [SPI_FRAME_BITS-1:0] shift;
        begin
            spi_clk  <= 1'b0;
            spi_cs_n <= 1'b0;
            repeat (4) @(posedge clk_50m); // 留一点准备时间
            shift = {SPI_FRAME_BITS{1'b0}};

            for(bit_idx = 0; bit_idx < SPI_FRAME_BITS; bit_idx = bit_idx + 1) begin
                #(SPI_HALF_PERIOD_NS);      // 上升沿
                spi_clk <= 1'b1;
                #(SPI_HALF_PERIOD_NS/4);    // 左移并采样
                shift = {shift[SPI_FRAME_BITS-2:0], spi_miso};
                #(SPI_HALF_PERIOD_NS - SPI_HALF_PERIOD_NS/4);
                spi_clk <= 1'b0;            // 下降沿
            end

            #(SPI_HALF_PERIOD_NS);
            spi_cs_n <= 1'b1;
            #(SPI_HALF_PERIOD_NS);
            payload = shift;
        end
    endtask

    task automatic consume_and_check;
        integer i;
        reg [SPI_FRAME_BITS-1:0] word;
        reg [11:0] exp_a, exp_b;
        begin
            for(i = 0; i < NUM_SAMPLES_TO_CHECK; i = i + 1) begin
                wait_spi_ready();
                spi_read_word(word);
                fetch_expected(exp_a, exp_b);

                if(word[23:12] !== exp_a || word[11:0] !== exp_b) begin
                    error_count = error_count + 1;
                    $display("[%0t] MISMATCH: expect A=%0h B=%0h, got %0h",
                             $time, exp_a, exp_b, word);
                end
            end
        end
    endtask

    // ---------------------------------------------
    // 主流程：等待 PLL 锁定 -> 加速触发 -> 消耗数据 -> 输出结论
    // ---------------------------------------------
    initial begin
        wait(rst_n);
        wait(pll_locked && dds_locked);
        $display("[%0t] PLL locked, start stimulus", $time);

        // ============================================================
        // 仿真加速：强制计数器接近触发点，避免等待500ms
        // 原TRIGGER_INTERVAL=25000000，这里直接跳到接近触发值
        // ============================================================
        force dut.u_ad9238_ctrl.counter = 32'd24999000;
        $display("[%0t] Force counter to accelerate first trigger", $time);
        #100; // 等待几个时钟周期让触发发生
        release dut.u_ad9238_ctrl.counter;

        consume_and_check();

        if(error_count == 0)
            $display("[%0t] TB PASS: %0d samples captured and verified.",
                     $time, NUM_SAMPLES_TO_CHECK);
        else
            $display("[%0t] TB FAIL: %0d mismatches detected.",
                     $time, error_count);

        #(10_000);
        $finish;
    end

endmodule
