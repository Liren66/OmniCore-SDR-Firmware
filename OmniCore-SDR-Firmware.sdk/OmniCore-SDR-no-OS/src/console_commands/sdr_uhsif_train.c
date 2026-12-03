/* UHSIF IDELAYE2 calibration and PRBS-32 TX/RX hardware training support.
 *
 * Normal operation leaves all 38 IDELAYE2 taps at their power-on default (24)
 * with no boot-time sweep and no flash persistence. Host callers invoke these
 * commands on demand to sweep taps at 533 MB/s with zero RF transmission.
 */
#include "sdr_uhsif_train.h"
#include "sdr_control.h"
#include "sdr_hop.h"
#include "sdr_runtime.h"
#include "console.h"
#include "platform.h"
#include "util.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static CH32H417_IP *ut_bridge;
static unsigned ut_tx_en;
static unsigned ut_rx_en;

void sdr_uhsif_train_init(CH32H417_IP *device)
{
    ut_bridge = device;
    ut_tx_en = 0;
    ut_rx_en = 0;
    if (device && CH32H417_IP_Version(device) >= CH32H417_IP_VER_UHSIF_TRAIN) {
        CH32H417_IP_mWriteReg(device->BaseAddress, CH32H417_IP_TRAIN_CTRL, 0U);
    }
}

unsigned sdr_uhsif_train_capable(void)
{
    return ut_bridge && CH32H417_IP_Version(ut_bridge) >= CH32H417_IP_VER_UHSIF_TRAIN;
}

unsigned sdr_uhsif_train_active(void)
{
    return ut_tx_en || ut_rx_en;
}

static void print_delays(void)
{
    unsigned taps[SDR_UHSIF_TOTAL_LANES];
    unsigned i, per_bit = 0;
    if (!sdr_uhsif_train_capable()) {
        uint32_t g = CH32H417_IP_mReadReg(ut_bridge->BaseAddress, CH32H417_IP_IDELAY_CTRL) & 0x1FU;
        console_print("uhsif_delay capable=0 default=%u per_bit=0 global_tap=%lu taps=",
                      SDR_UHSIF_DEFAULT_TAP, (unsigned long)g);
        for (i = 0; i < SDR_UHSIF_TOTAL_LANES; ++i) {
            console_print("%s%lu", i ? "," : "", (unsigned long)g);
        }
        console_print("\n");
        return;
    }
    for (i = 0; i < SDR_UHSIF_TOTAL_LANES; ++i) {
        CH32H417_IP_mWriteReg(ut_bridge->BaseAddress, CH32H417_IP_IDELAY_LANE_RD, i);
        taps[i] = CH32H417_IP_mReadReg(ut_bridge->BaseAddress, CH32H417_IP_IDELAY_LANE_RD) & 0x1FU;
        if (i > 0 && taps[i] != taps[0]) {
            per_bit = 1;
        }
    }
    console_print("uhsif_delay capable=1 default=%u per_bit=%u global_tap=%u taps=",
                  SDR_UHSIF_DEFAULT_TAP, per_bit, taps[0]);
    for (i = 0; i < SDR_UHSIF_TOTAL_LANES; ++i) {
        console_print("%s%u", i ? "," : "", taps[i]);
    }
    console_print("\n");
}

static int parse_u32_strict(const char **p, uint32_t *out)
{
    char *end = NULL;
    unsigned long v;
    while (**p == ' ' || **p == '\t') {
        ++(*p);
    }
    if (**p < '0' || **p > '9') {
        return -1;
    }
    v = strtoul(*p, &end, 10);
    if (end == *p) {
        return -1;
    }
    *out = (uint32_t)v;
    *p = end;
    return 0;
}

static int end_of_line(const char *p)
{
    while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') {
        ++p;
    }
    return *p == 0;
}

int sdr_uhsif_train_execute(const char *line)
{
    if (!strcmp(line, "uhsif_delay?")) {
        if (!ut_bridge) {
            sdr_command_error("bridge_unavailable", -1);
            return -1;
        }
        print_delays();
        return 1;
    }
    if (!strncmp(line, "uhsif_delay=", 12)) {
        const char *p = line + 12;
        uint32_t a = 0, b = 0;
        if (!ut_bridge) {
            sdr_command_error("bridge_unavailable", -1);
            return -1;
        }
        if (!sdr_uhsif_train_capable()) {
            sdr_command_error("uhsif_train_unsupported", -1);
            return -1;
        }
        if (!strcmp(p, "default")) {
            CH32H417_IP_mWriteReg(ut_bridge->BaseAddress, CH32H417_IP_IDELAY_CTRL,
                                  SDR_UHSIF_DEFAULT_TAP);
            udelay(2);
            console_print("uhsif_delay=ok mode=global tap=%u\n", SDR_UHSIF_DEFAULT_TAP);
            return 1;
        }
        if (parse_u32_strict(&p, &a) < 0) {
            sdr_command_error("uhsif_delay_syntax", -1);
            return -1;
        }
        if (end_of_line(p)) {
            if (a > SDR_UHSIF_MAX_TAP) {
                sdr_command_error("uhsif_delay_tap_range", -1);
                return -1;
            }
            CH32H417_IP_mWriteReg(ut_bridge->BaseAddress, CH32H417_IP_IDELAY_CTRL, a);
            udelay(2);
            console_print("uhsif_delay=ok mode=global tap=%lu\n", (unsigned long)a);
            return 1;
        }
        if (parse_u32_strict(&p, &b) < 0 || !end_of_line(p)) {
            sdr_command_error("uhsif_delay_syntax", -1);
            return -1;
        }
        if (a >= SDR_UHSIF_TOTAL_LANES || b > SDR_UHSIF_MAX_TAP) {
            sdr_command_error("uhsif_delay_lane_or_tap_range", -1);
            return -1;
        }
        CH32H417_IP_mWriteReg(ut_bridge->BaseAddress, CH32H417_IP_IDELAY_CTRL,
                              (1U << 15) | (a << 8) | b);
        udelay(2);
        console_print("uhsif_delay=ok mode=lane lane=%lu tap=%lu\n",
                      (unsigned long)a, (unsigned long)b);
        return 1;
    }
    if (!strncmp(line, "uhsif_train_en=", 15)) {
        const char *p = line + 15;
        uint32_t tx = 0, rx = 0, regv;
        if (!ut_bridge) {
            sdr_command_error("bridge_unavailable", -1);
            return -1;
        }
        if (!sdr_uhsif_train_capable()) {
            sdr_command_error("uhsif_train_unsupported", -1);
            return -1;
        }
        if (parse_u32_strict(&p, &tx) < 0) {
            sdr_command_error("uhsif_train_en_syntax", -1);
            return -1;
        }
        if (!end_of_line(p)) {
            if (parse_u32_strict(&p, &rx) < 0 || !end_of_line(p)) {
                sdr_command_error("uhsif_train_en_syntax", -1);
                return -1;
            }
        }
        if (tx > 1U || rx > 1U || (tx && rx)) {
            sdr_command_error("uhsif_train_en_invalid_mode", -1);
            return -1;
        }
        if (tx || rx) {
            if (sdr_state.tx_enabled || sdr_hop_spi_owned_by_pl()) {
                sdr_command_error("busy rf_tx_or_hop_active", -1);
                return -1;
            }
            if (sdr_state.usb_rx || sdr_state.usb_tx) {
                sdr_command_error("busy stop_usb_before_train_en", -1);
                return -1;
            }
            sdr_set_tx_gate(0);
            regv = (1U << 2) | (rx ? 2U : 0U) | (tx ? 1U : 0U);
        } else {
            regv = 0U;
        }
        CH32H417_IP_mWriteReg(ut_bridge->BaseAddress, CH32H417_IP_TRAIN_CTRL, regv);
        udelay(2);
        ut_tx_en = tx;
        ut_rx_en = rx;
        console_print("uhsif_train_en=%u %u\n", ut_tx_en, ut_rx_en);
        return 1;
    }
    if (!strcmp(line, "uhsif_train_clear!")) {
        uint32_t regv;
        if (!ut_bridge) {
            sdr_command_error("bridge_unavailable", -1);
            return -1;
        }
        if (!sdr_uhsif_train_capable()) {
            sdr_command_error("uhsif_train_unsupported", -1);
            return -1;
        }
        regv = (1U << 2) | (ut_rx_en ? 2U : 0U) | (ut_tx_en ? 1U : 0U);
        CH32H417_IP_mWriteReg(ut_bridge->BaseAddress, CH32H417_IP_TRAIN_CTRL, regv);
        udelay(2);
        console_print("uhsif_train_clear=ok\n");
        return 1;
    }
    if (!strcmp(line, "uhsif_train_status?")) {
        uint32_t ctrl, stats, werr, mask;
        if (!ut_bridge) {
            sdr_command_error("bridge_unavailable", -1);
            return -1;
        }
        if (!sdr_uhsif_train_capable()) {
            sdr_command_error("uhsif_train_unsupported", -1);
            return -1;
        }
        udelay(2);
        ctrl = CH32H417_IP_mReadReg(ut_bridge->BaseAddress, CH32H417_IP_TRAIN_CTRL);
        stats = CH32H417_IP_mReadReg(ut_bridge->BaseAddress, CH32H417_IP_TRAIN_STATS);
        werr = CH32H417_IP_mReadReg(ut_bridge->BaseAddress, CH32H417_IP_TRAIN_WORD_ERR);
        mask = CH32H417_IP_mReadReg(ut_bridge->BaseAddress, CH32H417_IP_TRAIN_ERR_MASK);
        console_print("uhsif_train tx_en=%u rx_en=%u blocks=%lu hdr_err=%lu word_err=%lu err_mask=0x%08lx\n",
                      (unsigned)(ctrl & 1U), (unsigned)((ctrl >> 1) & 1U),
                      (unsigned long)(stats & 0xFFFFU), (unsigned long)((stats >> 16) & 0xFFFFU),
                      (unsigned long)werr, (unsigned long)mask);
        return 1;
    }
    return 0;
}

void sdr_uhsif_train_help(void)
{
    console_print(
        "UHSIF train: uhsif_delay? | uhsif_delay=<tap|lane tap|default> | uhsif_train_en=<tx> <rx> | uhsif_train_clear! | uhsif_train_status?\n");
}
