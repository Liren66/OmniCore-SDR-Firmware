#ifndef SDR_UHSIF_TRAIN_H
#define SDR_UHSIF_TRAIN_H

#include "CH32H417_IP.h"

#define SDR_UHSIF_DATA_LANES  32U
#define SDR_UHSIF_TOTAL_LANES 38U
#define SDR_UHSIF_MAX_TAP     31U
#define SDR_UHSIF_DEFAULT_TAP 24U

void sdr_uhsif_train_init(CH32H417_IP *device);
unsigned sdr_uhsif_train_capable(void);
unsigned sdr_uhsif_train_active(void);
int sdr_uhsif_train_execute(const char *line);
void sdr_uhsif_train_help(void);

#endif
