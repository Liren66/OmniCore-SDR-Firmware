#ifndef SDR_HOP_H
#define SDR_HOP_H

#include <stdint.h>

void sdr_hop_init(void);
unsigned sdr_hop_capable(void);
unsigned sdr_hop_active(void);
unsigned sdr_hop_spi_owned_by_pl(void);
void sdr_hop_print_capabilities(void);
int sdr_hop_execute(const char *line);
void sdr_hop_help(void);

#endif
