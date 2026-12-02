`timescale 1ns / 1ps
`default_nettype none

// OmniCore Ultra-Wideband Full-Duplex Frequency Hopping Engine (OC_HOP_ENGINE_AXI v1.1).
// Supports 10,000+ hops/s FDD and 20,000+ hops/s single-direction across 70 MHz - 6 GHz
// with >8 frequencies (1024 RX + 1024 TX pre-calibrated dictionary entries, 8192-step sequence)
// and glitch-free atomic dwell/guard hot-switching on hop boundaries.
//
// Register Map (AXI4-Lite, 12-bit address space, base 0x43C40000):
//   0x000 ID             RO  0x4F434850 ("OCHP")
//   0x004 VERSION        RO  0x00010001
//   0x008 CTRL           RW  [0] spi_mux_pl, [1] rx_hop_en, [2] tx_hop_en,
//                            [3] loop_en, [4] trim_en, [5] blank_tx_en,
//                            [6] manual_ctrl_en, [7] lock_mon_en,
//                            [11:8] manual_ctrl_val, [23:16] spi_clk_div (default 4 = 25MHz)
//   0x00C CMD            WO  [0] arm, [1] stop, [2] clear_stats, [3] arm_now, [4] update_timing
//   0x010 STATUS         RO  [0] armed, [1] running, [2] preload_ready, [3] spi_busy,
//                            [4] spi_owned_by_pl, [5] time_valid, [6] rx_lock_live,
//                            [7] tx_lock_live, [10:8] active_slot, [11] timing_upd_pending,
//                            [15:12] preloader_st, [31:16] seq_ptr_low
//   0x014 START_TIME_LO  RW  64-bit sample start time T_0 (low)
//   0x018 START_TIME_HI  RW  64-bit sample start time T_0 (high)
//   0x01C DEFAULT_DWELL  RW  default hop period in sample ticks (reset 3072)
//   0x020 GUARD_TICKS    RW  guard / TX-blank duration in sample ticks (reset 768)
//   0x024 TRIG_LEAD      RW  CTRL_IN trigger lead before START_TIME in sample ticks
//   0x028 SEQ_LEN        RW  active sequence length (1..8192)
//   0x02C INIT_ALC       RW  [6:0] init prev_rx_alc, [14:8] init prev_tx_alc
//   0x030 HOP_COUNT_LO   RO  completed hops (reading LO latches HI)
//   0x034 HOP_COUNT_HI   RO
//   0x038 UNDERRUN_CNT   RO  [15:0] spi_preload_underruns, [31:16] radio_fifo_underruns
//   0x03C UNLOCK_CNT     RO  [15:0] rx_unlock_cnt, [31:16] tx_unlock_cnt
//   0x040 LOCK_TIME_MAX  RO  [15:0] max_rx_lock_10ns, [31:16] max_tx_lock_10ns
//   0x044 LOCK_TIME_LAST RO  [15:0] last_rx_lock_10ns, [31:16] last_tx_lock_10ns
//   0x048 MEM_CTRL       RW  [1:0] sel (0=RX_DICT, 1=TX_DICT, 2=HOP_SEQ), [17:2] word_addr
//   0x04C MEM_DATA       RW  indirect BRAM read/write port (auto-increments word_addr)
//   0x050 SPI_TEST_CMD   WO  [31] is_read, [25:16] addr, [7:0] wdata (when idle & spi_mux_pl=1)
//   0x054 SPI_TEST_STAT  RO  [31] busy, [7:0] last_rdata
//   0x058 CAP_INFO       RO  [15:0] max_dict=1024, [31:16] max_seq=8192
//   0x05C EFF_TIME_LO    RO  64-bit effective sample tick of last timing hot-switch (reading LO latches HI)
//   0x060 EFF_TIME_HI    RO
//   0x064 EFF_HOP_LO     RO  64-bit 0-based hop index of last timing hot-switch (reading LO latches HI)
//   0x068 EFF_HOP_HI     RO
module oc_hop_engine_axi #(
    parameter integer CLK_FREQ_HZ = 100000000
) (
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 S_AXI_CLK CLK", X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET s_axi_aresetn" *)
    input  wire        s_axi_aclk,
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 S_AXI_RST RST", X_INTERFACE_PARAMETER = "POLARITY ACTIVE_LOW" *)
    input  wire        s_axi_aresetn,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR", X_INTERFACE_PARAMETER = "PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 12, READ_WRITE_MODE READ_WRITE, HAS_BURST 0, HAS_LOCK 0, HAS_CACHE 0, HAS_QOS 0, HAS_REGION 0, SUPPORTS_NARROW_BURST 0, NUM_READ_OUTSTANDING 1, NUM_WRITE_OUTSTANDING 1" *)
    input  wire [11:0] s_axi_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWPROT" *)
    input  wire [2:0]  s_axi_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
    input  wire        s_axi_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
    output wire        s_axi_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
    input  wire [31:0] s_axi_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
    input  wire [3:0]  s_axi_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
    input  wire        s_axi_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
    output wire        s_axi_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
    output reg  [1:0]  s_axi_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
    output reg         s_axi_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
    input  wire        s_axi_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
    input  wire [11:0] s_axi_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARPROT" *)
    input  wire [2:0]  s_axi_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
    input  wire        s_axi_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
    output wire        s_axi_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
    output reg  [31:0] s_axi_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
    output reg  [1:0]  s_axi_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
    output reg         s_axi_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
    input  wire        s_axi_rready,

    // Radio clock & time base inputs from CH32H417_IP (l_clk domain)
    input  wire        radio_clk,
    input  wire [63:0] time_now,
    input  wire        time_valid,
    input  wire        sample_strobe,
    output wire        hop_tx_blank,

    // AD9361 Fastlock control pins & lock detect inputs
    output wire [3:0]  ad9361_ctrl_in,
    input  wire        ad9361_rx_lock,   // AD9361_CTRL_OUT6 (V13) when 0x035=0x01
    input  wire        ad9361_tx_lock,   // AD9361_CTRL_OUT7 (U13) when 0x035=0x01

    // SPI MUX between Zynq PS SPI0 and AD9361 pins
    input  wire        ps_spi_csn,
    input  wire        ps_spi_sclk,
    input  wire        ps_spi_sdo,
    output wire        ps_spi_sdi,
    output wire        ad9361_spi_csn,
    output wire        ad9361_spi_sclk,
    output wire        ad9361_spi_sdo,
    input  wire        ad9361_spi_sdi
);
    localparam [31:0] ID      = 32'h4F43_4850; // "OCHP"
    localparam [31:0] VERSION = 32'h0001_0001;

    // ------------------------------------------------------------------
    // AXI4-Lite write & read handshake
    // ------------------------------------------------------------------
    reg [11:0] write_addr;
    reg [31:0] write_data;
    reg [3:0]  write_strb;
    reg        addr_pending, data_pending;
    assign s_axi_awready = s_axi_aresetn && !addr_pending && !s_axi_bvalid;
    assign s_axi_wready  = s_axi_aresetn && !data_pending && !s_axi_bvalid;
    wire       mem_read_busy;
    assign s_axi_arready = s_axi_aresetn && !s_axi_rvalid && !mem_read_busy;

    // ------------------------------------------------------------------
    // Configuration registers (s_axi_aclk domain)
    // ------------------------------------------------------------------
    reg [23:0] reg_ctrl;          // default spi_clk_div=4 (25 MHz)
    reg [31:0] reg_start_lo, reg_start_hi;
    reg [23:0] reg_default_dwell;
    reg [15:0] reg_guard_ticks;
    reg [15:0] reg_trig_lead;
    reg [15:0] reg_seq_len;
    reg [15:0] reg_init_alc;
    reg [1:0]  reg_mem_sel;
    reg [15:0] reg_mem_addr;

    wire       ctrl_spi_mux_req = reg_ctrl[0];
    wire       ctrl_rx_hop_en   = reg_ctrl[1];
    wire       ctrl_tx_hop_en   = reg_ctrl[2];
    wire       ctrl_loop_en     = reg_ctrl[3];
    wire       ctrl_trim_en     = reg_ctrl[4];
    wire       ctrl_blank_en    = reg_ctrl[5];
    wire       ctrl_manual_en   = reg_ctrl[6];
    wire       ctrl_lock_mon_en = reg_ctrl[7];
    wire [3:0] ctrl_manual_val  = reg_ctrl[11:8];
    wire [7:0] ctrl_spi_div     = reg_ctrl[23:16];

    // Command triggers (1-cycle pulses in s_axi_aclk)
    reg cmd_arm_p, cmd_arm_now_p, cmd_stop_p, cmd_clear_p;
    reg spi_test_req;
    reg spi_test_is_read;
    reg [9:0] spi_test_addr;
    reg [7:0] spi_test_wdata;

    // ------------------------------------------------------------------
    // Inferred Block RAMs (Simple Dual-Port: Port A = AXI, Port B = Preloader)
    //   rx_dict: 1024 channels x 8 words (32B) = 8192 x 32b (8 RAMB36)
    //   tx_dict: 1024 channels x 8 words (32B) = 8192 x 32b (8 RAMB36)
    //   seq_mem: 8192 steps    x 2 words (8B)  = 16384 x 32b (16 RAMB36)
    // ------------------------------------------------------------------
    (* ram_style = "block" *) reg [31:0] rx_dict [0:8191];
    (* ram_style = "block" *) reg [31:0] tx_dict [0:8191];
    (* ram_style = "block" *) reg [31:0] seq_mem [0:16383];

    // Port A (AXI read/write)
    reg        mem_wr_en;
    reg [1:0]  mem_wr_sel;
    reg [15:0] mem_wr_addr;
    reg [31:0] mem_wr_data;
    reg [31:0] mem_rd_rx_q, mem_rd_tx_q, mem_rd_seq_q;
    reg [1:0]  mem_rd_stage;
    reg [1:0]  mem_rd_sel_q;
    assign mem_read_busy = (mem_rd_stage != 2'd0);

    always @(posedge s_axi_aclk) begin
        if (mem_wr_en && mem_wr_sel == 2'd0)
            rx_dict[mem_wr_addr[12:0]] <= mem_wr_data;
        mem_rd_rx_q <= rx_dict[reg_mem_addr[12:0]];
    end
    always @(posedge s_axi_aclk) begin
        if (mem_wr_en && mem_wr_sel == 2'd1)
            tx_dict[mem_wr_addr[12:0]] <= mem_wr_data;
        mem_rd_tx_q <= tx_dict[reg_mem_addr[12:0]];
    end
    always @(posedge s_axi_aclk) begin
        if (mem_wr_en && mem_wr_sel == 2'd2)
            seq_mem[mem_wr_addr[13:0]] <= mem_wr_data;
        mem_rd_seq_q <= seq_mem[reg_mem_addr[13:0]];
    end

    // Port B (Preloader read)
    reg [12:0] b_rx_addr, b_tx_addr;
    reg [13:0] b_seq_addr;
    reg [31:0] b_rx_q, b_tx_q, b_seq_q;
    always @(posedge s_axi_aclk) begin
        b_rx_q  <= rx_dict[b_rx_addr];
        b_tx_q  <= tx_dict[b_tx_addr];
        b_seq_q <= seq_mem[b_seq_addr];
    end

    // ------------------------------------------------------------------
    // Radio-domain reset & CDC bridges
    // ------------------------------------------------------------------
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [3:0] radio_rst_s;
    always @(posedge radio_clk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) radio_rst_s <= 4'd0;
        else                radio_rst_s <= {radio_rst_s[2:0], 1'b1};
    end
    wire radio_rstn = radio_rst_s[3];

    // AXI -> radio_clk config transfer (134 bits)
    wire [63:0] start_time_full = {reg_start_hi, reg_start_lo};
    wire [63:0] start_time_adj  = (start_time_full >= {48'd0, reg_trig_lead})
                                  ? (start_time_full - {48'd0, reg_trig_lead}) : 64'd0;

    reg        rcfg_pend;
    reg        rcfg_arm, rcfg_arm_now, rcfg_stop, rcfg_clear, rcfg_upd_timing;
    reg [1:0]  ax_upd_req_seq;
    wire       rcfg_busy;
    wire       rcfg_send = rcfg_pend && !rcfg_busy;

    wire         r_cfg_pulse;
    wire [133:0] r_cfg_word;
    ochop_hold_xfer #(.W(134)) u_cfg_xfer (
        .sclk(s_axi_aclk), .srstn(s_axi_aresetn),
        .start(rcfg_send),
        .sdata({rcfg_upd_timing, ax_upd_req_seq,
                rcfg_arm, rcfg_arm_now, rcfg_stop, rcfg_clear,
                ctrl_loop_en, ctrl_blank_en, ctrl_manual_en, ctrl_manual_val,
                start_time_adj, reg_default_dwell, reg_guard_ticks, reg_seq_len}),
        .busy(rcfg_busy),
        .dclk(radio_clk), .drstn(radio_rstn),
        .dpulse(r_cfg_pulse), .ddata(r_cfg_word)
    );

    // Hop descriptor async FIFO: s_axi_aclk -> radio_clk
    reg         desc_wen;
    reg  [28:0] desc_wdata;
    wire        desc_full, desc_empty, desc_ren;
    wire [28:0] desc_rdata;
    ochop_afifo #(.W(29), .AW(4)) u_desc_fifo (
        .wclk(s_axi_aclk), .wrstn(s_axi_aresetn),
        .wen(desc_wen), .wdata(desc_wdata), .full(desc_full),
        .rclk(radio_clk), .rrstn(radio_rstn),
        .ren(desc_ren), .rdata(desc_rdata), .empty(desc_empty)
    );

    // Radio scheduler instance
    reg         preload_ready_r;
    wire        r_hop_fire_tog, r_guard_end_tog;
    wire        r_armed, r_running;
    wire [2:0]  r_active_slot;
    wire [63:0] r_hop_count;
    wire [15:0] r_radio_underrun;
    wire [1:0]  r_upd_ack_seq;
    wire [63:0] r_eff_time, r_eff_hop;

    ochop_radio_sched u_sched (
        .radio_clk(radio_clk), .radio_rstn(radio_rstn),
        .time_now(time_now), .time_valid(time_valid), .sample_strobe(sample_strobe),
        .cfg_pulse(r_cfg_pulse),
        .cfg_upd_timing(r_cfg_word[133]),
        .cfg_upd_seq(r_cfg_word[132:131]),
        .cfg_arm(r_cfg_word[130]),
        .cfg_arm_now(r_cfg_word[129]),
        .cfg_stop(r_cfg_word[128]),
        .cfg_clear(r_cfg_word[127]),
        .cfg_loop_en(r_cfg_word[126]),
        .cfg_blank_en(r_cfg_word[125]),
        .cfg_manual_en(r_cfg_word[124]),
        .cfg_manual_val(r_cfg_word[123:120]),
        .cfg_start_time(r_cfg_word[119:56]),
        .cfg_default_dwell(r_cfg_word[55:32]),
        .cfg_guard_ticks(r_cfg_word[31:16]),
        .cfg_seq_len(r_cfg_word[15:0]),
        .preload_ready_in(preload_ready_r),
        .desc_empty(desc_empty), .desc_rdata(desc_rdata), .desc_ren(desc_ren),
        .ctrl_in_out(ad9361_ctrl_in),
        .tx_blank_out(hop_tx_blank),
        .hop_fire_tog(r_hop_fire_tog),
        .guard_end_tog(r_guard_end_tog),
        .armed_out(r_armed),
        .running_out(r_running),
        .active_slot_out(r_active_slot),
        .hop_count_out(r_hop_count),
        .radio_underrun_out(r_radio_underrun),
        .upd_ack_seq_out(r_upd_ack_seq),
        .eff_time_out(r_eff_time),
        .eff_hop_out(r_eff_hop)
    );

    // Radio -> AXI status snapshot (216 bits)
    wire         snap_busy, snap_pulse;
    wire [215:0] snap_word;
    ochop_hold_xfer #(.W(216)) u_snap_xfer (
        .sclk(radio_clk), .srstn(radio_rstn),
        .start(1'b1),
        .sdata({r_upd_ack_seq, r_eff_hop, r_eff_time,
                time_valid, r_armed, r_running, r_active_slot, r_radio_underrun, r_hop_count}),
        .busy(snap_busy),
        .dclk(s_axi_aclk), .drstn(s_axi_aresetn),
        .dpulse(snap_pulse), .ddata(snap_word)
    );
    reg [215:0] snap_ax;
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) snap_ax <= 216'd0;
        else if (snap_pulse) snap_ax <= snap_word;
    end
    wire        s_time_valid      = snap_ax[85];
    wire        s_armed           = snap_ax[84];
    wire        s_running         = snap_ax[83];
    wire [2:0]  s_active_slot     = snap_ax[82:80];
    wire [15:0] s_radio_underrun  = snap_ax[79:64];
    wire [63:0] s_hop_count       = snap_ax[63:0];
    wire [63:0] s_eff_time        = snap_ax[149:86];
    wire [63:0] s_eff_hop         = snap_ax[213:150];
    wire [1:0]  s_upd_ack_seq     = snap_ax[215:214];
    wire        s_upd_pending     = (ax_upd_req_seq != s_upd_ack_seq);

    // Sync hop_fire_tog, guard_end_tog, and AD9361 lock pins into s_axi_aclk
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [2:0] fire_s, gend_s, rx_lk_s, tx_lk_s;
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            fire_s  <= 3'd0;
            gend_s  <= 3'd0;
            rx_lk_s <= 3'd0;
            tx_lk_s <= 3'd0;
        end else begin
            fire_s  <= {fire_s[1:0],  r_hop_fire_tog};
            gend_s  <= {gend_s[1:0],  r_guard_end_tog};
            rx_lk_s <= {rx_lk_s[1:0], ad9361_rx_lock};
            tx_lk_s <= {tx_lk_s[1:0], ad9361_tx_lock};
        end
    end
    wire hop_fire_pulse  = (fire_s[2] != fire_s[1]);
    wire guard_end_pulse = (gend_s[2] != gend_s[1]);
    wire rx_lock_live    = rx_lk_s[2];
    wire tx_lock_live    = tx_lk_s[2];

    // ------------------------------------------------------------------
    // Hardware PLL Lock Time & Unlock Diagnostics (10 ns resolution @ 100 MHz)
    // ------------------------------------------------------------------
    reg        mon_active;
    reg [15:0] mon_timer;
    reg        mon_rx_dropped, mon_tx_dropped;
    reg        mon_rx_seen_hi, mon_tx_seen_hi;
    reg [15:0] last_rx_lock_t, last_tx_lock_t;
    reg [15:0] max_rx_lock_t,  max_tx_lock_t;
    reg [15:0] rx_unlock_cnt,  tx_unlock_cnt;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            mon_active     <= 1'b0;
            mon_timer      <= 16'd0;
            mon_rx_dropped <= 1'b0;
            mon_tx_dropped <= 1'b0;
            mon_rx_seen_hi <= 1'b0;
            mon_tx_seen_hi <= 1'b0;
            last_rx_lock_t <= 16'd0;
            last_tx_lock_t <= 16'd0;
            max_rx_lock_t  <= 16'd0;
            max_tx_lock_t  <= 16'd0;
            rx_unlock_cnt  <= 16'd0;
            tx_unlock_cnt  <= 16'd0;
        end else if (cmd_clear_p) begin
            last_rx_lock_t <= 16'd0;
            last_tx_lock_t <= 16'd0;
            max_rx_lock_t  <= 16'd0;
            max_tx_lock_t  <= 16'd0;
            rx_unlock_cnt  <= 16'd0;
            tx_unlock_cnt  <= 16'd0;
        end else if (cmd_stop_p) begin
            mon_active <= 1'b0;
        end else begin
            if (hop_fire_pulse && ctrl_lock_mon_en) begin
                mon_active     <= 1'b1;
                mon_timer      <= 16'd0;
                mon_rx_dropped <= 1'b0;
                mon_tx_dropped <= 1'b0;
                mon_rx_seen_hi <= 1'b0;
                mon_tx_seen_hi <= 1'b0;
            end else if (mon_active) begin
                if (mon_timer != 16'hFFFF)
                    mon_timer <= mon_timer + 16'd1;
                // Wait for AD9361 lock detect to drop low after CTRL_IN[3:1] transitions
                // before timing the rising relock edge (avoids latching pre-drop HIGH).
                if (ctrl_rx_hop_en) begin
                    if (!rx_lock_live) begin
                        mon_rx_dropped <= 1'b1;
                    end else if (mon_rx_dropped && !mon_rx_seen_hi) begin
                        mon_rx_seen_hi <= 1'b1;
                        last_rx_lock_t <= mon_timer;
                        if (mon_timer > max_rx_lock_t)
                            max_rx_lock_t <= mon_timer;
                    end
                end
                if (ctrl_tx_hop_en) begin
                    if (!tx_lock_live) begin
                        mon_tx_dropped <= 1'b1;
                    end else if (mon_tx_dropped && !mon_tx_seen_hi) begin
                        mon_tx_seen_hi <= 1'b1;
                        last_tx_lock_t <= mon_timer;
                        if (mon_timer > max_tx_lock_t)
                            max_tx_lock_t <= mon_timer;
                    end
                end
                if (guard_end_pulse) begin
                    mon_active <= 1'b0;
                    if (ctrl_rx_hop_en && !rx_lock_live && rx_unlock_cnt != 16'hFFFF)
                        rx_unlock_cnt <= rx_unlock_cnt + 16'd1;
                    if (ctrl_tx_hop_en && !tx_lock_live && tx_unlock_cnt != 16'hFFFF)
                        tx_unlock_cnt <= tx_unlock_cnt + 16'd1;
                end
            end
        end
    end

    // ------------------------------------------------------------------
    // PL SPI Master & Glitch-Free SPI MUX
    // ------------------------------------------------------------------
    reg        spi_start;
    reg        spi_is_read;
    reg [9:0]  spi_addr;
    reg [2:0]  spi_nbytes;
    reg [7:0]  spi_b0, spi_b1, spi_b2, spi_b3;
    wire       spi_busy, spi_done;
    wire [7:0] spi_rdata;
    wire       pl_spi_csn, pl_spi_sclk, pl_spi_sdo;

    ochop_spi_master u_spi (
        .clk(s_axi_aclk), .rstn(s_axi_aresetn),
        .clk_div(ctrl_spi_div),
        .start(spi_start), .is_read(spi_is_read),
        .reg_addr(spi_addr), .nbytes(spi_nbytes),
        .b0(spi_b0), .b1(spi_b1), .b2(spi_b2), .b3(spi_b3),
        .busy(spi_busy), .done(spi_done), .rdata(spi_rdata),
        .spi_csn(pl_spi_csn), .spi_sclk(pl_spi_sclk), .spi_sdo(pl_spi_sdo),
        .spi_sdi(ad9361_spi_sdi)
    );

    // SPI MUX only transitions when PL SPI master is completely idle
    reg spi_owned_by_pl;
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            spi_owned_by_pl <= 1'b0;
        end else if (!spi_busy && !spi_start) begin
            if (ctrl_spi_mux_req)
                spi_owned_by_pl <= 1'b1;
            else if (!s_armed && !s_running)
                spi_owned_by_pl <= 1'b0;
        end
    end

    assign ad9361_spi_csn  = spi_owned_by_pl ? pl_spi_csn  : ps_spi_csn;
    assign ad9361_spi_sclk = spi_owned_by_pl ? pl_spi_sclk : ps_spi_sclk;
    assign ad9361_spi_sdo  = spi_owned_by_pl ? pl_spi_sdo  : ps_spi_sdo;
    assign ps_spi_sdi      = spi_owned_by_pl ? 1'b0        : ad9361_spi_sdi;

    // ------------------------------------------------------------------
    // Preloader & GHz Trim FSM (s_axi_aclk 100 MHz domain)
    // ------------------------------------------------------------------
    localparam [3:0]
        PS_IDLE        = 4'd0,
        PS_DRAIN_WAIT  = 4'd1,
        PS_LOAD_SEQ0   = 4'd2,
        PS_LOAD_SEQ1   = 4'd3,
        PS_RD_DICT     = 4'd4,
        PS_SPI_PROF    = 4'd5,
        PS_SPI_WAIT    = 4'd6,
        PS_PUSH_DESC   = 4'd7,
        PS_RUN_IDLE    = 4'd8,
        PS_TRIM_RD     = 4'd9,
        PS_TRIM_SPI    = 4'd10,
        PS_TRIM_WAIT   = 4'd11,
        PS_TEST_WAIT   = 4'd12,
        PS_STOP_WAIT   = 4'd13;

    reg [3:0]  pst;
    reg [4:0]  drain_cnt;
    reg [15:0] seq_ptr;
    reg        seq_exhausted;
    reg [2:0]  init_cnt;
    reg        in_init_phase;
    reg [2:0]  active_slot_a;
    reg [2:0]  target_slot;

    reg [11:0] slot_rx_id  [0:7];
    reg [11:0] slot_tx_id  [0:7];
    reg        slot_trim   [0:7];

    reg [11:0] cur_rx_id, cur_tx_id;
    reg [7:0]  cur_flags;
    reg [23:0] cur_dwell;

    reg        cur_dir_tx;
    reg [2:0]  rd_idx;
    reg [7:0]  prof_b [0:15];
    reg [4:0]  prof_step;
    reg [6:0]  prev_rx_alc, prev_tx_alc;

    reg [31:0] tr_rx_w4, tr_rx_w5, tr_rx_w6;
    reg [31:0] tr_tx_w4, tr_tx_w5, tr_tx_w6, tr_tx_w7;
    reg        tx_quad_valid;
    reg [31:0] prev_tx_w4, prev_tx_w5;
    reg [3:0]  trim_step;

    reg [2:0]  pending_fires;
    reg [15:0] spi_underrun_cnt;
    reg        spi_test_busy;
    reg [7:0]  spi_test_rdata;

    wire [9:0] fl_base = cur_dir_tx ? 10'h29C : 10'h25C; // RX=0x25C, TX=0x29C
    wire [2:0] next_active_slot_a = active_slot_a + 3'd1;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            pst              <= PS_IDLE;
            drain_cnt        <= 5'd0;
            seq_ptr          <= 16'd0;
            seq_exhausted    <= 1'b0;
            init_cnt         <= 3'd0;
            in_init_phase    <= 1'b0;
            active_slot_a    <= 3'd7;
            target_slot      <= 3'd0;
            cur_rx_id        <= 12'hFFF;
            cur_tx_id        <= 12'hFFF;
            cur_flags        <= 8'd0;
            cur_dwell        <= 24'd0;
            cur_dir_tx       <= 1'b0;
            rd_idx           <= 3'd0;
            prof_step        <= 5'd0;
            prev_rx_alc      <= 7'd0;
            prev_tx_alc      <= 7'd0;
            trim_step        <= 4'd0;
            pending_fires    <= 3'd0;
            spi_underrun_cnt <= 16'd0;
            preload_ready_r  <= 1'b0;
            desc_wen         <= 1'b0;
            desc_wdata       <= 29'd0;
            b_rx_addr        <= 13'd0;
            b_tx_addr        <= 13'd0;
            b_seq_addr       <= 14'd0;
            spi_start        <= 1'b0;
            spi_is_read      <= 1'b0;
            spi_addr         <= 10'd0;
            spi_nbytes       <= 3'd1;
            spi_b0           <= 8'd0;
            spi_b1           <= 8'd0;
            spi_b2           <= 8'd0;
            spi_b3           <= 8'd0;
            spi_test_busy    <= 1'b0;
            spi_test_rdata   <= 8'd0;
            tr_rx_w4         <= 32'd0;
            tr_rx_w5         <= 32'd0;
            tr_rx_w6         <= 32'd0;
            tr_tx_w4         <= 32'd0;
            tr_tx_w5         <= 32'd0;
            tr_tx_w6         <= 32'd0;
            tr_tx_w7         <= 32'd0;
            tx_quad_valid    <= 1'b0;
            prev_tx_w4       <= 32'd0;
            prev_tx_w5       <= 32'd0;
        end else begin
            spi_start <= 1'b0;
            desc_wen  <= 1'b0;

            if (cmd_clear_p)
                spi_underrun_cnt <= 16'd0;

            if (hop_fire_pulse && (pst == PS_RUN_IDLE || pst == PS_TRIM_RD || pst == PS_TRIM_SPI ||
                                   pst == PS_TRIM_WAIT || pst == PS_LOAD_SEQ0 || pst == PS_LOAD_SEQ1 ||
                                   pst == PS_RD_DICT || pst == PS_SPI_PROF || pst == PS_SPI_WAIT ||
                                   pst == PS_PUSH_DESC) && !in_init_phase) begin
                if (pst != PS_RUN_IDLE && spi_underrun_cnt != 16'hFFFF)
                    spi_underrun_cnt <= spi_underrun_cnt + 16'd1;
                if (pending_fires != 3'd7)
                    pending_fires <= pending_fires + 3'd1;
            end

            if (cmd_stop_p) begin
                preload_ready_r <= 1'b0;
                pending_fires   <= 3'd0;
                in_init_phase   <= 1'b0;
                spi_test_busy   <= 1'b0;
                tx_quad_valid   <= 1'b0;
                if (!spi_busy && !spi_start)
                    pst <= PS_IDLE;
                else
                    pst <= PS_STOP_WAIT;
            end else begin
                case (pst)
                    PS_IDLE: begin
                        preload_ready_r <= 1'b0;
                        pending_fires   <= 3'd0;
                        if (cmd_arm_p || cmd_arm_now_p) begin
                            drain_cnt     <= 5'd20;
                            seq_ptr       <= 16'd0;
                            seq_exhausted <= 1'b0;
                            init_cnt      <= 3'd0;
                            in_init_phase <= 1'b1;
                            active_slot_a <= 3'd7;
                            target_slot   <= 3'd0;
                            prev_rx_alc   <= reg_init_alc[6:0];
                            prev_tx_alc   <= reg_init_alc[14:8];
                            tx_quad_valid <= 1'b0;
                            pst           <= PS_DRAIN_WAIT;
                        end else if (spi_test_req && spi_owned_by_pl && !spi_busy) begin
                            spi_start     <= 1'b1;
                            spi_is_read   <= spi_test_is_read;
                            spi_addr      <= spi_test_addr;
                            spi_nbytes    <= 3'd1;
                            spi_b0        <= spi_test_wdata;
                            spi_test_busy <= 1'b1;
                            pst           <= PS_TEST_WAIT;
                        end
                    end

                    PS_TEST_WAIT: begin
                        if (spi_done) begin
                            if (spi_test_busy) begin
                                spi_test_rdata <= spi_rdata;
                                spi_test_busy  <= 1'b0;
                            end
                            pst <= PS_IDLE;
                        end
                    end

                    PS_STOP_WAIT: begin
                        if (!spi_busy && !spi_start)
                            pst <= PS_IDLE;
                    end

                    PS_DRAIN_WAIT: begin
                        if (drain_cnt == 5'd0) begin
                            if (spi_owned_by_pl) begin
                                b_seq_addr <= {seq_ptr[12:0], 1'b0};
                                pst        <= PS_LOAD_SEQ0;
                            end
                        end else begin
                            drain_cnt <= drain_cnt - 5'd1;
                        end
                    end

                    PS_LOAD_SEQ0: begin
                        b_seq_addr <= {seq_ptr[12:0], 1'b1};
                        pst        <= PS_LOAD_SEQ1;
                    end

                    PS_LOAD_SEQ1: begin
                        cur_rx_id <= b_seq_q[11:0];
                        cur_tx_id <= b_seq_q[23:12];
                        cur_flags <= b_seq_q[31:24];
                        slot_rx_id[target_slot] <= b_seq_q[11:0];
                        slot_tx_id[target_slot] <= b_seq_q[23:12];
                        slot_trim[target_slot]  <= b_seq_q[25];

                        if (seq_ptr + 16'd1 >= ((reg_seq_len == 16'd0) ? 16'd1 : reg_seq_len)) begin
                            if (ctrl_loop_en)
                                seq_ptr <= 16'd0;
                            else
                                seq_exhausted <= 1'b1;
                        end else begin
                            seq_ptr <= seq_ptr + 16'd1;
                        end

                        if (ctrl_rx_hop_en && (b_seq_q[11:0] != 12'hFFF)) begin
                            cur_dir_tx <= 1'b0;
                            b_rx_addr  <= {b_seq_q[9:0], 3'd0};
                            rd_idx     <= 3'd0;
                            pst        <= PS_RD_DICT;
                        end else if (ctrl_tx_hop_en && (b_seq_q[23:12] != 12'hFFF)) begin
                            cur_dir_tx <= 1'b1;
                            b_tx_addr  <= {b_seq_q[21:12], 3'd0};
                            rd_idx     <= 3'd0;
                            pst        <= PS_RD_DICT;
                        end else begin
                            pst <= PS_PUSH_DESC;
                        end
                    end

                    PS_RD_DICT: begin
                        if (rd_idx == 3'd0 && !cur_dir_tx)
                            cur_dwell <= b_seq_q[23:0];
                        else if (rd_idx == 3'd0 && cur_dir_tx && (!ctrl_rx_hop_en || cur_rx_id == 12'hFFF))
                            cur_dwell <= b_seq_q[23:0];

                        if (rd_idx < 3'd3) begin
                            if (!cur_dir_tx) b_rx_addr <= {cur_rx_id[9:0], rd_idx + 3'd1};
                            else             b_tx_addr <= {cur_tx_id[9:0], rd_idx + 3'd1};
                        end

                        if (rd_idx >= 3'd1) begin
                            case (rd_idx)
                                3'd1: {prof_b[3],  prof_b[2],  prof_b[1],  prof_b[0]}  <= cur_dir_tx ? b_tx_q : b_rx_q;
                                3'd2: {prof_b[7],  prof_b[6],  prof_b[5],  prof_b[4]}  <= cur_dir_tx ? b_tx_q : b_rx_q;
                                3'd3: {prof_b[11], prof_b[10], prof_b[9],  prof_b[8]}  <= cur_dir_tx ? b_tx_q : b_rx_q;
                                3'd4: begin
                                    prof_b[12] <= cur_dir_tx ? b_tx_q[7:0]   : b_rx_q[7:0];
                                    prof_b[13] <= cur_dir_tx ? b_tx_q[15:8]  : b_rx_q[15:8];
                                    prof_b[14] <= cur_dir_tx ? b_tx_q[23:16] : b_rx_q[23:16];
                                    if (!cur_dir_tx) begin
                                        if (b_rx_q[31:25] == prev_rx_alc) begin
                                            prof_b[15]  <= {b_rx_q[31:25] + 7'd1, b_rx_q[24]};
                                            prev_rx_alc <= b_rx_q[31:25] + 7'd1;
                                        end else begin
                                            prof_b[15]  <= b_rx_q[31:24];
                                            prev_rx_alc <= b_rx_q[31:25];
                                        end
                                    end else begin
                                        if (b_tx_q[31:25] == prev_tx_alc) begin
                                            prof_b[15]  <= {b_tx_q[31:25] + 7'd1, b_tx_q[24]};
                                            prev_tx_alc <= b_tx_q[31:25] + 7'd1;
                                        end else begin
                                            prof_b[15]  <= b_tx_q[31:24];
                                            prev_tx_alc <= b_tx_q[31:25];
                                        end
                                    end
                                end
                                default: ;
                            endcase
                        end

                        if (rd_idx == 3'd4) begin
                            prof_step <= 5'd0;
                            pst       <= PS_SPI_PROF;
                        end else begin
                            rd_idx <= rd_idx + 3'd1;
                        end
                    end

                    PS_SPI_PROF: begin
                        spi_start   <= 1'b1;
                        spi_is_read <= 1'b0;
                        if (prof_step == 5'd0) begin
                            spi_addr   <= fl_base + 10'd1;
                            spi_nbytes <= 3'd2;
                            spi_b0     <= prof_b[0];
                            spi_b1     <= {1'b0, target_slot, 4'd0};
                        end else if (prof_step <= 5'd15) begin
                            spi_addr   <= fl_base + 10'd3;
                            spi_nbytes <= 3'd4;
                            spi_b0     <= 8'h03;
                            spi_b1     <= 8'h00;
                            spi_b2     <= prof_b[prof_step[3:0]];
                            spi_b3     <= {1'b0, target_slot, prof_step[3:0]};
                        end else if (prof_step == 5'd16) begin
                            spi_addr   <= fl_base + 10'd3;
                            spi_nbytes <= 3'd1;
                            spi_b0     <= 8'h03;
                        end else begin
                            spi_addr   <= fl_base + 10'd3;
                            spi_nbytes <= 3'd1;
                            spi_b0     <= 8'h00;
                        end
                        pst <= PS_SPI_WAIT;
                    end

                    PS_SPI_WAIT: begin
                        if (spi_done) begin
                            if (prof_step < 5'd17) begin
                                prof_step <= prof_step + 5'd1;
                                pst       <= PS_SPI_PROF;
                            end else if (!cur_dir_tx && ctrl_tx_hop_en && (cur_tx_id != 12'hFFF)) begin
                                cur_dir_tx <= 1'b1;
                                b_tx_addr  <= {cur_tx_id[9:0], 3'd0};
                                rd_idx     <= 3'd0;
                                pst        <= PS_RD_DICT;
                            end else begin
                                pst <= PS_PUSH_DESC;
                            end
                        end
                    end

                    PS_PUSH_DESC: begin
                        if (!desc_full) begin : blk_push
                            reg [23:0] dwell_raw;
                            reg [23:0] dwell_eff;
                            dwell_raw = ((!ctrl_rx_hop_en || cur_rx_id == 12'hFFF) &&
                                         (!ctrl_tx_hop_en || cur_tx_id == 12'hFFF)) ? b_seq_q[23:0] : cur_dwell;
                            dwell_eff = (dwell_raw != 24'd0) ? dwell_raw :
                                        ((reg_default_dwell >= 24'd16) ? reg_default_dwell : 24'd16);
                            desc_wen   <= 1'b1;
                            desc_wdata <= {target_slot, cur_flags[0], (dwell_raw == 24'd0), dwell_eff - 24'd1};
                            if (in_init_phase) begin
                                if (init_cnt == 3'd6 || seq_exhausted) begin
                                    in_init_phase   <= 1'b0;
                                    preload_ready_r <= 1'b1;
                                    pst             <= PS_RUN_IDLE;
                                end else begin
                                    init_cnt    <= init_cnt + 3'd1;
                                    target_slot <= target_slot + 3'd1;
                                    b_seq_addr  <= {seq_ptr[12:0], 1'b0};
                                    pst         <= PS_LOAD_SEQ0;
                                end
                            end else begin
                                pst <= PS_RUN_IDLE;
                            end
                        end
                    end

                    PS_RUN_IDLE: begin
                        if (pending_fires != 3'd0) begin
                            pending_fires <= pending_fires - 3'd1;
                            active_slot_a <= next_active_slot_a;
                            target_slot   <= active_slot_a; // vacated slot (k+7)&7 = old active_slot_a
                            if (ctrl_trim_en && slot_trim[next_active_slot_a]) begin
                                b_rx_addr <= {slot_rx_id[next_active_slot_a][9:0], 3'd4};
                                b_tx_addr <= {slot_tx_id[next_active_slot_a][9:0], 3'd4};
                                rd_idx    <= 3'd0;
                                pst       <= PS_TRIM_RD;
                            end else if (!seq_exhausted) begin
                                b_seq_addr <= {seq_ptr[12:0], 1'b0};
                                pst        <= PS_LOAD_SEQ0;
                            end
                        end else if (!s_armed && !s_running && preload_ready_r && seq_exhausted) begin
                            preload_ready_r <= 1'b0;
                            pst             <= PS_IDLE;
                        end
                    end

                    PS_TRIM_RD: begin
                        if (rd_idx < 3'd3) begin
                            b_rx_addr <= {slot_rx_id[active_slot_a][9:0], 3'd5 + rd_idx};
                            b_tx_addr <= {slot_tx_id[active_slot_a][9:0], 3'd5 + rd_idx};
                        end
                        case (rd_idx)
                            3'd1: begin tr_rx_w4 <= b_rx_q; tr_tx_w4 <= b_tx_q; end
                            3'd2: begin tr_rx_w5 <= b_rx_q; tr_tx_w5 <= b_tx_q; end
                            3'd3: begin tr_rx_w6 <= b_rx_q; tr_tx_w6 <= b_tx_q; end
                            3'd4: begin tr_tx_w7 <= b_tx_q; end
                            default: ;
                        endcase
                        if (rd_idx == 3'd4) begin
                            trim_step <= 4'd0;
                            pst       <= PS_TRIM_SPI;
                        end else begin
                            rd_idx <= rd_idx + 3'd1;
                        end
                    end

                    PS_TRIM_SPI: begin
                        case (trim_step)
                            4'd0: begin
                                if (ctrl_tx_hop_en && (slot_tx_id[active_slot_a] != 12'hFFF) && tr_tx_w7[0] &&
                                    (!tx_quad_valid || tr_tx_w4 != prev_tx_w4 || tr_tx_w5 != prev_tx_w5)) begin
                                    spi_start <= 1'b1; spi_is_read <= 1'b0;
                                    spi_addr  <= 10'h091; spi_nbytes <= 3'd4;
                                    {spi_b0, spi_b1, spi_b2, spi_b3} <= tr_tx_w4;
                                    pst <= PS_TRIM_WAIT;
                                end else trim_step <= 4'd2;
                            end
                            4'd1: begin
                                spi_start <= 1'b1; spi_is_read <= 1'b0;
                                spi_addr  <= 10'h095; spi_nbytes <= 3'd4;
                                {spi_b0, spi_b1, spi_b2, spi_b3} <= tr_tx_w5;
                                tx_quad_valid <= 1'b1;
                                prev_tx_w4    <= tr_tx_w4;
                                prev_tx_w5    <= tr_tx_w5;
                                pst <= PS_TRIM_WAIT;
                            end
                            4'd2: begin
                                if (ctrl_tx_hop_en && (slot_tx_id[active_slot_a] != 12'hFFF) && tr_tx_w7[1]) begin
                                    spi_start <= 1'b1; spi_is_read <= 1'b0;
                                    spi_addr  <= 10'h076; spi_nbytes <= 3'd4;
                                    {spi_b0, spi_b1, spi_b2, spi_b3} <= tr_tx_w6;
                                    pst <= PS_TRIM_WAIT;
                                end else trim_step <= 4'd3;
                            end
                            4'd3: begin
                                if (ctrl_rx_hop_en && (slot_rx_id[active_slot_a] != 12'hFFF) && tr_rx_w6[0]) begin
                                    spi_start <= 1'b1; spi_is_read <= 1'b0;
                                    spi_addr  <= 10'h109; spi_nbytes <= 3'd1;
                                    spi_b0    <= tr_rx_w4[7:0];
                                    pst <= PS_TRIM_WAIT;
                                end else trim_step <= 4'd5;
                            end
                            4'd4: begin
                                spi_start <= 1'b1; spi_is_read <= 1'b0;
                                spi_addr  <= 10'h10C; spi_nbytes <= 3'd1;
                                spi_b0    <= tr_rx_w4[15:8];
                                pst <= PS_TRIM_WAIT;
                            end
                            4'd5: begin
                                if (ctrl_rx_hop_en && (slot_rx_id[active_slot_a] != 12'hFFF) && tr_rx_w6[1]) begin
                                    spi_start <= 1'b1; spi_is_read <= 1'b0;
                                    spi_addr  <= 10'h173; spi_nbytes <= 3'd4;
                                    {spi_b0, spi_b1, spi_b2, spi_b3} <= tr_rx_w5;
                                    pst <= PS_TRIM_WAIT;
                                end else trim_step <= 4'd6;
                            end
                            default: begin
                                if (!seq_exhausted) begin
                                    b_seq_addr <= {seq_ptr[12:0], 1'b0};
                                    pst        <= PS_LOAD_SEQ0;
                                end else begin
                                    pst <= PS_RUN_IDLE;
                                end
                            end
                        endcase
                    end

                    PS_TRIM_WAIT: begin
                        if (spi_done) begin
                            trim_step <= trim_step + 4'd1;
                            pst       <= PS_TRIM_SPI;
                        end
                    end

                    default: pst <= PS_IDLE;
                endcase
            end
        end
    end

    // ------------------------------------------------------------------
    // AXI4-Lite Register Write Logic
    // ------------------------------------------------------------------
    function [31:0] apply_strb;
        input [31:0] old_v;
        input [31:0] new_v;
        input [3:0]  strb;
        integer k;
        begin
            apply_strb = old_v;
            for (k = 0; k < 4; k = k + 1)
                if (strb[k]) apply_strb[k*8 +: 8] = new_v[k*8 +: 8];
        end
    endfunction

    wire [31:0] next_ctrl_word = apply_strb({8'd0, reg_ctrl}, write_data, write_strb);
    wire [31:0] next_mem_ctrl  = apply_strb({14'd0, reg_mem_addr, reg_mem_sel}, write_data, write_strb);

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            reg_ctrl          <= 24'h04_00_3E; // div=4(25MHz), blank=1, trim=1, loop=1, tx=1, rx=1, mux=0
            reg_start_lo      <= 32'd0;
            reg_start_hi      <= 32'd0;
            reg_default_dwell <= 24'd3072;
            reg_guard_ticks   <= 16'd768;
            reg_trig_lead     <= 16'd0;
            reg_seq_len       <= 16'd1;
            reg_init_alc      <= 16'd0;
            reg_mem_sel       <= 2'd0;
            reg_mem_addr      <= 16'd0;
            cmd_arm_p         <= 1'b0;
            cmd_arm_now_p     <= 1'b0;
            cmd_stop_p        <= 1'b0;
            cmd_clear_p       <= 1'b0;
            rcfg_pend         <= 1'b0;
            rcfg_arm          <= 1'b0;
            rcfg_arm_now      <= 1'b0;
            rcfg_stop         <= 1'b0;
            rcfg_clear        <= 1'b0;
            rcfg_upd_timing   <= 1'b0;
            ax_upd_req_seq    <= 2'd0;
            mem_wr_en         <= 1'b0;
            mem_wr_sel        <= 2'd0;
            mem_wr_addr       <= 16'd0;
            mem_wr_data       <= 32'd0;
            spi_test_req      <= 1'b0;
            spi_test_is_read  <= 1'b0;
            spi_test_addr     <= 10'd0;
            spi_test_wdata    <= 8'd0;
            write_addr        <= 12'd0;
            write_data        <= 32'd0;
            write_strb        <= 4'd0;
            addr_pending      <= 1'b0;
            data_pending      <= 1'b0;
            s_axi_bvalid      <= 1'b0;
            s_axi_bresp       <= 2'b00;
        end else begin
            cmd_arm_p     <= 1'b0;
            cmd_arm_now_p <= 1'b0;
            cmd_stop_p    <= 1'b0;
            cmd_clear_p   <= 1'b0;
            mem_wr_en     <= 1'b0;
            spi_test_req  <= 1'b0;

            if (rcfg_send) begin
                rcfg_pend       <= 1'b0;
                rcfg_arm        <= 1'b0;
                rcfg_arm_now    <= 1'b0;
                rcfg_stop       <= 1'b0;
                rcfg_clear      <= 1'b0;
                rcfg_upd_timing <= 1'b0;
            end

            if (s_axi_awready && s_axi_awvalid) begin
                write_addr   <= s_axi_awaddr;
                addr_pending <= 1'b1;
            end
            if (s_axi_wready && s_axi_wvalid) begin
                write_data   <= s_axi_wdata;
                write_strb   <= s_axi_wstrb;
                data_pending <= 1'b1;
            end
            if (s_axi_bvalid && s_axi_bready)
                s_axi_bvalid <= 1'b0;

            if (addr_pending && data_pending && !s_axi_bvalid) begin
                addr_pending <= 1'b0;
                data_pending <= 1'b0;
                s_axi_bvalid <= 1'b1;
                s_axi_bresp  <= 2'b00;
                case (write_addr)
                    12'h008: begin
                        reg_ctrl  <= next_ctrl_word[23:0];
                        rcfg_pend <= 1'b1;
                    end
                    12'h00C: begin
                        if (write_strb[0]) begin
                            if (write_data[1]) begin
                                cmd_stop_p      <= 1'b1;
                                rcfg_stop       <= 1'b1;
                                rcfg_arm        <= 1'b0;
                                rcfg_arm_now    <= 1'b0;
                                rcfg_upd_timing <= 1'b0;
                                rcfg_pend       <= 1'b1;
                            end else if (write_data[0] || write_data[3]) begin
                                cmd_arm_p       <= write_data[0];
                                cmd_arm_now_p   <= write_data[3];
                                rcfg_arm        <= 1'b1;
                                rcfg_arm_now    <= write_data[3];
                                rcfg_upd_timing <= 1'b0;
                                rcfg_pend       <= 1'b1;
                            end else if (write_data[4]) begin
                                rcfg_upd_timing <= 1'b1;
                                rcfg_pend       <= 1'b1;
                                ax_upd_req_seq  <= ax_upd_req_seq + 2'd1;
                            end
                            if (write_data[2]) begin
                                cmd_clear_p <= 1'b1;
                                rcfg_clear  <= 1'b1;
                                rcfg_pend   <= 1'b1;
                            end
                        end
                    end
                    12'h014: reg_start_lo      <= apply_strb(reg_start_lo, write_data, write_strb);
                    12'h018: reg_start_hi      <= apply_strb(reg_start_hi, write_data, write_strb);
                    12'h01C: reg_default_dwell <= apply_strb({8'd0, reg_default_dwell}, write_data, write_strb);
                    12'h020: reg_guard_ticks   <= apply_strb({16'd0, reg_guard_ticks}, write_data, write_strb);
                    12'h024: reg_trig_lead     <= apply_strb({16'd0, reg_trig_lead}, write_data, write_strb);
                    12'h028: reg_seq_len       <= apply_strb({16'd0, reg_seq_len}, write_data, write_strb);
                    12'h02C: reg_init_alc      <= apply_strb({16'd0, reg_init_alc}, write_data, write_strb);
                    12'h048: begin
                        reg_mem_sel  <= next_mem_ctrl[1:0];
                        reg_mem_addr <= next_mem_ctrl[17:2];
                    end
                    12'h04C: begin
                        mem_wr_en    <= 1'b1;
                        mem_wr_sel   <= reg_mem_sel;
                        mem_wr_addr  <= reg_mem_addr;
                        mem_wr_data  <= write_data;
                        reg_mem_addr <= reg_mem_addr + 16'd1;
                    end
                    12'h050: begin
                        spi_test_req     <= 1'b1;
                        spi_test_is_read <= write_data[31];
                        spi_test_addr    <= write_data[25:16];
                        spi_test_wdata   <= write_data[7:0];
                    end
                    default: s_axi_bresp <= 2'b10;
                endcase
            end

            if (mem_rd_stage == 2'd2)
                reg_mem_addr <= reg_mem_addr + 16'd1;
        end
    end

    // ------------------------------------------------------------------
    // AXI4-Lite Register Read Logic
    // ------------------------------------------------------------------
    reg [31:0] hop_cnt_hi_latch;
    reg [31:0] eff_time_hi_latch, eff_hop_hi_latch;
    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_rvalid      <= 1'b0;
            s_axi_rdata       <= 32'd0;
            s_axi_rresp       <= 2'b00;
            mem_rd_stage      <= 2'd0;
            mem_rd_sel_q      <= 2'd0;
            hop_cnt_hi_latch  <= 32'd0;
            eff_time_hi_latch <= 32'd0;
            eff_hop_hi_latch  <= 32'd0;
        end else begin
            if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;

            if (mem_rd_stage == 2'd1) begin
                mem_rd_stage <= 2'd2;
            end else if (mem_rd_stage == 2'd2) begin
                mem_rd_stage <= 2'd0;
                s_axi_rvalid <= 1'b1;
                s_axi_rresp  <= 2'b00;
                case (mem_rd_sel_q)
                    2'd0: s_axi_rdata <= mem_rd_rx_q;
                    2'd1: s_axi_rdata <= mem_rd_tx_q;
                    2'd2: s_axi_rdata <= mem_rd_seq_q;
                    default: s_axi_rdata <= 32'd0;
                endcase
            end else if (s_axi_arready && s_axi_arvalid) begin
                if (s_axi_araddr == 12'h04C) begin
                    mem_rd_sel_q <= reg_mem_sel;
                    mem_rd_stage <= 2'd1;
                end else begin
                    s_axi_rvalid <= 1'b1;
                    s_axi_rresp  <= 2'b00;
                    case (s_axi_araddr)
                        12'h000: s_axi_rdata <= ID;
                        12'h004: s_axi_rdata <= VERSION;
                        12'h008: s_axi_rdata <= {8'd0, reg_ctrl};
                        12'h00C: s_axi_rdata <= 32'd0;
                        12'h010: s_axi_rdata <= {seq_ptr, pst, s_upd_pending, s_active_slot,
                                                 tx_lock_live, rx_lock_live, s_time_valid,
                                                 spi_owned_by_pl, spi_busy, preload_ready_r,
                                                 s_running, s_armed};
                        12'h014: s_axi_rdata <= reg_start_lo;
                        12'h018: s_axi_rdata <= reg_start_hi;
                        12'h01C: s_axi_rdata <= {8'd0, reg_default_dwell};
                        12'h020: s_axi_rdata <= {16'd0, reg_guard_ticks};
                        12'h024: s_axi_rdata <= {16'd0, reg_trig_lead};
                        12'h028: s_axi_rdata <= {16'd0, reg_seq_len};
                        12'h02C: s_axi_rdata <= {16'd0, reg_init_alc};
                        12'h030: begin
                            s_axi_rdata      <= s_hop_count[31:0];
                            hop_cnt_hi_latch <= s_hop_count[63:32];
                        end
                        12'h034: s_axi_rdata <= hop_cnt_hi_latch;
                        12'h038: s_axi_rdata <= {s_radio_underrun, spi_underrun_cnt};
                        12'h03C: s_axi_rdata <= {tx_unlock_cnt, rx_unlock_cnt};
                        12'h040: s_axi_rdata <= {max_tx_lock_t, max_rx_lock_t};
                        12'h044: s_axi_rdata <= {last_tx_lock_t, last_rx_lock_t};
                        12'h048: s_axi_rdata <= {14'd0, reg_mem_addr, reg_mem_sel};
                        12'h050: s_axi_rdata <= 32'd0;
                        12'h054: s_axi_rdata <= {spi_test_busy, 23'd0, spi_test_rdata};
                        12'h058: s_axi_rdata <= {16'd8192, 16'd1024};
                        12'h05C: begin
                            s_axi_rdata       <= s_eff_time[31:0];
                            eff_time_hi_latch <= s_eff_time[63:32];
                        end
                        12'h060: s_axi_rdata <= eff_time_hi_latch;
                        12'h064: begin
                            s_axi_rdata      <= s_eff_hop[31:0];
                            eff_hop_hi_latch <= s_eff_hop[63:32];
                        end
                        12'h068: s_axi_rdata <= eff_hop_hi_latch;
                        default: begin
                            s_axi_rdata <= 32'd0;
                            s_axi_rresp <= 2'b10;
                        end
                    endcase
                end
            end
        end
    end
endmodule

`default_nettype wire
