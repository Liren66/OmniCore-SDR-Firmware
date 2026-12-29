# Rebuilds OmniCore-SDR-Firmware bitstream after modifying axi_ad9361 RTL
# (hardware dual-gated 8-bit IQ mode on RX/TX).
# Ensures Vivado refreshes IP checksums and clears stale IP cache so the
# modified RTL is genuinely synthesized.
# Usage: vivado -mode batch -source scripts/build_iio_iq8_bitstream.tcl -tclargs <out_dir> [jobs]
set root [file normalize [file join [file dirname [info script]] ..]]
set out [file normalize [lindex $argv 0]]
set jobs [expr {[llength $argv] > 1 ? [lindex $argv 1] : 8}]
file mkdir $out

# 1. Refresh component.xml file checksums for axi_ad9361 IP
set xml $root/ip_repo/adi/axi_ad9361/component.xml
set core [ipx::open_core $xml]
ipx::update_checksums $core
ipx::save_core $core
ipx::unload_core $core
puts "Updated checksums for $xml"

# 2. Open project, clear IP cache, rebuild catalog, refresh system_axi_ad9361_0
open_project $root/OmniCore-SDR-Firmware.xpr
config_ip_cache -clear_output_repo
update_ip_catalog -rebuild

set bd [get_files system.bd]
open_bd_design $bd
set axi_ip [get_ips -quiet system_axi_ad9361_0]
if {[llength $axi_ip] > 0} {
    report_ip_status -name ip_stat_before
    upgrade_ip $axi_ip
    report_ip_status -name ip_stat_after
}

reset_target all $bd
validate_bd_design
save_bd_design
make_wrapper -files $bd -top -force
generate_target all $bd

# 3. Reset any OOC run for axi_ad9361 and top synth/impl runs
set ooc_run [get_runs -quiet system_axi_ad9361_0_synth_1]
if {[llength $ooc_run] > 0} {
    reset_run $ooc_run
}
reset_run synth_1

set_property strategy Flow_PerfOptimized_high [get_runs synth_1]
set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
set_property STEPS.PLACE_DESIGN.TCL.PRE  $root/scripts/impl_overconstrain.tcl       [get_runs impl_1]
set_property STEPS.ROUTE_DESIGN.TCL.POST $root/scripts/impl_clear_overconstrain.tcl [get_runs impl_1]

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
puts "IIO_IQ8_BUILD_DONE"
