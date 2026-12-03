`timescale 1ns / 1ps
`default_nettype none

// Radio-clock (l_clk, up to 245.76 MHz) cycle-exact hop trigger & guard engine.
// Consumes preloaded hop descriptors from ochop_afifo ({slot[2:0], blank_full, dwell_m1[23:0]}).
// Uses a 1-entry registered prefetch stage, registered dwell_is_zero / seq_at_last flags,
// and a pipelined hop_inc_r pulse so 245.76 MHz setup timing closes with comfortable margin.
module ochop_radio_sched (
    input  wire        radio_clk,
    input  wire        radio_rstn,
    input  wire [63:0] time_now,
    input  wire        time_valid,
    input  wire        sample_strobe,

    // Synchronized control word from AXI domain (via ochop_hold_xfer)
    input  wire        cfg_pulse,
    input  wire        cfg_arm,
    input  wire        cfg_arm_now,
    input  wire        cfg_stop,
    input  wire        cfg_clear,
    input  wire        cfg_upd_timing,
    input  wire [1:0]  cfg_upd_seq,
    input  wire        cfg_loop_en,
    input  wire        cfg_blank_en,
    input  wire        cfg_manual_en,
    input  wire [3:0]  cfg_manual_val,
    input  wire [63:0] cfg_start_time,
    input  wire [23:0] cfg_default_dwell,
    input  wire [15:0] cfg_guard_ticks,
    input  wire [15:0] cfg_seq_len,

    // Preloader ready level (synced from s_axi_aclk)
    input  wire        preload_ready_in,

    // Hop descriptor FIFO (read side in radio_clk)
    input  wire        desc_empty,
    input  wire [28:0] desc_rdata, // [28:26] slot, [25] blank_full, [24] use_def, [23:0] dwell_m1
    output reg         desc_ren,

    // Hardware outputs (registered)
    output reg  [3:0]  ctrl_in_out,
    output reg         tx_blank_out,
    output reg         hop_fire_tog,
    output reg         guard_end_tog,
    output reg         armed_out,
    output reg         running_out,
    output reg  [2:0]  active_slot_out,
    output reg  [63:0] hop_count_out,
    output reg  [15:0] radio_underrun_out,
    output reg  [1:0]  upd_ack_seq_out,
    output reg  [63:0] eff_time_out,
    output reg  [63:0] eff_hop_out
);
    (* ASYNC_REG = "TRUE", SHREG_EXTRACT = "NO" *) reg [2:0] pre_rdy_s;
    always @(posedge radio_clk or negedge radio_rstn) begin
        if (!radio_rstn) pre_rdy_s <= 3'd0;
        else             pre_rdy_s <= {pre_rdy_s[1:0], preload_ready_in};
    end
    wire preload_ready = pre_rdy_s[2];

    // Latched run configuration in radio_clk domain
    reg [63:0] r_start_time;
    reg [23:0] r_default_dwell_m1;
    reg [15:0] r_guard_ticks;
    reg [15:0] r_seq_len_m1;
    reg        r_loop_en;
    reg        r_blank_en;
    reg        r_arm_now;
    reg        r_manual_en;
    reg [3:0]  r_manual_val;

    // 2-stage pipelined 64-bit start time comparator for 245.76 MHz closure
    reg cmp_hi_gt, cmp_hi_eq, cmp_lo_ge;
    reg time_valid_r;
    reg start_trig_ok;
    always @(posedge radio_clk or negedge radio_rstn) begin
        if (!radio_rstn) begin
            cmp_hi_gt     <= 1'b0;
            cmp_hi_eq     <= 1'b0;
            cmp_lo_ge     <= 1'b0;
            time_valid_r  <= 1'b0;
            start_trig_ok <= 1'b0;
        end else begin
            cmp_hi_gt     <= (time_now[63:32] > r_start_time[63:32]);
            cmp_hi_eq     <= (time_now[63:32] == r_start_time[63:32]);
            cmp_lo_ge     <= (time_now[31:0]  >= r_start_time[31:0]);
            time_valid_r  <= time_valid;
            start_trig_ok <= (cfg_pulse && (cfg_arm || cfg_stop)) ? 1'b0 :
                             (r_arm_now || (time_valid_r && (cmp_hi_gt || (cmp_hi_eq && cmp_lo_ge))));
        end
    end

    // Registered 1-entry prefetch stage (breaks desc_fifo distributed RAM -> dwell_cnt path)
    reg        pf_valid;
    reg [2:0]  pf_slot;
    reg        pf_blank;
    reg        pf_use_def;
    reg [23:0] pf_dwell_m1;

    reg        r_upd_pending;
    reg [23:0] r_pending_dwell_m1;
    reg [15:0] r_pending_guard;
    reg [1:0]  r_upd_req_seq;

    reg [23:0] dwell_cnt;
    reg        dwell_is_zero;
    reg [15:0] guard_cnt;
    reg        cur_blank_full;
    reg [15:0] seq_rem;
    reg        seq_at_last;
    reg        hop_inc_r;
    (* MAX_FANOUT = 24 *) reg eff_cap_r;
    (* MAX_FANOUT = 24 *) reg eff_clr_r;
    reg        eff_ack_r;
    reg [1:0]  eff_ack_seq_r;
    reg [63:0] time_now_d1;

    wire [23:0] cfg_dwell_m1_w = (cfg_default_dwell >= 24'd16) ? (cfg_default_dwell - 24'd1) : 24'd15;

    always @(posedge radio_clk or negedge radio_rstn) begin
        if (!radio_rstn) begin
            r_start_time       <= 64'd0;
            r_default_dwell_m1 <= 24'd3071;
            r_guard_ticks      <= 16'd768;
            r_seq_len_m1       <= 16'd0;
            r_loop_en          <= 1'b0;
            r_blank_en         <= 1'b1;
            r_arm_now          <= 1'b0;
            r_manual_en        <= 1'b0;
            r_manual_val       <= 4'd0;
            pf_valid           <= 1'b0;
            pf_slot            <= 3'd0;
            pf_blank           <= 1'b0;
            pf_use_def         <= 1'b1;
            pf_dwell_m1        <= 24'd3071;
            r_upd_pending      <= 1'b0;
            r_pending_dwell_m1 <= 24'd3071;
            r_pending_guard    <= 16'd768;
            r_upd_req_seq      <= 2'd0;
            dwell_cnt          <= 24'd0;
            dwell_is_zero      <= 1'b1;
            guard_cnt          <= 16'd0;
            cur_blank_full     <= 1'b0;
            seq_rem            <= 16'd0;
            seq_at_last        <= 1'b1;
            hop_inc_r          <= 1'b0;
            eff_cap_r          <= 1'b0;
            eff_clr_r          <= 1'b0;
            eff_ack_r          <= 1'b0;
            eff_ack_seq_r      <= 2'd0;
            time_now_d1        <= 64'd0;
            desc_ren           <= 1'b0;
            ctrl_in_out        <= 4'hE; // Parked at slot 7 (CTRL_IN[3:1]=3'd7) so Hop 0 (slot 0) always toggles
            tx_blank_out       <= 1'b0;
            hop_fire_tog       <= 1'b0;
            guard_end_tog      <= 1'b0;
            armed_out          <= 1'b0;
            running_out        <= 1'b0;
            active_slot_out    <= 3'd7;
            hop_count_out      <= 64'd0;
            radio_underrun_out <= 16'd0;
            upd_ack_seq_out    <= 2'd0;
            eff_time_out       <= 64'd0;
            eff_hop_out        <= 64'd0;
        end else begin
            desc_ren    <= 1'b0;
            hop_inc_r   <= 1'b0;
            eff_cap_r   <= 1'b0;
            eff_clr_r   <= 1'b0;
            eff_ack_r   <= 1'b0;
            time_now_d1 <= time_now;
            if (eff_clr_r) begin
                eff_time_out    <= 64'd0;
                eff_hop_out     <= 64'd0;
                upd_ack_seq_out <= eff_ack_seq_r;
            end else if (eff_cap_r) begin
                eff_time_out    <= time_now_d1;
                eff_hop_out     <= hop_count_out;
                upd_ack_seq_out <= eff_ack_seq_r;
            end else if (eff_ack_r) begin
                upd_ack_seq_out <= eff_ack_seq_r;
            end

            if (cfg_pulse && cfg_clear)
                hop_count_out <= 64'd0;
            else if (hop_inc_r)
                hop_count_out <= hop_count_out + 64'd1;

            if (cfg_pulse) begin
                r_manual_en  <= cfg_manual_en;
                r_manual_val <= cfg_manual_val;
                if (cfg_clear) begin
                    hop_inc_r          <= 1'b0;
                    radio_underrun_out <= 16'd0;
                end
                if (!cfg_stop && !cfg_arm && cfg_upd_timing) begin
                    if (running_out || (armed_out && preload_ready && sample_strobe && pf_valid &&
                                        start_trig_ok)) begin
                        r_pending_dwell_m1 <= cfg_dwell_m1_w;
                        r_pending_guard    <= cfg_guard_ticks;
                        r_upd_pending      <= 1'b1;
                        r_upd_req_seq      <= cfg_upd_seq;
                    end else begin
                        r_default_dwell_m1 <= cfg_dwell_m1_w;
                        r_guard_ticks      <= cfg_guard_ticks;
                        r_upd_pending      <= 1'b0;
                        eff_clr_r          <= 1'b1;
                        eff_ack_seq_r      <= cfg_upd_seq;
                    end
                end
            end

            if (cfg_pulse && cfg_stop) begin
                armed_out       <= 1'b0;
                running_out     <= 1'b0;
                pf_valid        <= 1'b0;
                r_upd_pending   <= 1'b0;
                eff_ack_r       <= 1'b1;
                eff_ack_seq_r   <= cfg_upd_seq;
                tx_blank_out    <= 1'b0;
                guard_cnt       <= 16'd0;
                dwell_cnt       <= 24'd0;
                dwell_is_zero   <= 1'b1;
                seq_at_last     <= 1'b1;
                cur_blank_full  <= 1'b0;
                ctrl_in_out     <= cfg_manual_en ? cfg_manual_val : 4'hE;
                active_slot_out <= 3'd7;
            end else if (cfg_pulse && cfg_arm) begin
                r_start_time       <= cfg_start_time;
                r_default_dwell_m1 <= cfg_dwell_m1_w;
                r_guard_ticks      <= cfg_guard_ticks;
                r_seq_len_m1       <= (cfg_seq_len <= 16'd1) ? 16'd0 : (cfg_seq_len - 16'd1);
                r_loop_en          <= cfg_loop_en;
                r_blank_en         <= cfg_blank_en;
                r_arm_now          <= cfg_arm_now;
                r_upd_pending      <= 1'b0;
                eff_clr_r          <= 1'b1;
                eff_ack_seq_r      <= cfg_upd_seq;
                armed_out          <= 1'b1;
                running_out        <= 1'b0;
                pf_valid           <= 1'b0;
                dwell_is_zero      <= 1'b1;
                seq_rem            <= 16'd0;
                seq_at_last        <= (cfg_seq_len <= 16'd1);
                ctrl_in_out        <= 4'hE; // Park at slot 7 (CTRL_IN[3:1]=3'd7) before Hop 0
                active_slot_out    <= 3'd7;
                tx_blank_out       <= 1'b0;
            end else if (armed_out && !running_out) begin
                // Prefetch first descriptor as soon as available in FIFO
                if (!pf_valid && !desc_empty && !desc_ren) begin
                    desc_ren    <= 1'b1;
                    pf_slot     <= desc_rdata[28:26];
                    pf_blank    <= desc_rdata[25];
                    pf_use_def  <= desc_rdata[24];
                    pf_dwell_m1 <= desc_rdata[23:0];
                    pf_valid    <= 1'b1;
                end
                // Wait for preloader to finish Slots 0..6 and for trigger time
                if (preload_ready && sample_strobe && start_trig_ok) begin
                    if (pf_valid) begin
                        pf_valid        <= 1'b0;
                        armed_out       <= 1'b0;
                        running_out     <= 1'b1;
                        ctrl_in_out     <= {pf_slot, 1'b0}; // AD9361 uses CTRL_IN[3:1] for Fastlock profile 0..7
                        active_slot_out <= pf_slot;
                        cur_blank_full  <= pf_blank;
                        dwell_cnt       <= pf_use_def ? r_default_dwell_m1 : pf_dwell_m1;
                        dwell_is_zero   <= pf_use_def ? 1'b0 : (pf_dwell_m1 == 24'd0);
                        guard_cnt       <= r_guard_ticks;
                        tx_blank_out    <= r_blank_en && ((r_guard_ticks != 16'd0) || pf_blank);
                        hop_inc_r       <= 1'b1;
                        seq_rem         <= r_seq_len_m1;
                        seq_at_last     <= (r_seq_len_m1 == 16'd0);
                        hop_fire_tog    <= ~hop_fire_tog;
                    end else begin
                        if (radio_underrun_out != 16'hFFFF)
                            radio_underrun_out <= radio_underrun_out + 16'd1;
                    end
                end
            end else if (running_out) begin
                // Keep 1-entry prefetch stage filled between hop edges
                if (!pf_valid && !desc_empty && !desc_ren) begin
                    desc_ren    <= 1'b1;
                    pf_slot     <= desc_rdata[28:26];
                    pf_blank    <= desc_rdata[25];
                    pf_use_def  <= desc_rdata[24];
                    pf_dwell_m1 <= desc_rdata[23:0];
                    pf_valid    <= 1'b1;
                end

                if (sample_strobe) begin
                    // Guard window countdown
                    if (guard_cnt != 16'd0) begin
                        if (guard_cnt == 16'd1) begin
                            guard_cnt     <= 16'd0;
                            guard_end_tog <= ~guard_end_tog;
                            tx_blank_out  <= r_blank_en && cur_blank_full;
                        end else begin
                            guard_cnt    <= guard_cnt - 16'd1;
                            tx_blank_out <= r_blank_en;
                        end
                    end else begin
                        tx_blank_out <= r_blank_en && cur_blank_full;
                    end

                    // Dwell window countdown & next-hop trigger (all CE conditions are single FFs)
                    if (!dwell_is_zero) begin
                        dwell_cnt     <= dwell_cnt - 24'd1;
                        dwell_is_zero <= (dwell_cnt == 24'd1);
                    end else begin
                        if (r_loop_en || !seq_at_last) begin
                            if (pf_valid) begin : blk_next_hop
                                reg [23:0] next_def_dwell_m1;
                                reg [15:0] next_guard;
                                next_def_dwell_m1 = r_upd_pending ? r_pending_dwell_m1 : r_default_dwell_m1;
                                next_guard        = r_upd_pending ? r_pending_guard    : r_guard_ticks;
                                pf_valid          <= 1'b0;
                                ctrl_in_out       <= {pf_slot, 1'b0};
                                active_slot_out   <= pf_slot;
                                cur_blank_full    <= pf_blank;
                                dwell_cnt         <= pf_use_def ? next_def_dwell_m1 : pf_dwell_m1;
                                dwell_is_zero     <= pf_use_def ? 1'b0 : (pf_dwell_m1 == 24'd0);
                                guard_cnt         <= next_guard;
                                tx_blank_out      <= r_blank_en && ((next_guard != 16'd0) || pf_blank);
                                hop_inc_r         <= 1'b1;
                                if (r_upd_pending) begin
                                    r_default_dwell_m1 <= r_pending_dwell_m1;
                                    r_guard_ticks      <= r_pending_guard;
                                    r_upd_pending      <= 1'b0;
                                    eff_cap_r          <= 1'b1;
                                    eff_ack_seq_r      <= r_upd_req_seq;
                                end
                                if (seq_at_last) begin
                                    seq_rem     <= r_seq_len_m1;
                                    seq_at_last <= (r_seq_len_m1 == 16'd0);
                                end else begin
                                    seq_rem     <= seq_rem - 16'd1;
                                    seq_at_last <= (seq_rem == 16'd1);
                                end
                                hop_fire_tog    <= ~hop_fire_tog;
                            end else begin
                                // Descriptor FIFO underrun: hold current slot for one default dwell
                                if (radio_underrun_out != 16'hFFFF)
                                    radio_underrun_out <= radio_underrun_out + 16'd1;
                                if (r_upd_pending) begin
                                    r_default_dwell_m1 <= r_pending_dwell_m1;
                                    r_guard_ticks      <= r_pending_guard;
                                    r_upd_pending      <= 1'b0;
                                    eff_cap_r          <= 1'b1;
                                    eff_ack_seq_r      <= r_upd_req_seq;
                                    dwell_cnt          <= r_pending_dwell_m1;
                                end else begin
                                    dwell_cnt          <= r_default_dwell_m1;
                                end
                                dwell_is_zero <= 1'b0;
                            end
                        end else begin
                            // Finite sequence completed cleanly
                            running_out    <= 1'b0;
                            pf_valid       <= 1'b0;
                            tx_blank_out   <= 1'b0;
                            cur_blank_full <= 1'b0;
                            guard_cnt      <= 16'd0;
                            dwell_is_zero  <= 1'b1;
                            if (r_upd_pending) begin
                                r_upd_pending   <= 1'b0;
                                eff_ack_r       <= 1'b1;
                                eff_ack_seq_r   <= r_upd_req_seq;
                            end
                        end
                    end
                end
            end else begin
                // Idle: drain any residual hop descriptors left from a previous STOP
                pf_valid      <= 1'b0;
                dwell_is_zero <= 1'b1;
                tx_blank_out  <= 1'b0;
                if (!desc_empty && !desc_ren)
                    desc_ren <= 1'b1;
                if (r_manual_en)
                    ctrl_in_out <= r_manual_val;
            end
        end
    end
endmodule

`default_nettype wire
