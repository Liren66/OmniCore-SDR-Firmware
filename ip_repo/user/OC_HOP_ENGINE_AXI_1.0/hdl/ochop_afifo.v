`timescale 1ns / 1ps
`default_nettype none

// Small Gray-coded asynchronous FIFO (first-word-fall-through).
module ochop_afifo #(
    parameter integer W  = 28,
    parameter integer AW = 4
) (
    input  wire         wclk,
    input  wire         wrstn,
    input  wire         wen,
    input  wire [W-1:0] wdata,
    output wire         full,
    input  wire         rclk,
    input  wire         rrstn,
    input  wire         ren,
    output wire [W-1:0] rdata,
    output wire         empty
);
    localparam integer DEPTH = 1 << AW;
    (* ram_style = "distributed" *) reg [W-1:0] mem [0:DEPTH-1];

    reg [AW:0] wb, wg, rg;
    (* MAX_FANOUT = 16 *) reg [AW:0] rb;
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [AW:0] rg_w1, rg_w2;
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [AW:0] wg_r1, wg_r2;

    wire [AW:0] wb_n = wb + ((wen && !full) ? {{AW{1'b0}}, 1'b1} : {(AW+1){1'b0}});
    wire [AW:0] wg_n = wb_n ^ (wb_n >> 1);
    assign full = (wg == {~rg_w2[AW:AW-1], rg_w2[AW-2:0]});

    always @(posedge wclk or negedge wrstn) begin
        if (!wrstn) begin
            wb <= {(AW+1){1'b0}};
            wg <= {(AW+1){1'b0}};
            rg_w1 <= {(AW+1){1'b0}};
            rg_w2 <= {(AW+1){1'b0}};
        end else begin
            rg_w1 <= rg;
            rg_w2 <= rg_w1;
            if (wen && !full)
                mem[wb[AW-1:0]] <= wdata;
            wb <= wb_n;
            wg <= wg_n;
        end
    end

    wire [AW:0] rb_n = rb + ((ren && !empty) ? {{AW{1'b0}}, 1'b1} : {(AW+1){1'b0}});
    wire [AW:0] rg_n = rb_n ^ (rb_n >> 1);
    assign empty = (rg == wg_r2);
    assign rdata = mem[rb[AW-1:0]];

    always @(posedge rclk or negedge rrstn) begin
        if (!rrstn) begin
            rb <= {(AW+1){1'b0}};
            rg <= {(AW+1){1'b0}};
            wg_r1 <= {(AW+1){1'b0}};
            wg_r2 <= {(AW+1){1'b0}};
        end else begin
            wg_r1 <= wg;
            wg_r2 <= wg_r1;
            rb <= rb_n;
            rg <= rg_n;
        end
    end
endmodule

`default_nettype wire
