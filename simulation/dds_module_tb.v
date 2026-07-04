`timescale 1ns/1ps
module dds_module_tb;
    reg clk=0;
    reg rst_n=0;
    reg [1:0] mode=0;
    reg [31:0] fword=32'd3435974;
    reg [11:0] pword=12'd0;
    wire [13:0] data;

    always #4 clk=~clk; // 125MHz

    DDS_Module dut(
        .Clk(clk),
        .Reset_n(rst_n),
        .Mode_Sel(mode),
        .Fword(fword),
        .Pword(pword),
        .Data(data)
    );

    initial begin
        #50 rst_n=1;
        #100000 mode=0;  // stay in sine
        #100000 $stop;
    end
endmodule
