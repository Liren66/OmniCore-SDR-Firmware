#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
WORK="${1:-$IP_DIR/build/sim}"
mkdir -p "$WORK"
cd "$WORK"

xvlog --nolog \
  "$IP_DIR/hdl/ochop_hold_xfer.v" \
  "$IP_DIR/hdl/ochop_afifo.v" \
  "$IP_DIR/hdl/ochop_spi_master.v" \
  "$IP_DIR/hdl/ochop_radio_sched.v" \
  "$IP_DIR/hdl/oc_hop_engine_axi.v"

xvlog --nolog -sv "$IP_DIR/tb/tb_oc_hop_engine_axi.sv"
xelab --nolog tb_oc_hop_engine_axi -s sim_hop --debug off
xsim --nolog sim_hop -R
