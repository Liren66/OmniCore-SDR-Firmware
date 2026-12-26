/* Ultra-wideband FDD 10k+ hops/s frequency hopping engine (OC_HOP_ENGINE_AXI 1.0).
 *
 * Pre-calibrates arbitrary RX/TX frequency dictionaries (up to 1024 RX + 1024 TX
 * channels across 47 MHz - 6.2 GHz) and cyclic sequences (up to 8192 steps) into PL
 * Block RAM, then hands SPI and CTRL_IN[3:0] to OC_HOP_ENGINE_AXI for sample-exact
 * hardware hopping without PS or Host intervention.
 */
#include "sdr_hop.h"
#include "sdr_control.h"
#include "sdr_correction.h"
#include "sdr_runtime.h"
#include "console.h"
#include "ad9361_api.h"
#include "ad9361.h"
#include "ch32h417_irq.h"
#include "xparameters.h"
#include "xil_io.h"
#include "util.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef XPAR_OC_HOP_ENGINE_AXI_0_BASEADDR
#define HOP_BASE XPAR_OC_HOP_ENGINE_AXI_0_BASEADDR
#else
#define HOP_BASE 0x43C40000U
#endif

#define HOP_ID 0x4F434850U /* "OCHP" */

#define R_ID             0x000U
#define R_VERSION        0x004U
#define R_CTRL           0x008U
#define R_CMD            0x00CU
#define R_STATUS         0x010U
#define R_START_LO       0x014U
#define R_START_HI       0x018U
#define R_DEFAULT_DWELL  0x01CU
#define R_GUARD_TICKS    0x020U
#define R_TRIG_LEAD      0x024U
#define R_SEQ_LEN        0x028U
#define R_INIT_ALC       0x02CU
#define R_HOP_CNT_LO     0x030U
#define R_HOP_CNT_HI     0x034U
#define R_UNDERRUN_CNT   0x038U
#define R_UNLOCK_CNT     0x03CU
#define R_LOCK_TIME_MAX  0x040U
#define R_LOCK_TIME_LAST 0x044U
#define R_MEM_CTRL       0x048U
#define R_MEM_DATA       0x04CU
#define R_SPI_TEST_CMD   0x050U
#define R_SPI_TEST_STAT  0x054U
#define R_CAP_INFO       0x058U
#define R_EFF_TIME_LO    0x05CU
#define R_EFF_TIME_HI    0x060U
#define R_EFF_HOP_LO     0x064U
#define R_EFF_HOP_HI     0x068U

#define CTRL_SPI_MUX_PL   (1U << 0)
#define CTRL_RX_HOP_EN    (1U << 1)
#define CTRL_TX_HOP_EN    (1U << 2)
#define CTRL_LOOP_EN      (1U << 3)
#define CTRL_TRIM_EN      (1U << 4)
#define CTRL_BLANK_TX_EN  (1U << 5)
#define CTRL_MANUAL_EN    (1U << 6)
#define CTRL_LOCK_MON_EN  (1U << 7)
#define CTRL_SPI_DIV(d)   (((uint32_t)(d) & 0xFFU) << 16)

#define CMD_ARM           (1U << 0)
#define CMD_STOP          (1U << 1)
#define CMD_CLEAR_STATS   (1U << 2)
#define CMD_ARM_NOW       (1U << 3)
#define CMD_UPDATE_TIMING (1U << 4)

#define ST_ARMED          (1U << 0)
#define ST_RUNNING        (1U << 1)
#define ST_PRELOAD_READY  (1U << 2)
#define ST_SPI_BUSY       (1U << 3)
#define ST_SPI_OWNED_PL   (1U << 4)
#define ST_TIME_VALID     (1U << 5)
#define ST_RX_LOCK_LIVE   (1U << 6)
#define ST_TX_LOCK_LIVE   (1U << 7)
#define ST_TIMING_PENDING (1U << 11)

#define HOP_MAX_DICT 1024U
#define HOP_MAX_SEQ  8192U
#define HOP_SKIP_ID  0xFFFU

/* Host-facing arm flags (matching och.h OCH_HOP_*) */
#define HFLAG_LOOP       (1U << 0)
#define HFLAG_TRIM_GHZ   (1U << 1)
#define HFLAG_BLANK_TX   (1U << 2)
#define HFLAG_LOCK_MON   (1U << 3)
#define HFLAG_ARM_NOW    (1U << 4)
#define HFLAG_RX_EN      (1U << 5)
#define HFLAG_TX_EN      (1U << 6)

typedef struct {
    uint64_t freq_hz;
    int32_t  gain_or_atten; /* RX: gain_dB; TX: atten_mdB */
    uint8_t  has_raw;
    uint8_t  calibrated;
    uint32_t raw[8];        /* 32-byte BRAM dictionary entry */
} HopChan;

typedef struct {
    uint16_t rx_id;
    uint16_t tx_id;
    uint32_t dwell_ticks;
    uint8_t  flags;
} HopStep;

typedef struct {
    uint32_t token;
    unsigned active_tx;
    unsigned rx_n, tx_n, seq_n;
    unsigned committed;
    unsigned calibrated;
    uint32_t crc;
    HopChan  rx[HOP_MAX_DICT];
    HopChan  tx[HOP_MAX_DICT];
    HopStep  seq[HOP_MAX_SEQ];
} HopTable;

static HopTable hop_tbl;
static unsigned hop_present;
static unsigned hop_running;
static unsigned hop_spi_pl;
static uint32_t hop_version;
static uint32_t hop_active_flags;
static uint32_t hop_sample_rate;

/* Saved pre-hop RF state so hop_stop! restores normal operation cleanly */
static uint64_t saved_rx_lo, saved_tx_lo;
static uint8_t  saved_gc[2], saved_auto_cal;
static uint8_t  saved_ctrl_ptr, saved_ctrl_en, saved_tpc_imm;
static uint8_t  saved_pinctrl[2];
static unsigned saved_valid;

static uint32_t rd(uint32_t off) { return Xil_In32(HOP_BASE + off); }
static void wr(uint32_t off, uint32_t v) { Xil_Out32(HOP_BASE + off, v); }

static const char *skip_ws(const char *p)
{
    while (*p == ' ' || *p == '\t') ++p;
    return p;
}

static const char *parse_u64(const char *p, uint64_t *v)
{
    uint64_t x = 0;
    const char *s;
    p = skip_ws(p);
    s = p;
    while (*p >= '0' && *p <= '9') {
        uint64_t d = (uint64_t)(*p - '0');
        if (x > (UINT64_MAX - d) / 10U) return 0;
        x = x * 10U + d;
        ++p;
    }
    if (p == s) return 0;
    *v = x;
    return p;
}

static const char *parse_i64(const char *p, int64_t *v)
{
    int neg = 0;
    uint64_t u;
    p = skip_ws(p);
    if (*p == '-') { neg = 1; ++p; }
    p = parse_u64(p, &u);
    if (!p || u > (uint64_t)INT64_MAX) return 0;
    *v = neg ? -(int64_t)u : (int64_t)u;
    return p;
}

static int at_end(const char *p)
{
    p = skip_ws(p);
    return *p == 0 || *p == '\r' || *p == '\n';
}

static uint32_t crc32_update(uint32_t crc, const void *data, size_t len)
{
    const uint8_t *b = (const uint8_t *)data;
    size_t i, k;
    for (i = 0; i < len; ++i) {
        crc ^= b[i];
        for (k = 0; k < 8; ++k)
            crc = (crc >> 1) ^ ((crc & 1U) ? 0xEDB88320U : 0U);
    }
    return crc;
}

static void u64_str(uint64_t v, char *buf)
{
    char tmp[24];
    unsigned n = 0, i;
    do {
        tmp[n++] = (char)('0' + (unsigned)(v % 10U));
        v /= 10U;
    } while (v && n < sizeof(tmp));
    for (i = 0; i < n; ++i) buf[i] = tmp[n - 1 - i];
    buf[n] = 0;
}

static int hex_nibble(char c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static int parse_hex32bytes(const char *s, uint32_t out[8])
{
    unsigned i, j;
    uint8_t b[32];
    s = skip_ws(s);
    for (i = 0; i < 32; ++i) {
        int hi = hex_nibble(s[i * 2]), lo = hex_nibble(s[i * 2 + 1]);
        if (hi < 0 || lo < 0) return -1;
        b[i] = (uint8_t)((hi << 4) | lo);
    }
    for (j = 0; j < 8; ++j) {
        out[j] = (uint32_t)b[j * 4] | ((uint32_t)b[j * 4 + 1] << 8) |
                 ((uint32_t)b[j * 4 + 2] << 16) | ((uint32_t)b[j * 4 + 3] << 24);
    }
    return at_end(s + 64) ? 0 : -1;
}

static uint32_t compute_table_crc(const HopTable *t)
{
    uint32_t crc = 0xFFFFFFFFU;
    unsigned i;
    uint32_t hdr[3] = { t->rx_n, t->tx_n, t->seq_n };
    crc = crc32_update(crc, hdr, sizeof(hdr));
    for (i = 0; i < t->rx_n; ++i) {
        uint32_t rec[3] = {
            (uint32_t)(t->rx[i].freq_hz & 0xFFFFFFFFU),
            (uint32_t)(t->rx[i].freq_hz >> 32),
            (uint32_t)t->rx[i].gain_or_atten
        };
        crc = crc32_update(crc, rec, sizeof(rec));
        if (t->rx[i].has_raw)
            crc = crc32_update(crc, t->rx[i].raw, 32);
    }
    for (i = 0; i < t->tx_n; ++i) {
        uint32_t rec[3] = {
            (uint32_t)(t->tx[i].freq_hz & 0xFFFFFFFFU),
            (uint32_t)(t->tx[i].freq_hz >> 32),
            (uint32_t)t->tx[i].gain_or_atten
        };
        crc = crc32_update(crc, rec, sizeof(rec));
        if (t->tx[i].has_raw)
            crc = crc32_update(crc, t->tx[i].raw, 32);
    }
    for (i = 0; i < t->seq_n; ++i) {
        uint32_t rec[3] = {
            (uint32_t)t->seq[i].rx_id | ((uint32_t)t->seq[i].tx_id << 16),
            t->seq[i].dwell_ticks,
            t->seq[i].flags
        };
        crc = crc32_update(crc, rec, sizeof(rec));
    }
    return crc ^ 0xFFFFFFFFU;
}

/* Safely release SPI MUX back to PS */
static void release_spi_to_ps(void)
{
    uint64_t end;
    uint32_t c;
    if (!hop_present) return;
    wr(R_CMD, CMD_STOP);
    c = rd(R_CTRL) & ~CTRL_SPI_MUX_PL;
    wr(R_CTRL, c);
    end = CH32H417_IrqNowUs() + 50000U;
    while (rd(R_STATUS) & (ST_RUNNING | ST_ARMED | ST_SPI_BUSY | ST_SPI_OWNED_PL)) {
        if (CH32H417_IrqNowUs() > end) break;
    }
    hop_spi_pl = (rd(R_STATUS) & ST_SPI_OWNED_PL) != 0U;
    hop_running = 0;
    hop_active_flags = 0;
}

void sdr_hop_init(void)
{
    uint32_t id = rd(R_ID);
    hop_present = (id == HOP_ID);
    hop_running = 0;
    hop_spi_pl = 0;
    hop_active_flags = 0;
    hop_sample_rate = 0;
    memset(&hop_tbl, 0, sizeof(hop_tbl));
    saved_valid = 0;
    if (!hop_present) return;
    hop_version = rd(R_VERSION);
    release_spi_to_ps();
    wr(R_CMD, CMD_CLEAR_STATS);
}

unsigned sdr_hop_capable(void) { return hop_present; }
unsigned sdr_hop_active(void) { return hop_present && hop_running; }
unsigned sdr_hop_spi_owned_by_pl(void) { return hop_present && hop_spi_pl; }

void sdr_hop_print_capabilities(void)
{
    if (!hop_present) {
        console_print("hop_capabilities hop=0\n");
        return;
    }
    uint32_t cap = rd(R_CAP_INFO);
    console_print("hop_capabilities hop=1 max_dict=%u max_seq=%u version=0x%08lx hot_timing=%u\n",
                  (unsigned)(cap & 0xFFFFU), (unsigned)(cap >> 16), (unsigned long)hop_version,
                  (unsigned)(hop_version >= 0x00010001U));
}

static void fastlock_exit_hw(struct ad9361_rf_phy *phy, bool tx)
{
    uint32_t offs = tx ? (REG_TX_FAST_LOCK_SETUP - REG_RX_FAST_LOCK_SETUP) : 0U;
    int32_t v;
    if (!phy) return;
    ad9361_spi_write(phy->spi, REG_RX_FAST_LOCK_SETUP + offs, 0);
    v = ad9361_spi_read(phy->spi, REG_RX_FORCE_ALC + offs);
    if (v >= 0) {
        int32_t t1 = ad9361_spi_read(phy->spi, REG_RX_FORCE_VCO_TUNE_1 + offs);
        ad9361_spi_write(phy->spi, REG_RX_FORCE_ALC + offs, (uint32_t)v | FORCE_ALC_ENABLE);
        if (t1 >= 0) ad9361_spi_write(phy->spi, REG_RX_FORCE_VCO_TUNE_1 + offs, (uint32_t)t1 | FORCE_VCO_TUNE);
        ad9361_spi_write(phy->spi, REG_RX_FORCE_ALC + offs, (uint32_t)v & ~FORCE_ALC_ENABLE);
        if (t1 >= 0) ad9361_spi_write(phy->spi, REG_RX_FORCE_VCO_TUNE_1 + offs, (uint32_t)t1 & ~FORCE_VCO_TUNE);
    }
    v = ad9361_spi_read(phy->spi, tx ? REG_TX_PFD_CONFIG : REG_RX_PFD_CONFIG);
    if (v >= 0)
        ad9361_spi_write(phy->spi, tx ? REG_TX_PFD_CONFIG : REG_RX_PFD_CONFIG,
                         (uint32_t)v & ~BYPASS_LD_SYNTH);
    v = ad9361_spi_read(phy->spi, REG_ENSM_CONFIG_2);
    if (v >= 0)
        ad9361_spi_write(phy->spi, REG_ENSM_CONFIG_2,
                         (uint32_t)v & ~(tx ? TX_SYNTH_READY_MASK : RX_SYNTH_READY_MASK));
    phy->fastlock.current_profile[tx] = 0;
}

static int find_gain_idx_in_band(struct ad9361_rf_phy *phy, uint32_t band, int32_t gain_db)
{
    uint32_t i;
    int32_t best = 0, best_err = 10000;
    for (i = 0; i < phy->gt_info[band].max_index; ++i) {
        int32_t g = phy->gt_info[band].abs_gain_tbl[i];
        int32_t err = g > gain_db ? (g - gain_db) : (gain_db - g);
        if (err < best_err) {
            best_err = err;
            best = (int32_t)i;
        }
    }
    return best;
}

static uint32_t band_of_freq(struct ad9361_rf_phy *phy, uint64_t freq)
{
    uint32_t i;
    for (i = 0; phy->gt_info[i].tab != NULL; ++i) {
        if ((phy->pdata->split_gt == phy->gt_info[i].split_table) &&
            (phy->gt_info[i].start < freq) && (freq <= phy->gt_info[i].end))
            return i;
    }
    return 0;
}

/* Programs custom multi-band gain table rows into AD9361 so any GHz hop only needs
 * a 1-byte register write to 0x109 / 0x10C! */
static int program_unified_mgc_table(struct ad9361_rf_phy *phy,
                                     const uint8_t (*rows)[3], unsigned num_rows)
{
    unsigned i;
    int32_t ret;
    if (num_rows == 0 || num_rows > 76U) return -1;
    ret = ad9361_spi_write(phy->spi, REG_MAX_LMT_FULL_GAIN, num_rows - 1U);
    ret |= ad9361_spi_write(phy->spi, REG_GAIN_TABLE_CONFIG,
                            START_GAIN_TABLE_CLOCK | RECEIVER_SELECT(3));
    if (ret < 0) return -1;
    for (i = 0; i < num_rows; ++i) {
        ret |= ad9361_spi_write(phy->spi, REG_GAIN_TABLE_ADDRESS, i);
        ret |= ad9361_spi_write(phy->spi, REG_GAIN_TABLE_WRITE_DATA1, rows[i][0]);
        ret |= ad9361_spi_write(phy->spi, REG_GAIN_TABLE_WRITE_DATA2, rows[i][1]);
        ret |= ad9361_spi_write(phy->spi, REG_GAIN_TABLE_WRITE_DATA3, rows[i][2]);
        ret |= ad9361_spi_write(phy->spi, REG_GAIN_TABLE_CONFIG,
                                START_GAIN_TABLE_CLOCK | WRITE_GAIN_TABLE | RECEIVER_SELECT(3));
        ret |= ad9361_spi_write(phy->spi, REG_GAIN_TABLE_READ_DATA1, 0);
        ret |= ad9361_spi_write(phy->spi, REG_GAIN_TABLE_READ_DATA1, 0);
        if (ret < 0) {
            ad9361_spi_write(phy->spi, REG_GAIN_TABLE_CONFIG, 0);
            return -1;
        }
    }
    ad9361_spi_write(phy->spi, REG_GAIN_TABLE_CONFIG, START_GAIN_TABLE_CLOCK | RECEIVER_SELECT(3));
    ad9361_spi_write(phy->spi, REG_GAIN_TABLE_READ_DATA1, 0);
    ad9361_spi_write(phy->spi, REG_GAIN_TABLE_READ_DATA1, 0);
    ad9361_spi_write(phy->spi, REG_GAIN_TABLE_CONFIG, 0);
    phy->current_table = 0xFFFFFFFFU; /* force normal reload on exit */
    return 0;
}

static void write_dict_to_bram(unsigned sel, unsigned count, const HopChan *ch)
{
    unsigned i, w;
    wr(R_MEM_CTRL, sel & 3U);
    for (i = 0; i < count; ++i) {
        for (w = 0; w < 8; ++w)
            wr(R_MEM_DATA, ch[i].raw[w]);
    }
}

static void write_seq_to_bram(unsigned count, const HopStep *seq)
{
    unsigned i;
    wr(R_MEM_CTRL, 2U);
    for (i = 0; i < count; ++i) {
        uint32_t w0 = ((uint32_t)(seq[i].rx_id & 0xFFFU)) |
                      (((uint32_t)(seq[i].tx_id & 0xFFFU)) << 12) |
                      ((uint32_t)seq[i].flags << 24);
        uint32_t w1 = seq[i].dwell_ticks & 0xFFFFFFU;
        wr(R_MEM_DATA, w0);
        wr(R_MEM_DATA, w1);
    }
}

static uint32_t pack_le32(const uint8_t *b)
{
    return (uint32_t)b[0] | ((uint32_t)b[1] << 8) |
           ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24);
}

static int calibrate_and_load_bram(void)
{
    struct ad9361_rf_phy *phy = ad9361_phy;
    unsigned i, j;
    int need_rx_cal = 0, need_tx_cal = 0;
    uint8_t prof[16];
    /* Unified MGC Gain Table: deduplicated (band, orig_idx) pairs -> unified row 0..75 */
    uint8_t mgc_rows[76][3];
    uint32_t mgc_band[76];
    uint8_t mgc_orig_idx[76];
    unsigned mgc_count = 0;
    uint8_t rx_unified_idx[HOP_MAX_DICT];

    /* TX Quad anchor cache (every 60 MHz) */
    uint64_t anchor_freq[128];
    uint32_t anchor_w4[128], anchor_w5[128];
    unsigned anchor_count = 0;

    uint8_t orig_auto_cal;
    uint64_t orig_rx_lo = 0, orig_tx_lo = 0;
    int32_t rc = 0;

    if (!hop_present) return sdr_command_error("hop_unsupported_fpga", -1);
    if (!sdr_state.rf_ready || !phy) return sdr_command_error("rf_not_ready", -1);
    if (phy->oc_122m_active || !phy->pdata->rx2tx2)
        return sdr_command_error("hop_unsupported_in_overclock_1r1t", -1);
    if (hop_spi_pl) return sdr_command_error("hop_already_active", -1);
    if (!hop_tbl.committed || hop_tbl.seq_n == 0)
        return sdr_command_error("hop_table_not_committed", -1);

    for (i = 0; i < hop_tbl.rx_n; ++i)
        if (!hop_tbl.rx[i].has_raw) { need_rx_cal = 1; break; }
    for (i = 0; i < hop_tbl.tx_n; ++i)
        if (!hop_tbl.tx[i].has_raw) { need_tx_cal = 1; break; }

    /* Save current LO & auto_cal */
    ad9361_get_rx_lo_freq(phy, &orig_rx_lo);
    ad9361_get_tx_lo_freq(phy, &orig_tx_lo);
    orig_auto_cal = phy->auto_cal_en;

    /* 1. Build unified multi-band MGC Gain Table for all RX channels */
    if (hop_tbl.rx_n > 0) {
        for (i = 0; i < hop_tbl.rx_n; ++i) {
            uint32_t b = band_of_freq(phy, hop_tbl.rx[i].freq_hz);
            int32_t gidx = find_gain_idx_in_band(phy, b, hop_tbl.rx[i].gain_or_atten);
            unsigned found = mgc_count;
            for (j = 0; j < mgc_count; ++j) {
                if (mgc_band[j] == b && mgc_orig_idx[j] == (uint8_t)gidx) {
                    found = j;
                    break;
                }
            }
            if (found == mgc_count) {
                if (mgc_count >= 76U)
                    return sdr_command_error("hop_too_many_unique_rx_gain_band_pairs", -1);
                mgc_band[mgc_count] = b;
                mgc_orig_idx[mgc_count] = (uint8_t)gidx;
                mgc_rows[mgc_count][0] = phy->gt_info[b].tab[gidx][0];
                mgc_rows[mgc_count][1] = phy->gt_info[b].tab[gidx][1];
                mgc_rows[mgc_count][2] = phy->gt_info[b].tab[gidx][2];
                ++mgc_count;
            }
            rx_unified_idx[i] = (uint8_t)found;
        }
        if (program_unified_mgc_table(phy, mgc_rows, mgc_count) < 0)
            return sdr_command_error("hop_gain_table_program", -1);
    }

    /* 2. Calibrate RX channels if not pre-supplied raw */
    if (need_rx_cal) {
        phy->auto_cal_en = false;
        for (i = 0; i < hop_tbl.rx_n; ++i) {
            uint8_t iq_b[4];
            if (hop_tbl.rx[i].has_raw) {
                hop_tbl.rx[i].raw[4] = (uint32_t)rx_unified_idx[i] | ((uint32_t)rx_unified_idx[i] << 8);
                hop_tbl.rx[i].calibrated = 1;
                continue;
            }
            rc = ad9361_set_rx_lo_freq(phy, hop_tbl.rx[i].freq_hz);
            if (rc < 0) goto cal_fail;
            rc = ad9361_rx_fastlock_store(phy, 0);
            if (rc < 0) goto cal_fail;
            rc = ad9361_rx_fastlock_save(phy, 0, prof);
            if (rc < 0) goto cal_fail;
            for (j = 0; j < 4; ++j) {
                hop_tbl.rx[i].raw[j] = pack_le32(&prof[j * 4]);
                iq_b[j] = (uint8_t)ad9361_spi_read(phy->spi, REG_RX1_INPUT_A_PHASE_CORR + j);
            }
            hop_tbl.rx[i].raw[4] = (uint32_t)rx_unified_idx[i] | ((uint32_t)rx_unified_idx[i] << 8);
            hop_tbl.rx[i].raw[5] = pack_le32(iq_b);
            hop_tbl.rx[i].raw[6] = 0x00000001U; /* enable RX MGC index trim */
            hop_tbl.rx[i].raw[7] = 0U;
            hop_tbl.rx[i].calibrated = 1;
        }
    } else {
        for (i = 0; i < hop_tbl.rx_n; ++i) {
            /* Update unified gain slot into raw[4] in case raw came from host cache */
            hop_tbl.rx[i].raw[4] = (uint32_t)rx_unified_idx[i] | ((uint32_t)rx_unified_idx[i] << 8);
            hop_tbl.rx[i].calibrated = 1;
        }
    }

    /* 3. Calibrate TX channels (with 60 MHz anchor TX Quad Cal) */
    if (need_tx_cal) {
        for (i = 0; i < hop_tbl.tx_n; ++i) {
            uint64_t f = hop_tbl.tx[i].freq_hz;
            unsigned best_a = anchor_count;
            uint64_t best_d = 60000001ULL;
            uint32_t att_steps;
            if (hop_tbl.tx[i].has_raw) {
                hop_tbl.tx[i].calibrated = 1;
                continue;
            }

            for (j = 0; j < anchor_count; ++j) {
                uint64_t d = f > anchor_freq[j] ? (f - anchor_freq[j]) : (anchor_freq[j] - f);
                if (d < best_d) { best_d = d; best_a = j; }
            }
            phy->auto_cal_en = false;
            rc = ad9361_set_tx_lo_freq(phy, f);
            if (rc < 0) goto cal_fail;

            if (best_a == anchor_count && anchor_count < 128U) {
                uint8_t qb[8];
                rc = ad9361_do_calib_run(phy, TX_QUAD_CAL, -1);
                if (rc < 0) goto cal_fail;
                for (j = 0; j < 8; ++j)
                    qb[j] = (uint8_t)ad9361_spi_read(phy->spi, REG_TX1_OUT_1_PHASE_CORR + j);
                anchor_freq[anchor_count] = f;
                anchor_w4[anchor_count] = pack_le32(&qb[0]);
                anchor_w5[anchor_count] = pack_le32(&qb[4]);
                best_a = anchor_count++;
            }

            rc = ad9361_tx_fastlock_store(phy, 0);
            if (rc < 0) goto cal_fail;
            rc = ad9361_tx_fastlock_save(phy, 0, prof);
            if (rc < 0) goto cal_fail;

            for (j = 0; j < 4; ++j)
                hop_tbl.tx[i].raw[j] = pack_le32(&prof[j * 4]);
            hop_tbl.tx[i].raw[4] = (best_a < anchor_count) ? anchor_w4[best_a] : 0U;
            hop_tbl.tx[i].raw[5] = (best_a < anchor_count) ? anchor_w5[best_a] : 0U;
            att_steps = (uint32_t)hop_tbl.tx[i].gain_or_atten / 250U;
            if (att_steps > 359U) att_steps = 359U;
            hop_tbl.tx[i].raw[6] = ((att_steps & 0xFFU)) | (((att_steps >> 8) & 0xFFU) << 8) |
                                   ((att_steps & 0xFFU) << 16) | (((att_steps >> 8) & 0xFFU) << 24);
            hop_tbl.tx[i].raw[7] = (best_a < anchor_count) ? 0x00000003U : 0x00000002U;
            hop_tbl.tx[i].calibrated = 1;
        }
    } else {
        for (i = 0; i < hop_tbl.tx_n; ++i)
            hop_tbl.tx[i].calibrated = 1;
    }

    /* Restore original LO and auto_cal, then exit fastlock slot 0 */
    fastlock_exit_hw(phy, false);
    fastlock_exit_hw(phy, true);
    phy->auto_cal_en = orig_auto_cal;
    if (orig_rx_lo) ad9361_set_rx_lo_freq(phy, orig_rx_lo);
    if (orig_tx_lo) ad9361_set_tx_lo_freq(phy, orig_tx_lo);

    /* Write dictionaries and sequence to PL BRAMs */
    if (hop_tbl.rx_n) write_dict_to_bram(0U, hop_tbl.rx_n, hop_tbl.rx);
    if (hop_tbl.tx_n) write_dict_to_bram(1U, hop_tbl.tx_n, hop_tbl.tx);
    write_seq_to_bram(hop_tbl.seq_n, hop_tbl.seq);
    hop_tbl.calibrated = 1;

    console_print("hop_cal=ok rx_ch=%u tx_ch=%u seq=%u mgc_rows=%u tx_anchors=%u\n",
                  hop_tbl.rx_n, hop_tbl.tx_n, hop_tbl.seq_n, mgc_count, anchor_count);
    return 0;

cal_fail:
    fastlock_exit_hw(phy, false);
    fastlock_exit_hw(phy, true);
    phy->auto_cal_en = orig_auto_cal;
    return sdr_command_error("hop_cal_rf_failed", (int)rc);
}

static int validate_hop_timing_ticks(uint32_t dwell_ticks, uint32_t guard_ticks, uint32_t flags,
                                     uint32_t rate, const char **err_out)
{
    if (dwell_ticks < 16U || dwell_ticks > 0xFFFFFFU) {
        if (err_out) *err_out = "hop_invalid_dwell_range";
        return -1;
    }
    if (guard_ticks >= dwell_ticks || guard_ticks > 65535U) {
        if (err_out) *err_out = "hop_invalid_guard_range";
        return -1;
    }
    if (rate > 0U) {
        uint32_t min_us = ((flags & HFLAG_RX_EN) && (flags & HFLAG_TX_EN)) ? 100U : 50U;
        uint64_t min_ticks = ((uint64_t)rate * min_us) / 1000000ULL;
        uint64_t max_ticks = ((uint64_t)rate * 100000ULL + 500000ULL) / 1000000ULL;
        uint64_t max_guard = ((uint64_t)rate * 1000ULL + 999999ULL) / 1000000ULL;
        if (min_ticks < 16ULL) min_ticks = 16ULL;
        if (max_ticks > 0xFFFFFFULL) max_ticks = 0xFFFFFFULL;
        if (max_guard > 65535ULL) max_guard = 65535ULL;
        if ((uint64_t)dwell_ticks < min_ticks || (uint64_t)dwell_ticks > max_ticks) {
            if (err_out) *err_out = "hop_invalid_dwell_range";
            return -1;
        }
        if ((uint64_t)guard_ticks > max_guard) {
            if (err_out) *err_out = "hop_invalid_guard_range";
            return -1;
        }
    }
    return 0;
}

static uint32_t current_sample_rate_safe(void)
{
    uint32_t rate = 0;
    if (hop_spi_pl)
        return hop_sample_rate;
    if (ad9361_phy && sdr_state.rf_ready && ad9361_get_rx_sampling_freq(ad9361_phy, &rate) >= 0)
        return rate;
    return hop_sample_rate;
}

static int hop_arm_hw(uint64_t start_ticks, unsigned arm_now, uint32_t dwell_ticks,
                      uint32_t guard_ticks, uint32_t flags, uint32_t spi_div)
{
    struct ad9361_rf_phy *phy = ad9361_phy;
    uint8_t slot7_rx[16], slot7_tx[16];
    uint32_t ctrl = CTRL_SPI_MUX_PL;
    uint32_t stat, test_r, init_alc = 0, cur_rate = 0;
    const char *timing_err = NULL;
    uint64_t end;

    if (!hop_present) return sdr_command_error("hop_unsupported_fpga", -1);
    if (!sdr_state.rf_ready || !phy) return sdr_command_error("rf_not_ready", -1);
    if (phy->oc_122m_active || !phy->pdata->rx2tx2)
        return sdr_command_error("hop_unsupported_in_overclock_1r1t", -1);
    if (!hop_tbl.calibrated) return sdr_command_error("hop_not_calibrated_run_hop_cal", -1);
    if (hop_running) return sdr_command_error("hop_already_armed_or_running", -1);
    if (spi_div < 3U || spi_div > 64U)
        return sdr_command_error("hop_invalid_spi_div_use_3..64", -1);
    if (ad9361_get_rx_sampling_freq(phy, &cur_rate) < 0) cur_rate = 0U;
    if (validate_hop_timing_ticks(dwell_ticks, guard_ticks, flags, cur_rate, &timing_err) < 0)
        return sdr_command_error(timing_err ? timing_err : "hop_invalid_dwell_or_guard", -1);
    hop_sample_rate = cur_rate;

    /* Save pre-hop RF configuration */
    ad9361_get_rx_lo_freq(phy, &saved_rx_lo);
    ad9361_get_tx_lo_freq(phy, &saved_tx_lo);
    saved_gc[0] = phy->agc_mode[0];
    saved_gc[1] = phy->agc_mode[1];
    saved_auto_cal = phy->auto_cal_en;
    saved_pinctrl[0] = phy->pdata->trx_fastlock_pinctrl_en[0];
    saved_pinctrl[1] = phy->pdata->trx_fastlock_pinctrl_en[1];
    saved_ctrl_ptr = (uint8_t)ad9361_spi_read(phy->spi, REG_CTRL_OUTPUT_POINTER);
    saved_ctrl_en  = (uint8_t)ad9361_spi_read(phy->spi, REG_CTRL_OUTPUT_ENABLE);
    saved_tpc_imm  = (uint8_t)ad9361_spi_read(phy->spi, REG_TX2_DIG_ATTEN);
    saved_valid = 1;

    /* Set MGC, freeze tracking, configure CTRL_OUT6/7 as RX/TX PLL Lock */
    ad9361_set_rx_gain_control_mode(phy, 0, RF_GAIN_MGC);
    ad9361_set_rx_gain_control_mode(phy, 1, RF_GAIN_MGC);
    ad9361_tracking_control(phy, false, false, false);
    ad9361_spi_write(phy->spi, REG_CTRL_OUTPUT_POINTER, 0x01); /* PLL Lock bits on CTRL_OUT[7:5] */
    ad9361_spi_write(phy->spi, REG_CTRL_OUTPUT_ENABLE, 0xFF);
    if (flags & HFLAG_TRIM_GHZ) {
        ad9361_spi_write(phy->spi, REG_TX2_DIG_ATTEN, saved_tpc_imm | IMMEDIATELY_UPDATE_TPC_ATTEN);
        ad9361_spi_write(phy->spi, REG_TX_FORCE_BITS,
                         FORCE_OUT_1_TX1_PHASE_GAIN | FORCE_OUT_1_TX2_PHASE_GAIN |
                         FORCE_OUT_1_TX1_OFFSET | FORCE_OUT_1_TX2_OFFSET);
    }

    /* Park AD9361 Fastlock on Slot 7 with PIN_SELECT=1 so Hop 0 (Slot 0) triggers cleanly */
    phy->pdata->trx_fastlock_pinctrl_en[0] = (flags & HFLAG_RX_EN) != 0U;
    phy->pdata->trx_fastlock_pinctrl_en[1] = (flags & HFLAG_TX_EN) != 0U;
    if ((flags & HFLAG_RX_EN) && hop_tbl.rx_n > 0) {
        ad9361_rx_fastlock_store(phy, 7);
        ad9361_rx_fastlock_save(phy, 7, slot7_rx);
        ad9361_rx_fastlock_recall(phy, 7);
        init_alc |= ((uint32_t)(slot7_rx[15] >> 1) & 0x7FU);
    }
    if ((flags & HFLAG_TX_EN) && hop_tbl.tx_n > 0) {
        ad9361_tx_fastlock_store(phy, 7);
        ad9361_tx_fastlock_save(phy, 7, slot7_tx);
        ad9361_tx_fastlock_recall(phy, 7);
        init_alc |= (((uint32_t)(slot7_tx[15] >> 1) & 0x7FU) << 8);
    }

    /* Program OC_HOP_ENGINE_AXI registers and hand SPI to PL */
    if (flags & HFLAG_RX_EN)    ctrl |= CTRL_RX_HOP_EN;
    if (flags & HFLAG_TX_EN)    ctrl |= CTRL_TX_HOP_EN;
    if (flags & HFLAG_LOOP)     ctrl |= CTRL_LOOP_EN;
    if (flags & HFLAG_TRIM_GHZ) ctrl |= CTRL_TRIM_EN;
    if (flags & HFLAG_BLANK_TX) ctrl |= CTRL_BLANK_TX_EN;
    if (flags & HFLAG_LOCK_MON) ctrl |= CTRL_LOCK_MON_EN;
    ctrl |= CTRL_SPI_DIV(spi_div);

    wr(R_START_LO, (uint32_t)(start_ticks & 0xFFFFFFFFU));
    wr(R_START_HI, (uint32_t)(start_ticks >> 32));
    wr(R_DEFAULT_DWELL, dwell_ticks & 0xFFFFFFU);
    wr(R_GUARD_TICKS, guard_ticks & 0xFFFFU);
    wr(R_TRIG_LEAD, 0U);
    wr(R_SEQ_LEN, hop_tbl.seq_n & 0xFFFFU);
    wr(R_INIT_ALC, init_alc);
    wr(R_CTRL, ctrl);
    wr(R_CMD, CMD_CLEAR_STATS);

    end = CH32H417_IrqNowUs() + 10000U;
    while (!(rd(R_STATUS) & ST_SPI_OWNED_PL)) {
        if (CH32H417_IrqNowUs() > end) {
            release_spi_to_ps();
            return sdr_command_error("hop_spi_mux_timeout", -1);
        }
    }
    hop_spi_pl = 1;

    /* Quick PL SPI link sanity check before ARM (read AD9361 Product ID 0x037) */
    wr(R_SPI_TEST_CMD, (1U << 31) | (0x037U << 16));
    end = CH32H417_IrqNowUs() + 5000U;
    while ((test_r = rd(R_SPI_TEST_STAT)) & (1U << 31)) {
        if (CH32H417_IrqNowUs() > end) break;
    }
    if ((test_r & 0xFFU) != 0x0AU) {
        release_spi_to_ps();
        fastlock_exit_hw(phy, false);
        fastlock_exit_hw(phy, true);
        return sdr_command_error("hop_pl_spi_verify_failed", (int)(test_r & 0xFFU));
    }

    /* ARM hardware preloader & scheduler */
    wr(R_CMD, arm_now ? CMD_ARM_NOW : CMD_ARM);
    end = CH32H417_IrqNowUs() + 20000U;
    for (;;) {
        stat = rd(R_STATUS);
        if (stat & ST_PRELOAD_READY) break;
        if (CH32H417_IrqNowUs() > end) {
            release_spi_to_ps();
            fastlock_exit_hw(phy, false);
            fastlock_exit_hw(phy, true);
            return sdr_command_error("hop_preload_timeout", -1);
        }
    }
    hop_running = 1;
    hop_active_flags = flags;
    console_print("hop_arm=ok armed=%u running=%u preload_ready=%u spi_div=%lu seq_len=%u\n",
                  !!(stat & ST_ARMED), !!(stat & ST_RUNNING), !!(stat & ST_PRELOAD_READY),
                  (unsigned long)spi_div, hop_tbl.seq_n);
    return 0;
}

static int hop_stop_hw(void)
{
    struct ad9361_rf_phy *phy = ad9361_phy;
    uint32_t underrun, unlock, lock_max;
    uint64_t hops;
    char hbuf[24];

    if (!hop_present) return sdr_command_error("hop_unsupported_fpga", -1);
    hops = (uint64_t)rd(R_HOP_CNT_LO) | ((uint64_t)rd(R_HOP_CNT_HI) << 32);
    underrun = rd(R_UNDERRUN_CNT);
    unlock = rd(R_UNLOCK_CNT);
    lock_max = rd(R_LOCK_TIME_MAX);

    release_spi_to_ps();

    if (phy && sdr_state.rf_ready) {
        fastlock_exit_hw(phy, false);
        fastlock_exit_hw(phy, true);
        if (saved_valid) {
            phy->pdata->trx_fastlock_pinctrl_en[0] = saved_pinctrl[0];
            phy->pdata->trx_fastlock_pinctrl_en[1] = saved_pinctrl[1];
            phy->auto_cal_en = saved_auto_cal;
            ad9361_spi_write(phy->spi, REG_TX_FORCE_BITS, 0);
            ad9361_spi_write(phy->spi, REG_TX2_DIG_ATTEN, saved_tpc_imm);
            ad9361_spi_write(phy->spi, REG_CTRL_OUTPUT_POINTER, saved_ctrl_ptr);
            ad9361_spi_write(phy->spi, REG_CTRL_OUTPUT_ENABLE, saved_ctrl_en);
            if (saved_rx_lo) ad9361_set_rx_lo_freq(phy, saved_rx_lo);
            if (saved_tx_lo) ad9361_set_tx_lo_freq(phy, saved_tx_lo);
            ad9361_set_rx_gain_control_mode(phy, 0, saved_gc[0]);
            ad9361_set_rx_gain_control_mode(phy, 1, saved_gc[1]);
            sdr_correction_restore();
            saved_valid = 0;
        }
    }
    u64_str(hops, hbuf);
    console_print("hop_stop=ok completed_hops=%s spi_underruns=%lu radio_underruns=%lu rx_unlocks=%lu tx_unlocks=%lu max_rx_lock_10ns=%lu max_tx_lock_10ns=%lu\n",
                  hbuf, (unsigned long)(underrun & 0xFFFFU), (unsigned long)(underrun >> 16),
                  (unsigned long)(unlock & 0xFFFFU), (unsigned long)(unlock >> 16),
                  (unsigned long)(lock_max & 0xFFFFU), (unsigned long)(lock_max >> 16));
    return 0;
}

static void print_status(void)
{
    uint32_t st, underrun, unlock, lmax, llast, ctrl;
    uint64_t hops;
    char hbuf[24];
    if (!hop_present) {
        console_print("hop_status capable=0\n");
        return;
    }
    st = rd(R_STATUS);
    ctrl = rd(R_CTRL);
    hops = (uint64_t)rd(R_HOP_CNT_LO) | ((uint64_t)rd(R_HOP_CNT_HI) << 32);
    underrun = rd(R_UNDERRUN_CNT);
    unlock = rd(R_UNLOCK_CNT);
    lmax = rd(R_LOCK_TIME_MAX);
    llast = rd(R_LOCK_TIME_LAST);
    hop_running = (st & (ST_ARMED | ST_RUNNING)) != 0U;
    hop_spi_pl = (st & ST_SPI_OWNED_PL) != 0U;
    u64_str(hops, hbuf);
    console_print(
        "hop_status capable=1 armed=%u running=%u preload_ready=%u spi_busy=%u spi_pl=%u time_valid=%u rx_lock=%u tx_lock=%u active_slot=%u pst=%u seq_ptr=%u completed_hops=%s spi_underruns=%lu radio_underruns=%lu rx_unlocks=%lu tx_unlocks=%lu max_rx_lock_10ns=%lu max_tx_lock_10ns=%lu last_rx_lock_10ns=%lu last_tx_lock_10ns=%lu spi_div=%lu\n",
        !!(st & ST_ARMED), !!(st & ST_RUNNING), !!(st & ST_PRELOAD_READY), !!(st & ST_SPI_BUSY),
        !!(st & ST_SPI_OWNED_PL), !!(st & ST_TIME_VALID), !!(st & ST_RX_LOCK_LIVE), !!(st & ST_TX_LOCK_LIVE),
        (unsigned)((st >> 8) & 7U), (unsigned)((st >> 12) & 0xFU), (unsigned)(st >> 16),
        hbuf, (unsigned long)(underrun & 0xFFFFU), (unsigned long)(underrun >> 16),
        (unsigned long)(unlock & 0xFFFFU), (unsigned long)(unlock >> 16),
        (unsigned long)(lmax & 0xFFFFU), (unsigned long)(lmax >> 16),
        (unsigned long)(llast & 0xFFFFU), (unsigned long)(llast >> 16),
        (unsigned long)((ctrl >> 16) & 0xFFU));
}

int sdr_hop_execute(const char *line)
{
    const char *p;
    uint64_t a, b, c, d, e;
    int64_t sg;

#define IS(cmd) (!strncmp(line, cmd, sizeof(cmd) - 1) && (p = line + sizeof(cmd) - 1))
    if (IS("hop_status?")) {
        print_status();
        return 1;
    }
    if (IS("hop_spi_test?")) {
        uint32_t div = 4U, res, ctrl_old;
        uint64_t end;
        if (!hop_present) return sdr_command_error("hop_unsupported_fpga", -1);
        if (hop_spi_pl) return sdr_command_error("hop_busy", -1);
        if (!at_end(p)) {
            if (!parse_u64(p, &a) || a < 2U || a > 64U)
                return sdr_command_error("invalid_spi_div", -1);
            div = (uint32_t)a;
        }
        ctrl_old = rd(R_CTRL);
        wr(R_CTRL, (ctrl_old & ~(0xFFU << 16)) | CTRL_SPI_DIV(div) | CTRL_SPI_MUX_PL);
        end = CH32H417_IrqNowUs() + 5000U;
        while (!(rd(R_STATUS) & ST_SPI_OWNED_PL) && CH32H417_IrqNowUs() <= end) {}
        wr(R_SPI_TEST_CMD, (1U << 31) | (0x037U << 16));
        end = CH32H417_IrqNowUs() + 5000U;
        while (((res = rd(R_SPI_TEST_STAT)) & (1U << 31)) && CH32H417_IrqNowUs() <= end) {}
        wr(R_CTRL, ctrl_old & ~CTRL_SPI_MUX_PL);
        end = CH32H417_IrqNowUs() + 5000U;
        while ((rd(R_STATUS) & ST_SPI_OWNED_PL) && CH32H417_IrqNowUs() <= end) {}
        console_print("hop_spi_test div=%lu reg037=0x%02x ok=%u\n",
                      (unsigned long)div, (unsigned)(res & 0xFFU), (res & 0xFFU) == 0x0AU);
        return ((res & 0xFFU) == 0x0AU) ? 1 : -1;
    }
    if (IS("hop_begin=")) {
        if (!hop_present) return sdr_command_error("hop_unsupported_fpga", -1);
        if (hop_spi_pl) return sdr_command_error("hop_busy_stop_first", -1);
        if (!(p = parse_u64(p, &a)) || *p++ != ',' || !(p = parse_u64(p, &b)) || *p++ != ',' ||
            !(p = parse_u64(p, &c)) || *p++ != ',' || !(p = parse_u64(p, &d)) || !at_end(p) ||
            a == 0 || b > HOP_MAX_DICT || c > HOP_MAX_DICT || d == 0 || d > HOP_MAX_SEQ || (b == 0 && c == 0))
            return sdr_command_error("hop_begin_invalid_args", -1);
        memset(&hop_tbl, 0, sizeof(hop_tbl));
        hop_tbl.token = (uint32_t)a;
        hop_tbl.active_tx = 1;
        hop_tbl.rx_n = (unsigned)b;
        hop_tbl.tx_n = (unsigned)c;
        hop_tbl.seq_n = (unsigned)d;
        console_print("hop_begin=ok token=%lu rx_n=%u tx_n=%u seq_n=%u\n",
                      (unsigned long)hop_tbl.token, hop_tbl.rx_n, hop_tbl.tx_n, hop_tbl.seq_n);
        return 1;
    }
    if (IS("hop_ch=")) {
        unsigned dir, idx;
        if (!hop_tbl.active_tx) return sdr_command_error("hop_no_active_tx", -1);
        if (!(p = parse_u64(p, &a)) || *p++ != ',' || !(p = parse_u64(p, &b)) || *p++ != ',' ||
            !(p = parse_u64(p, &c)) || *p++ != ',' || !(p = parse_u64(p, &d)) || *p++ != ',' ||
            !(p = parse_i64(p, &sg)) || !at_end(p) || (uint32_t)a != hop_tbl.token || b > 1U)
            return sdr_command_error("hop_ch_invalid_args", -1);
        dir = (unsigned)b; idx = (unsigned)c;
        if (idx >= (dir ? hop_tbl.tx_n : hop_tbl.rx_n) || d < MIN_CARRIER_FREQ_HZ || d > MAX_CARRIER_FREQ_HZ)
            return sdr_command_error("hop_ch_out_of_range", -1);
        HopChan *ch = dir ? &hop_tbl.tx[idx] : &hop_tbl.rx[idx];
        ch->freq_hz = d;
        ch->gain_or_atten = (int32_t)sg;
        ch->has_raw = 0;
        ch->calibrated = 0;
        console_print("hop_ch=ok dir=%u idx=%u\n", dir, idx);
        return 1;
    }
    if (IS("hop_raw=")) {
        unsigned dir, idx;
        uint32_t raw[8];
        if (!hop_tbl.active_tx) return sdr_command_error("hop_no_active_tx", -1);
        if (!(p = parse_u64(p, &a)) || *p++ != ',' || !(p = parse_u64(p, &b)) || *p++ != ',' ||
            !(p = parse_u64(p, &c)) || *p++ != ',' || parse_hex32bytes(p, raw) < 0 ||
            (uint32_t)a != hop_tbl.token || b > 1U)
            return sdr_command_error("hop_raw_invalid_args", -1);
        dir = (unsigned)b; idx = (unsigned)c;
        if (idx >= (dir ? hop_tbl.tx_n : hop_tbl.rx_n))
            return sdr_command_error("hop_raw_idx_range", -1);
        HopChan *ch = dir ? &hop_tbl.tx[idx] : &hop_tbl.rx[idx];
        memcpy(ch->raw, raw, 32);
        ch->has_raw = 1;
        console_print("hop_raw=ok dir=%u idx=%u\n", dir, idx);
        return 1;
    }
    if (IS("hop_seq=")) {
        unsigned off;
        if (!hop_tbl.active_tx) return sdr_command_error("hop_no_active_tx", -1);
        if (!(p = parse_u64(p, &a)) || *p++ != ',' || !(p = parse_u64(p, &b)) || *p++ != ',' ||
            (uint32_t)a != hop_tbl.token || b >= hop_tbl.seq_n)
            return sdr_command_error("hop_seq_invalid_header", -1);
        off = (unsigned)b;
        while (*p && *p != '\r' && *p != '\n') {
            uint64_t r_id, t_id, dw, fl;
            if (off >= hop_tbl.seq_n) return sdr_command_error("hop_seq_overflow", -1);
            if (!(p = parse_u64(p, &r_id)) || *p++ != ':' || !(p = parse_u64(p, &t_id)) || *p++ != ':' ||
                !(p = parse_u64(p, &dw)) || *p++ != ':' || !(p = parse_u64(p, &fl)))
                return sdr_command_error("hop_seq_invalid_entry", -1);
            if ((r_id != HOP_SKIP_ID && r_id >= hop_tbl.rx_n) ||
                (t_id != HOP_SKIP_ID && t_id >= hop_tbl.tx_n) ||
                dw > 0xFFFFFFULL || fl > 255U)
                return sdr_command_error("hop_seq_entry_range", -1);
            hop_tbl.seq[off].rx_id = (uint16_t)r_id;
            hop_tbl.seq[off].tx_id = (uint16_t)t_id;
            hop_tbl.seq[off].dwell_ticks = (uint32_t)dw;
            hop_tbl.seq[off].flags = (uint8_t)fl;
            ++off;
            p = skip_ws(p);
            if (*p == ',') { ++p; continue; }
            if (*p == 0 || *p == '\r' || *p == '\n') break;
            return sdr_command_error("hop_seq_syntax", -1);
        }
        console_print("hop_seq=ok next=%u\n", off);
        return 1;
    }
    if (IS("hop_commit=")) {
        uint32_t got_crc;
        if (!hop_tbl.active_tx) return sdr_command_error("hop_no_active_tx", -1);
        if (!(p = parse_u64(p, &a)) || *p++ != ',' || !(p = parse_u64(p, &b)) || !at_end(p) ||
            (uint32_t)a != hop_tbl.token)
            return sdr_command_error("hop_commit_invalid_args", -1);
        got_crc = compute_table_crc(&hop_tbl);
        if (got_crc != (uint32_t)b) {
            hop_tbl.active_tx = 0;
            return sdr_command_error("hop_crc_mismatch", -1);
        }
        hop_tbl.active_tx = 0;
        hop_tbl.committed = 1;
        hop_tbl.calibrated = 0;
        hop_tbl.crc = got_crc;
        console_print("hop_commit=ok crc32=%lu\n", (unsigned long)got_crc);
        return 1;
    }
    if (IS("hop_cal!")) {
        return calibrate_and_load_bram() < 0 ? -1 : 1;
    }
    if (IS("hop_dict_read?")) {
        unsigned dir, idx;
        char hex[65];
        const uint8_t *rawb;
        if (!(p = parse_u64(p, &a)) || !(p = parse_u64(p, &b)) || !at_end(p) || a > 1U)
            return sdr_command_error("hop_dict_read_args", -1);
        dir = (unsigned)a; idx = (unsigned)b;
        if (idx >= (dir ? hop_tbl.tx_n : hop_tbl.rx_n) ||
            !(dir ? hop_tbl.tx[idx].calibrated : hop_tbl.rx[idx].calibrated))
            return sdr_command_error("hop_dict_not_calibrated", -1);
        rawb = (const uint8_t *)(dir ? hop_tbl.tx[idx].raw : hop_tbl.rx[idx].raw);
        for (unsigned k = 0; k < 32; ++k)
            snprintf(&hex[k * 2], 3, "%02x", rawb[k]);
        hex[64] = 0;
        console_print("hop_dict dir=%u idx=%u raw=%s\n", dir, idx, hex);
        return 1;
    }
    if (IS("hop_arm=")) {
        unsigned arm_now = 0;
        uint32_t spi_div = 4U;
        p = skip_ws(p);
        if (!strncmp(p, "now", 3)) {
            arm_now = 1; a = 0; p += 3;
        } else {
            p = parse_u64(p, &a);
            if (!p) return sdr_command_error("hop_arm_invalid_start", -1);
        }
        if (!(p = parse_u64(p, &b)) || !(p = parse_u64(p, &c)) || !(p = parse_u64(p, &d)))
            return sdr_command_error("hop_arm_invalid_args", -1);
        if (!at_end(p)) {
            if (!(p = parse_u64(p, &e)) || !at_end(p))
                return sdr_command_error("hop_arm_invalid_spi_div", -1);
            spi_div = (uint32_t)e;
        }
        return hop_arm_hw(a, arm_now, (uint32_t)b, (uint32_t)c, (uint32_t)d, spi_div) < 0 ? -1 : 1;
    }
    if (IS("hop_timing=")) {
        uint32_t dwell_t, guard_t, eff_flags, rate, st;
        const char *timing_err = NULL;
        uint64_t eff_time, eff_hop, end;
        char tbuf[24], hbuf[24];
        if (!hop_present) return sdr_command_error("hop_unsupported_fpga", -1);
        if (hop_version < 0x00010001U) return sdr_command_error("hop_hot_timing_unsupported_fpga", -1);
        if (!(p = parse_u64(p, &a)) || !(p = parse_u64(p, &b)) || !at_end(p))
            return sdr_command_error("hop_timing_invalid_args", -1);
        if (a > 0xFFFFFFULL || b > 65535ULL)
            return sdr_command_error("hop_timing_out_of_range", -1);
        dwell_t = (uint32_t)a;
        guard_t = (uint32_t)b;
        rate = current_sample_rate_safe();
        eff_flags = hop_running ? hop_active_flags : HFLAG_RX_EN;
        if (validate_hop_timing_ticks(dwell_t, guard_t, eff_flags, rate, &timing_err) < 0)
            return sdr_command_error(timing_err ? timing_err : "hop_timing_invalid", -1);
        wr(R_DEFAULT_DWELL, dwell_t & 0xFFFFFFU);
        wr(R_GUARD_TICKS, guard_t & 0xFFFFU);
        wr(R_CMD, CMD_UPDATE_TIMING);
        end = CH32H417_IrqNowUs() + 250000U;
        while (((st = rd(R_STATUS)) & ST_TIMING_PENDING) != 0U) {
            if (CH32H417_IrqNowUs() > end)
                return sdr_command_error("hop_timing_timeout", -1);
        }
        eff_time = (uint64_t)rd(R_EFF_TIME_LO) | ((uint64_t)rd(R_EFF_TIME_HI) << 32);
        eff_hop = (uint64_t)rd(R_EFF_HOP_LO) | ((uint64_t)rd(R_EFF_HOP_HI) << 32);
        u64_str(eff_time, tbuf);
        u64_str(eff_hop, hbuf);
        console_print("hop_timing=ok dwell_ticks=%lu guard_ticks=%lu running=%u pending=%u effective_ticks=%s effective_hop=%s\n",
                      (unsigned long)rd(R_DEFAULT_DWELL), (unsigned long)rd(R_GUARD_TICKS),
                      !!(st & ST_RUNNING), !!(st & ST_TIMING_PENDING), tbuf, hbuf);
        return 1;
    }
    if (IS("hop_timing?")) {
        uint32_t st, dwell_t, guard_t;
        uint64_t eff_time = 0, eff_hop = 0;
        char tbuf[24], hbuf[24];
        if (!hop_present) {
            console_print("hop_timing capable=0\n");
            return 1;
        }
        st = rd(R_STATUS);
        dwell_t = rd(R_DEFAULT_DWELL) & 0xFFFFFFU;
        guard_t = rd(R_GUARD_TICKS) & 0xFFFFU;
        if (hop_version >= 0x00010001U) {
            eff_time = (uint64_t)rd(R_EFF_TIME_LO) | ((uint64_t)rd(R_EFF_TIME_HI) << 32);
            eff_hop = (uint64_t)rd(R_EFF_HOP_LO) | ((uint64_t)rd(R_EFF_HOP_HI) << 32);
        }
        u64_str(eff_time, tbuf);
        u64_str(eff_hop, hbuf);
        console_print("hop_timing dwell_ticks=%lu guard_ticks=%lu running=%u pending=%u effective_ticks=%s effective_hop=%s\n",
                      (unsigned long)dwell_t, (unsigned long)guard_t,
                      !!(st & ST_RUNNING), !!(st & ST_TIMING_PENDING), tbuf, hbuf);
        return 1;
    }
    if (IS("hop_stop!")) {
        return hop_stop_hw() < 0 ? -1 : 1;
    }
#undef IS
    return 0;
}

void sdr_hop_help(void)
{
    console_print("Hop (20k/10k hops/s FDD): hop_begin=/hop_ch=/hop_raw=/hop_seq=/hop_commit=/hop_cal!/hop_dict_read?/hop_arm=/hop_timing=/hop_timing?/hop_stop!/hop_status?/hop_spi_test?\n");
}
