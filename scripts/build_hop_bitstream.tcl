# Adds OC_HOP_ENGINE_AXI (10k hops/s UWB FDD frequency hopping) to system.bd,
# splices the AD9361 SPI MUX, upgrades CH32H417_IP, builds bitstream and exports
# system_wrapper.bit + system_wrapper.hdf. Idempotent.
# vivado -mode batch -source scripts/build_hop_bitstream.tcl -tclargs <out_dir> [jobs]
set root [file normalize [file join [file dirname [info script]] ..]]
set out [file normalize [lindex $argv 0]]
set jobs [expr {[llength $argv] > 1 ? [lindex $argv 1] : 8}]
file mkdir $out

open_project $root/OmniCore-SDR-Firmware.xpr
update_ip_catalog -rebuild
set bd [get_files system.bd]
open_bd_design $bd

proc port_if_missing {name dir {width 1}} {
    if {[llength [get_bd_ports -quiet $name]] == 0} {
        if {$width > 1} {
            create_bd_port -dir $dir -from [expr {$width - 1}] -to 0 $name
        } else {
            create_bd_port -dir $dir $name
        }
    }
    return [get_bd_ports $name]
}

proc connect_if_free {pin args} {
    if {[llength [get_bd_nets -quiet -of_objects [get_bd_pins $pin]]] == 0} {
        connect_bd_net {*}$args [get_bd_pins $pin]
    }
}

# Upgrade CH32H417_IP_0 so time_now_out / time_valid_out / sample_strobe_out / hop_tx_blank appear
upgrade_ip [get_ips -quiet system_CH32H417_IP_0_0]

# Create top-level BD ports for AD9361 Fastlock control and PLL lock feedback
port_if_missing AD9361_CTRL_IN O 4
port_if_missing AD9361_RX_LOCK I 1
port_if_missing AD9361_TX_LOCK I 1

# Add or upgrade OC_HOP_ENGINE_AXI_0
set cell [get_bd_cells -quiet OC_HOP_ENGINE_AXI_0]
if {[llength $cell] == 0} {
    set cell [create_bd_cell -type ip -vlnv user.org:user:OC_HOP_ENGINE_AXI:1.0 OC_HOP_ENGINE_AXI_0]
} else {
    upgrade_ip [get_ips -quiet system_OC_HOP_ENGINE_AXI_0_0]
}
puts "OC_HOP VLNV: [get_property VLNV [get_bd_cells OC_HOP_ENGINE_AXI_0]]"

# AXI: connect to unused M00_AXI of axi_cpu_interconnect
if {[llength [get_bd_intf_nets -quiet -of_objects [get_bd_intf_pins OC_HOP_ENGINE_AXI_0/S_AXI]]] == 0} {
    connect_bd_intf_net [get_bd_intf_pins axi_cpu_interconnect/M00_AXI] [get_bd_intf_pins OC_HOP_ENGINE_AXI_0/S_AXI]
}
connect_if_free OC_HOP_ENGINE_AXI_0/s_axi_aclk [get_bd_pins sys_ps7/FCLK_CLK0]
connect_if_free OC_HOP_ENGINE_AXI_0/s_axi_aresetn [get_bd_pins sys_rstgen/peripheral_aresetn]

# Radio clock & time base wiring (l_clk domain)
connect_if_free OC_HOP_ENGINE_AXI_0/radio_clk [get_bd_pins axi_ad9361/l_clk]
connect_if_free OC_HOP_ENGINE_AXI_0/time_now [get_bd_pins CH32H417_IP_0/time_now_out]
connect_if_free OC_HOP_ENGINE_AXI_0/time_valid [get_bd_pins CH32H417_IP_0/time_valid_out]
connect_if_free OC_HOP_ENGINE_AXI_0/sample_strobe [get_bd_pins CH32H417_IP_0/sample_strobe_out]
connect_if_free CH32H417_IP_0/hop_tx_blank [get_bd_pins OC_HOP_ENGINE_AXI_0/hop_tx_blank]

# Fastlock CTRL_IN & lock monitor pins
connect_if_free OC_HOP_ENGINE_AXI_0/ad9361_ctrl_in [get_bd_ports AD9361_CTRL_IN]
connect_if_free OC_HOP_ENGINE_AXI_0/ad9361_rx_lock [get_bd_ports AD9361_RX_LOCK]
connect_if_free OC_HOP_ENGINE_AXI_0/ad9361_tx_lock [get_bd_ports AD9361_TX_LOCK]

# Splice SPI0 through OC_HOP_ENGINE_AXI_0 SPI MUX (idempotent)
proc splice_spi_port {ps_pin mux_in_pin mux_out_pin top_port} {
    set cur_net [get_bd_nets -quiet -of_objects [get_bd_pins OC_HOP_ENGINE_AXI_0/$mux_out_pin]]
    if {[llength $cur_net] == 0} {
        set old_net [get_bd_nets -quiet -of_objects [get_bd_ports $top_port]]
        if {[llength $old_net]} {
            disconnect_bd_net $old_net [get_bd_ports $top_port]
        }
        set ps_net [get_bd_nets -quiet -of_objects [get_bd_pins sys_ps7/$ps_pin]]
        if {[llength $ps_net]} {
            connect_bd_net [get_bd_pins OC_HOP_ENGINE_AXI_0/$mux_in_pin] -net $ps_net
        } else {
            connect_bd_net [get_bd_pins sys_ps7/$ps_pin] [get_bd_pins OC_HOP_ENGINE_AXI_0/$mux_in_pin]
        }
        connect_bd_net [get_bd_pins OC_HOP_ENGINE_AXI_0/$mux_out_pin] [get_bd_ports $top_port]
    }
}

splice_spi_port SPI0_SS_O   ps_spi_csn  ad9361_spi_csn  spi0_csn_0_o
splice_spi_port SPI0_SCLK_O ps_spi_sclk ad9361_spi_sclk spi0_clk_o
splice_spi_port SPI0_MOSI_O ps_spi_sdo  ad9361_spi_sdo  spi0_sdo_o

# MISO (input to PS from AD9361)
if {[llength [get_bd_nets -quiet -of_objects [get_bd_pins OC_HOP_ENGINE_AXI_0/ad9361_spi_sdi]]] == 0} {
    set old_miso [get_bd_nets -quiet -of_objects [get_bd_ports spi0_sdi_i]]
    if {[llength $old_miso]} {
        disconnect_bd_net $old_miso [get_bd_ports spi0_sdi_i]
    }
    connect_bd_net [get_bd_ports spi0_sdi_i] [get_bd_pins OC_HOP_ENGINE_AXI_0/ad9361_spi_sdi]
    set ps_miso [get_bd_nets -quiet -of_objects [get_bd_pins sys_ps7/SPI0_MISO_I]]
    if {[llength $ps_miso]} {
        connect_bd_net [get_bd_pins OC_HOP_ENGINE_AXI_0/ps_spi_sdi] -net $ps_miso
    } else {
        connect_bd_net [get_bd_pins OC_HOP_ENGINE_AXI_0/ps_spi_sdi] [get_bd_pins sys_ps7/SPI0_MISO_I]
    }
}

set seg [get_bd_addr_segs -quiet -of_objects [get_bd_addr_spaces sys_ps7/Data] -filter {NAME =~ *OC_HOP*}]
if {[llength $seg] == 0} {
    assign_bd_address -offset 0x43C40000 -range 64K [get_bd_addr_segs OC_HOP_ENGINE_AXI_0/S_AXI/reg0]
}

validate_bd_design
save_bd_design
make_wrapper -files $bd -top -force
generate_target all $bd

set_property strategy Flow_PerfOptimized_high [get_runs synth_1]
set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
set_property STEPS.PLACE_DESIGN.TCL.PRE  $root/scripts/impl_overconstrain.tcl       [get_runs impl_1]
set_property STEPS.ROUTE_DESIGN.TCL.POST $root/scripts/impl_clear_overconstrain.tcl [get_runs impl_1]
reset_run synth_1
launch_runs impl_1 -to_step write_bitstream -jobs $jobs
wait_on_run impl_1
puts "impl status: [get_property STATUS [get_runs impl_1]]"
open_run impl_1
report_timing_summary -max_paths 20 -file $out/timing_summary.rpt
report_utilization -file $out/utilization.rpt
report_cdc -file $out/cdc.rpt
report_drc -file $out/drc.rpt
puts "WNS=[get_property STATS.WNS [get_runs impl_1]] WHS=[get_property STATS.WHS [get_runs impl_1]]"
set bit [glob [get_property DIRECTORY [get_runs impl_1]]/*.bit]
file copy -force $bit $out/system_wrapper.bit
write_hwdef -force -file $out/system_wrapper.hwdef
write_sysdef -force -hwdef $out/system_wrapper.hwdef -bitfile $out/system_wrapper.bit \
    -file $out/system_wrapper.hdf
puts "HOP_BUILD_DONE"
