`timescale 1ns / 1ps
`default_nettype none

// Hold-data toggle handshake across asynchronous clock domains.
module ochop_hold_xfer #(
    parameter integer W = 32
) (
    input  wire         sclk,
    input  wire         srstn,
    input  wire         start,
    input  wire [W-1:0] sdata,
    output wire         busy,
    input  wire         dclk,
    input  wire         drstn,
    output reg          dpulse,
    output reg  [W-1:0] ddata
);
    reg         req;
    reg [W-1:0] hold;
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [2:0] ack_s;
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [2:0] req_s;
    reg ack_d;
    assign busy = (req != ack_s[2]);
    always @(posedge sclk or negedge srstn) begin
        if (!srstn) begin
            req   <= 1'b0;
            hold  <= {W{1'b0}};
            ack_s <= 3'd0;
        end else begin
            ack_s <= {ack_s[1:0], ack_d};
            if (start && !busy) begin
                hold <= sdata;
                req  <= ~req;
            end
        end
    end

    always @(posedge dclk or negedge drstn) begin
        if (!drstn) begin
            req_s  <= 3'd0;
            ack_d  <= 1'b0;
            dpulse <= 1'b0;
            ddata  <= {W{1'b0}};
        end else begin
            req_s  <= {req_s[1:0], req};
            dpulse <= 1'b0;
            if (req_s[2] != ack_d) begin
                ddata  <= hold;
                dpulse <= 1'b1;
                ack_d  <= req_s[2];
            end
        end
    end
endmodule

`default_nettype wire
