`timescale 1ns / 1ps
// Self-checking testbench for OC_HOP_ENGINE_AXI v1.0:
// Models AD9361 SPI Mode 1 (CPOL=0, CPHA=1) slave with:
//   - REG_PRODUCT_ID (0x037) = 0x0A
//   - Independent RX (0x25C..0x25F) and TX (0x29C..0x29F) 8x16B Fastlock RAMs
//   - GHz Trim registers: TX Quad/LO (0x08E..0x095), TX Atten (0x073..0x076),
//     RX Gain (0x109, 0x10C), RX IQ (0x170..0x173)
//   - Behavioral RX & TX PLL lock detect (drops on CTRL_IN[2:0] change, relocks after 18 us)
module tb_oc_hop_engine_axi;
    localparam real T_AXI   = 10.0;   // 100 MHz
    localparam real T_RADIO = 8.138;  // 122.88 MHz (30.72 MS/s x 4)
    reg axi_clk = 0, radio_clk = 0;
    always #(T_AXI/2.0)   axi_clk   = ~axi_clk;
    always #(T_RADIO/2.0) radio_clk = ~radio_clk;

    reg resetn = 0;
    integer errors = 0;
    task automatic fail(input string msg);
        errors++;
        $display("[%0t] ERROR: %s", $time, msg);
    endtask

    // Radio sample strobe & 64-bit time_now (1 sample every 4 radio clocks = 30.72 MS/s)
    reg [1:0]  ph = 0;
    reg        sample_strobe = 0;
    reg [63:0] time_now = 64'd1000;
    reg        time_valid = 1'b1;
    always @(posedge radio_clk) begin
        ph <= ph + 1'b1;
        sample_strobe <= (ph == 2'd0);
        if (ph == 2'd0)
            time_now <= time_now + 64'd1;
    end

    // AXI4-Lite master signals
    reg [11:0] awaddr = 0, araddr = 0;
    reg        awvalid = 0, wvalid = 0, arvalid = 0;
    reg [31:0] wdata = 0;
    wire       awready, wready, bvalid, arready, rvalid;
    wire [1:0] bresp, rresp;
    wire [31:0] rdata;

    // SPI & AD9361 signals
    wire [3:0] ctrl_in;
    wire       tx_blank;
    wire       ad_csn, ad_sclk, ad_sdo;
    reg        ad_sdi = 1'b0;
    reg        ps_csn = 1'b1, ps_sclk = 1'b0, ps_sdo = 1'b0;
    wire       ps_sdi;
    reg        rx_lock = 1'b1, tx_lock = 1'b1;

    oc_hop_engine_axi dut (
        .s_axi_aclk(axi_clk), .s_axi_aresetn(resetn),
        .s_axi_awaddr(awaddr), .s_axi_awprot(3'b0), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(4'hF), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(1'b1),
        .s_axi_araddr(araddr), .s_axi_arprot(3'b0), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(1'b1),
        .radio_clk(radio_clk), .time_now(time_now), .time_valid(time_valid),
        .sample_strobe(sample_strobe), .hop_tx_blank(tx_blank),
        .ad9361_ctrl_in(ctrl_in), .ad9361_rx_lock(rx_lock), .ad9361_tx_lock(tx_lock),
        .ps_spi_csn(ps_csn), .ps_spi_sclk(ps_sclk), .ps_spi_sdo(ps_sdo), .ps_spi_sdi(ps_sdi),
        .ad9361_spi_csn(ad_csn), .ad9361_spi_sclk(ad_sclk), .ad9361_spi_sdo(ad_sdo), .ad9361_spi_sdi(ad_sdi)
    );

    // ------------------------------------------------------------------
    // Behavioral AD9361 SPI Mode 1 Slave + Fastlock RAM + Trim Model
    // ------------------------------------------------------------------
    reg [7:0] ad_regs [0:1023];
    reg [7:0] rx_fl_ram [0:7][0:15];
    reg [7:0] tx_fl_ram [0:7][0:15];
    integer   spi_bit_cnt;
    reg [15:0] spi_hdr;
    reg [7:0]  spi_cur_byte;
    reg [9:0]  spi_cur_addr;
    reg        spi_is_wr;
    reg [7:0]  spi_rd_byte;

    always @(negedge ad_csn) begin
        spi_bit_cnt  = 0;
        spi_hdr      = 16'd0;
        spi_cur_byte = 8'd0;
    end

    always @(posedge ad_sclk) begin
        if (!ad_csn && spi_bit_cnt >= 16 && !spi_is_wr) begin
            ad_sdi <= spi_rd_byte[7 - ((spi_bit_cnt - 16) % 8)];
        end
    end

    always @(negedge ad_sclk) begin
        if (!ad_csn) begin
            if (spi_bit_cnt < 16) begin
                spi_hdr = {spi_hdr[14:0], ad_sdo};
                spi_bit_cnt = spi_bit_cnt + 1;
                if (spi_bit_cnt == 16) begin
                    spi_is_wr    = spi_hdr[15];
                    spi_cur_addr = spi_hdr[9:0];
                    if (!spi_is_wr)
                        spi_rd_byte = ad_regs[spi_cur_addr];
                end
            end else begin
                spi_cur_byte = {spi_cur_byte[6:0], ad_sdo};
                spi_bit_cnt = spi_bit_cnt + 1;
                if (((spi_bit_cnt - 16) % 8) == 0) begin
                    if (spi_is_wr) begin
                        ad_regs[spi_cur_addr] = spi_cur_byte;
                        if (spi_cur_addr == 10'h25F && (spi_cur_byte & 8'h03) == 8'h03) begin
                            rx_fl_ram[ad_regs[10'h25C][6:4]][ad_regs[10'h25C][3:0]] = ad_regs[10'h25D];
                        end
                        if (spi_cur_addr == 10'h29F && (spi_cur_byte & 8'h03) == 8'h03) begin
                            tx_fl_ram[ad_regs[10'h29C][6:4]][ad_regs[10'h29C][3:0]] = ad_regs[10'h29D];
                        end
                    end
                    spi_cur_addr = spi_cur_addr - 10'd1;
                end
            end
        end
    end

    reg [2:0] prev_ctrl = 3'd7;
    always @(ctrl_in[3:1]) begin
        if (resetn && ctrl_in[3:1] !== prev_ctrl) begin
            prev_ctrl <= ctrl_in[3:1];
            fork
                begin
                    #2000; // AD9361 lock detect drops ~2 us after CTRL_IN[3:1] switches
                    rx_lock <= 1'b0;
                    tx_lock <= 1'b0;
                    #16000; // and relocks at 18 us total
                    rx_lock <= 1'b1;
                    tx_lock <= 1'b1;
                end
            join_none
        end
    end

    task automatic axi_wr(input [11:0] a, input [31:0] d);
        @(posedge axi_clk); awaddr <= a; wdata <= d; awvalid <= 1; wvalid <= 1;
        @(negedge axi_clk); while (!(awready && wready)) @(negedge axi_clk);
        @(posedge axi_clk); awvalid <= 0; wvalid <= 0;
        @(negedge axi_clk); while (!bvalid) @(negedge axi_clk);
        @(posedge axi_clk);
    endtask

    task automatic axi_rd(input [11:0] a, output [31:0] d);
        @(posedge axi_clk); araddr <= a; arvalid <= 1;
        @(negedge axi_clk); while (!arready) @(negedge axi_clk);
        @(posedge axi_clk); arvalid <= 0;
        @(negedge axi_clk); while (!rvalid) @(negedge axi_clk);
        d = rdata;
        @(posedge axi_clk);
    endtask

    integer verified_hops = 0;
    reg [6:0] exp_prev_rx_alc = 7'h2A;
    reg [6:0] exp_prev_tx_alc = 7'h3B;
    reg [31:0] rv;

    always @(ctrl_in[3:1]) begin
        if (resetn && verified_hops < 24 && dut.u_sched.running_out) begin
            integer ch_rx, ch_tx, sl;
            reg [7:0] exp_b0, got_b0, got_b15;
            sl    = ctrl_in[3:1];
            ch_rx = verified_hops % 12;
            ch_tx = (verified_hops * 3 + 5) % 12;
            exp_b0 = 8'h10 + ch_rx[7:0];
            got_b0 = rx_fl_ram[sl][0];
            if (got_b0 !== exp_b0)
                fail($sformatf("Hop %0d slot %0d RX prof[0] got 0x%02x exp 0x%02x", verified_hops, sl, got_b0, exp_b0));
            exp_b0 = 8'h80 + ch_tx[7:0];
            got_b0 = tx_fl_ram[sl][0];
            if (got_b0 !== exp_b0)
                fail($sformatf("Hop %0d slot %0d TX prof[0] got 0x%02x exp 0x%02x", verified_hops, sl, got_b0, exp_b0));

            got_b15 = rx_fl_ram[sl][15];
            if (got_b15[7:1] === exp_prev_rx_alc)
                fail($sformatf("Hop %0d RX ALC errata failed: same ALC 0x%02x", verified_hops, got_b15[7:1]));
            exp_prev_rx_alc = got_b15[7:1];

            got_b15 = tx_fl_ram[sl][15];
            if (got_b15[7:1] === exp_prev_tx_alc)
                fail($sformatf("Hop %0d TX ALC errata failed: same ALC 0x%02x", verified_hops, got_b15[7:1]));
            exp_prev_tx_alc = got_b15[7:1];

            verified_hops = verified_hops + 1;
        end
    end

    integer i;
    initial begin
        for (i = 0; i < 1024; i = i + 1) ad_regs[i] = 8'd0;
        ad_regs[10'h037] = 8'h0A;

        #100;
        resetn = 1'b1;
        #100;

        $display("=== A: ID, VERSION, CAP_INFO, PL SPI Read Test ===");
        axi_rd(12'h000, rv); if (rv !== 32'h4F43_4850) fail("ID mismatch");
        axi_rd(12'h004, rv); if (rv !== 32'h0001_0001) fail("VERSION mismatch");
        axi_rd(12'h058, rv); if (rv !== {16'd8192, 16'd1024}) fail("CAP_INFO mismatch");

        axi_wr(12'h008, 32'h0004_00BF);
        axi_wr(12'h050, {1'b1, 5'd0, 10'h037, 8'd0, 8'd0});
        #2000;
        axi_rd(12'h054, rv);
        if (rv[31] !== 1'b0 || rv[7:0] !== 8'h0A)
            fail($sformatf("PL SPI read 0x037 failed: stat=0x%08x", rv));

        $display("=== B: Load 12 RX + 12 TX Channels (same ALC=0x55) & 12-Step Cyclic FDD 10k hops/s ===");
        axi_wr(12'h048, 32'h0000_0000);
        for (i = 0; i < 12; i = i + 1) begin
            axi_wr(12'h04C, {8'h13, 8'h12, 8'h11, (8'h10 + i[7:0])});
            axi_wr(12'h04C, 32'h1716_1514);
            axi_wr(12'h04C, 32'h1B1A_1918);
            axi_wr(12'h04C, {8'h55, 8'h1E, 8'h1D, 8'h1C});
            axi_wr(12'h04C, {16'd0, (8'd40 + i[7:0]), (8'd30 + i[7:0])});
            axi_wr(12'h04C, {8'hA3, 8'hA2, 8'hA1, (8'hA0 + i[7:0])});
            axi_wr(12'h04C, 32'h0000_0003);
            axi_wr(12'h04C, 32'd0);
        end
        axi_wr(12'h048, 32'h0000_0001);
        for (i = 0; i < 12; i = i + 1) begin
            axi_wr(12'h04C, {8'h83, 8'h82, 8'h81, (8'h80 + i[7:0])});
            axi_wr(12'h04C, 32'h8786_8584);
            axi_wr(12'h04C, 32'h8B8A_8988);
            axi_wr(12'h04C, {8'h77, 8'h8E, 8'h8D, 8'h8C});
            axi_wr(12'h04C, {8'hB3, 8'hB2, 8'hB1, (8'hB0 + i[7:0])});
            axi_wr(12'h04C, {8'hC3, 8'hC2, 8'hC1, (8'hC0 + i[7:0])});
            axi_wr(12'h04C, {8'h00, (8'd20 + i[7:0]), 8'h00, (8'd10 + i[7:0])});
            axi_wr(12'h04C, 32'h0000_0003);
        end
        axi_wr(12'h048, 32'h0000_0002);
        for (i = 0; i < 12; i = i + 1) begin
            integer tc;
            tc = (i * 3 + 5) % 12;
            axi_wr(12'h04C, {8'h02, tc[11:0], i[11:0]});
            axi_wr(12'h04C, 32'd0);
        end

        axi_wr(12'h01C, 32'd3072);
        axi_wr(12'h020, 32'd768);
        axi_wr(12'h024, 32'd0);
        axi_wr(12'h028, 32'd12);
        axi_wr(12'h02C, {1'b0, 7'h3B, 1'b0, 7'h2A});
        axi_wr(12'h014, 32'd20000);
        axi_wr(12'h018, 32'd0);
        axi_wr(12'h008, 32'h0003_00BF);
        axi_wr(12'h00C, 32'h0000_0001);

        #2600000;

        $display("=== C: Check 20-hop 10k hops/s Stats, Trim & Zero Underrun/Unlock ===");
        axi_rd(12'h030, rv);
        $display("Completed hops = %0d (verified = %0d)", rv, verified_hops);
        if (verified_hops < 18) fail("Too few hops verified");

        axi_rd(12'h038, rv);
        $display("Underruns (radio|spi) = 0x%08x", rv);
        if (rv !== 32'd0) fail($sformatf("Non-zero underruns: 0x%08x", rv));

        axi_rd(12'h03C, rv);
        $display("Unlocks (tx|rx) = 0x%08x", rv);
        if (rv !== 32'd0) fail($sformatf("Non-zero PLL unlocks: 0x%08x", rv));

        axi_rd(12'h040, rv);
        $display("Max lock time (tx|rx in 10ns) = %0d | %0d", rv[31:16], rv[15:0]);
        if (rv[15:0] < 16'd1700 || rv[15:0] > 16'd2000) fail("RX lock time out of expected ~18 us window");
        if (rv[31:16] < 16'd1700 || rv[31:16] > 16'd2000) fail("TX lock time out of expected ~18 us window");

        if (ad_regs[10'h08E][7:4] !== 4'hB) fail("TX Quad trim 0x08E not written");
        if (ad_regs[10'h170][7:4] !== 4'hA) fail("RX IQ trim 0x170 not written");
        if (ad_regs[10'h109] < 8'd30 || ad_regs[10'h109] > 8'd41) fail("RX1 gain 0x109 not written");

        $display("=== D: Live Hot-Switch FDD Timing (100 us -> 200 us -> 100 us, Guard 20 us) ===");
        begin : blk_hot_fdd
            reg [31:0] eff_t_lo, eff_t_hi, eff_h_lo, eff_h_hi, h_before;
            reg [63:0] eff_t, eff_h, eff_t2, eff_h2, rem_t;
            integer timeout_cy;
            axi_rd(12'h030, h_before);
            axi_wr(12'h01C, 32'd6144); // 200 us @ 30.72 MSPS
            axi_wr(12'h020, 32'd615);  // ~20 us @ 30.72 MSPS
            axi_wr(12'h00C, 32'h0000_0010); // CMD_UPDATE_TIMING
            axi_rd(12'h010, rv);
            timeout_cy = 0;
            while (rv[11] && timeout_cy < 2000) begin
                #1000;
                axi_rd(12'h010, rv);
                timeout_cy = timeout_cy + 1;
            end
            if (rv[11]) fail("FDD hot-switch timing_upd_pending did not clear");
            axi_rd(12'h05C, eff_t_lo); axi_rd(12'h060, eff_t_hi);
            axi_rd(12'h064, eff_h_lo); axi_rd(12'h068, eff_h_hi);
            eff_t = {eff_t_hi, eff_t_lo};
            eff_h = {eff_h_hi, eff_h_lo};
            rem_t = eff_t - eff_h * 64'd3072;
            $display("FDD hot-switch 1: eff_time=%0d eff_hop=%0d (before=%0d, t0_actual=%0d)", eff_t, eff_h, h_before, rem_t);
            if (eff_h < h_before || (rem_t != 64'd20000 && rem_t != 64'd20001))
                fail("FDD hot-switch effective_time does not match exact hop boundary");
            // Wait ~3 hops at 200 us, then hot-switch back to 3072 ticks and check exact 6144-tick stride
            #650000;
            axi_wr(12'h01C, 32'd3072);
            axi_wr(12'h020, 32'd615);
            axi_wr(12'h00C, 32'h0000_0010);
            axi_rd(12'h010, rv);
            timeout_cy = 0;
            while (rv[11] && timeout_cy < 2000) begin #1000; axi_rd(12'h010, rv); timeout_cy = timeout_cy + 1; end
            if (rv[11]) fail("FDD second hot-switch timed out");
            axi_rd(12'h05C, eff_t_lo); axi_rd(12'h060, eff_t_hi); eff_t2 = {eff_t_hi, eff_t_lo};
            axi_rd(12'h064, eff_h_lo); axi_rd(12'h068, eff_h_hi); eff_h2 = {eff_h_hi, eff_h_lo};
            $display("FDD hot-switch 2: eff_time=%0d eff_hop=%0d", eff_t2, eff_h2);
            if (eff_h2 <= eff_h || eff_t2 != eff_t + (eff_h2 - eff_h) * 64'd6144)
                fail("FDD second hot-switch 200 us stride mismatch");
            axi_rd(12'h038, rv);
            if (rv !== 32'd0) fail($sformatf("Underruns after FDD hot-switch: 0x%08x", rv));
            axi_rd(12'h03C, rv);
            if (rv !== 32'd0) fail($sformatf("Unlocks after FDD hot-switch: 0x%08x", rv));
        end

        axi_wr(12'h00C, 32'h0000_0002);
        #10000;
        axi_wr(12'h008, 32'h0003_00BE);
        #1000;
        axi_rd(12'h010, rv);
        if (rv[4] !== 1'b0 || rv[1] !== 1'b0)
            fail($sformatf("Failed to stop/release SPI MUX: status=0x%08x", rv));

        $display("=== E: Single-Dir RX-Only 50 us (20 kHz) + Hot-Switch 100 us -> 50 us -> 200 us ===");
        axi_wr(12'h01C, 32'd3072); // start at 100 us
        axi_wr(12'h020, 32'd615);  // guard ~20 us
        axi_wr(12'h024, 32'd0);
        axi_wr(12'h028, 32'd12);
        axi_wr(12'h02C, {1'b0, 7'h3B, 1'b0, 7'h2A});
        axi_wr(12'h014, 32'd0);
        axi_wr(12'h018, 32'd0);
        // rx_hop_en=1, tx_hop_en=0 -> ctrl[7:0] = 0xBB (spi_mux=1, rx=1, tx=0, loop=1, trim=1, blank=1, manual=0, lock=1)
        axi_wr(12'h008, 32'h0004_00BB);
        axi_wr(12'h00C, 32'h0000_000D); // arm_now + clear_stats
        #600000;
        begin : blk_hot_rx
            reg [31:0] eff_t_lo, eff_t_hi, eff_h_lo, eff_h_hi;
            reg [63:0] eff_t1, eff_h1, eff_t2, eff_h2;
            integer timeout_cy;
            // Hot-switch to 50 us (1536 ticks @ 30.72 MSPS)
            axi_wr(12'h01C, 32'd1536);
            axi_wr(12'h020, 32'd615);
            axi_wr(12'h00C, 32'h0000_0010);
            axi_rd(12'h010, rv);
            timeout_cy = 0;
            while (rv[11] && timeout_cy < 2000) begin #1000; axi_rd(12'h010, rv); timeout_cy = timeout_cy + 1; end
            if (rv[11]) fail("RX-only 50 us hot-switch timed out");
            axi_rd(12'h05C, eff_t_lo); axi_rd(12'h060, eff_t_hi); eff_t1 = {eff_t_hi, eff_t_lo};
            axi_rd(12'h064, eff_h_lo); axi_rd(12'h068, eff_h_hi); eff_h1 = {eff_h_hi, eff_h_lo};
            #600000; // ~12 hops at 50 us
            // Hot-switch to 200 us (6144 ticks)
            axi_wr(12'h01C, 32'd6144);
            axi_wr(12'h020, 32'd615);
            axi_wr(12'h00C, 32'h0000_0010);
            axi_rd(12'h010, rv);
            timeout_cy = 0;
            while (rv[11] && timeout_cy < 2000) begin #1000; axi_rd(12'h010, rv); timeout_cy = timeout_cy + 1; end
            if (rv[11]) fail("RX-only 200 us hot-switch timed out");
            axi_rd(12'h05C, eff_t_lo); axi_rd(12'h060, eff_t_hi); eff_t2 = {eff_t_hi, eff_t_lo};
            axi_rd(12'h064, eff_h_lo); axi_rd(12'h068, eff_h_hi); eff_h2 = {eff_h_hi, eff_h_lo};
            $display("RX-only hot-switch 1: t=%0d h=%0d -> 2: t=%0d h=%0d", eff_t1, eff_h1, eff_t2, eff_h2);
            if (eff_h2 <= eff_h1 || eff_t2 != eff_t1 + (eff_h2 - eff_h1) * 64'd1536)
                fail("RX-only 50 us dwell exact sample boundary mismatch");
            #300000;
            axi_rd(12'h038, rv);
            if (rv !== 32'd0) fail($sformatf("Underruns during RX-only 50 us (20 kHz): 0x%08x", rv));
            axi_rd(12'h03C, rv);
            if (rv[15:0] !== 16'd0) fail($sformatf("RX unlocks during RX-only 50 us: %0d", rv[15:0]));
        end
        axi_wr(12'h00C, 32'h0000_0002);
        #10000;
        axi_wr(12'h008, 32'h0004_00BE);
        #1000;

        if (errors == 0)
            $display("TB RESULT: PASS");
        else
            $display("TB RESULT: FAIL (%0d errors)", errors);
        $finish;
    end
endmodule
