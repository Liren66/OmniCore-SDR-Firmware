`timescale 1ns / 1ps
`default_nettype none

// AD9361 SPI Mode 1 (CPOL=0, CPHA=1, MSB-first) hardware master.
// Supports 1..4 byte burst writes and 1-byte reads using the native AD9361
// 16-bit header: {W/R#, (nbytes-1)[2:0], 2'b00, addr[9:0]}.
// At 100 MHz clk:
//   clk_div=3 -> 33.33 MHz (10 ns high, 20 ns low)
//   clk_div=4 -> 25.00 MHz (20 ns high, 20 ns low)
module ochop_spi_master (
    input  wire        clk,
    input  wire        rstn,
    input  wire [7:0]  clk_div,
    input  wire        start,
    input  wire        is_read,
    input  wire [9:0]  reg_addr,
    input  wire [2:0]  nbytes,    // 1..4 payload bytes (1 for read)
    input  wire [7:0]  b0,        // 1st payload byte (written to reg_addr)
    input  wire [7:0]  b1,        // 2nd payload byte (written to reg_addr-1)
    input  wire [7:0]  b2,        // 3rd payload byte (written to reg_addr-2)
    input  wire [7:0]  b3,        // 4th payload byte (written to reg_addr-3)
    output wire        busy,
    output reg         done,
    output reg  [7:0]  rdata,
    output reg         spi_csn,
    output reg         spi_sclk,
    output reg         spi_sdo,
    input  wire        spi_sdi
);
    localparam [2:0]
        ST_IDLE    = 3'd0,
        ST_SETUP   = 3'd1,
        ST_CLK_HI  = 3'd2,
        ST_CLK_LO  = 3'd3,
        ST_HOLD    = 3'd4,
        ST_GAP     = 3'd5;

    reg [2:0]  st;
    reg [47:0] shreg;
    reg [5:0]  bits_rem;
    reg [7:0]  cnt;
    reg [7:0]  hi_lim;
    reg [7:0]  lo_lim;
    reg [7:0]  rx_shift;
    reg        read_mode;

    assign busy = (st != ST_IDLE);

    wire [7:0] div_clamped = (clk_div < 8'd2) ? 8'd2 : clk_div;
    wire [7:0] hi_calc     = div_clamped >> 1;               // 3->1, 4->2, 5->2
    wire [7:0] lo_calc     = div_clamped - hi_calc;          // 3->2, 4->2, 5->3
    wire [2:0] nb_eff      = is_read ? 3'd1 : ((nbytes == 3'd0 || nbytes > 3'd4) ? 3'd1 : nbytes);
    wire [15:0] hdr        = {~is_read, (nb_eff - 3'd1), 2'b00, reg_addr};

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            st        <= ST_IDLE;
            shreg     <= 48'd0;
            bits_rem  <= 6'd0;
            cnt       <= 8'd0;
            hi_lim    <= 8'd1;
            lo_lim    <= 8'd1;
            rx_shift  <= 8'd0;
            read_mode <= 1'b0;
            done      <= 1'b0;
            rdata     <= 8'd0;
            spi_csn   <= 1'b1;
            spi_sclk  <= 1'b0;
            spi_sdo   <= 1'b0;
        end else begin
            done <= 1'b0;
            case (st)
                ST_IDLE: begin
                    spi_csn  <= 1'b1;
                    spi_sclk <= 1'b0;
                    if (start) begin
                        hi_lim    <= hi_calc;
                        lo_lim    <= lo_calc;
                        read_mode <= is_read;
                        shreg     <= {hdr, (is_read ? 8'h00 : b0), b1, b2, b3};
                        bits_rem  <= {nb_eff, 3'b000} + 6'd16; // (2 + nb_eff) * 8
                        rx_shift  <= 8'd0;
                        spi_csn   <= 1'b0;
                        spi_sclk  <= 1'b0;
                        spi_sdo   <= hdr[15];
                        cnt       <= (lo_calc > 8'd1) ? (lo_calc - 8'd1) : 8'd0;
                        st        <= ST_SETUP;
                    end
                end

                ST_SETUP: begin
                    if (cnt == 8'd0) begin
                        // First rising edge: drive MSB (already pre-driven)
                        spi_sclk <= 1'b1;
                        spi_sdo  <= shreg[47];
                        cnt      <= (hi_lim > 8'd1) ? (hi_lim - 8'd1) : 8'd0;
                        st       <= ST_CLK_HI;
                    end else begin
                        cnt <= cnt - 8'd1;
                    end
                end

                ST_CLK_HI: begin
                    if (cnt == 8'd0) begin
                        // Falling edge: AD9361 latches spi_sdo; Master samples spi_sdi
                        spi_sclk <= 1'b0;
                        rx_shift <= {rx_shift[6:0], spi_sdi};
                        shreg    <= {shreg[46:0], 1'b0};
                        bits_rem <= bits_rem - 6'd1;
                        cnt      <= (lo_lim > 8'd1) ? (lo_lim - 8'd1) : 8'd0;
                        st       <= ST_CLK_LO;
                    end else begin
                        cnt <= cnt - 8'd1;
                    end
                end

                ST_CLK_LO: begin
                    if (cnt == 8'd0) begin
                        if (bits_rem == 6'd0) begin
                            cnt <= 8'd1;
                            st  <= ST_HOLD;
                        end else begin
                            // Next rising edge: shift out next MOSI bit
                            spi_sclk <= 1'b1;
                            spi_sdo  <= shreg[47];
                            cnt      <= (hi_lim > 8'd1) ? (hi_lim - 8'd1) : 8'd0;
                            st       <= ST_CLK_HI;
                        end
                    end else begin
                        cnt <= cnt - 8'd1;
                    end
                end

                ST_HOLD: begin
                    if (cnt == 8'd0) begin
                        spi_csn <= 1'b1;
                        if (read_mode)
                            rdata <= rx_shift;
                        cnt <= (lo_lim > 8'd1) ? lo_lim : 8'd2;
                        st  <= ST_GAP;
                    end else begin
                        cnt <= cnt - 8'd1;
                    end
                end

                ST_GAP: begin
                    if (cnt == 8'd0) begin
                        done <= 1'b1;
                        st   <= ST_IDLE;
                    end else begin
                        cnt <= cnt - 8'd1;
                    end
                end

                default: st <= ST_IDLE;
            endcase
        end
    end
endmodule

`default_nettype wire
