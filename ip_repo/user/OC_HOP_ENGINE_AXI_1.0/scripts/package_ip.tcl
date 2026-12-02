# Packages OC_HOP_ENGINE_AXI into component.xml next to hdl/.
# vivado -mode batch -source scripts/package_ip.tcl
set ip_dir [file normalize [file join [file dirname [info script]] ..]]
set build_dir [file join $ip_dir build package]
file mkdir $build_dir
create_project -force oc_hop_package $build_dir -part xc7z020clg400-2
set_property target_language Verilog [current_project]
add_files [list \
    [file join $ip_dir hdl ochop_hold_xfer.v] \
    [file join $ip_dir hdl ochop_afifo.v] \
    [file join $ip_dir hdl ochop_spi_master.v] \
    [file join $ip_dir hdl ochop_radio_sched.v] \
    [file join $ip_dir hdl oc_hop_engine_axi.v]]
set_property top oc_hop_engine_axi [current_fileset]
update_compile_order -fileset sources_1
ipx::package_project -root_dir $ip_dir -vendor user.org -library user -taxonomy /UserIP -set_current true
set core [ipx::current_core]
set_property name OC_HOP_ENGINE_AXI $core
set_property version 1.0 $core
set_property display_name {OmniCore 10k hops/s FDD Frequency Hopping Engine} $core
set_property description {Hardware sample-timed ultra-wideband FDD frequency hopping engine for AD9361: 1024-entry RX/TX BRAM dictionaries, 8192-step sequence, 25-33 MHz PL SPI preloader with hardware ALC errata guard, GHz trim burst, CTRL_IN parallel trigger and PLL lock monitor.} $core
set_property vendor_display_name {OmniCore} $core
set_property supported_families {zynq Production} $core
set_property core_revision 2 $core

foreach bi [ipx::get_bus_interfaces -quiet -of_objects $core] {
    set bn [get_property name $bi]
    if {$bn ne "S_AXI" && $bn ne "S_AXI_CLK" && $bn ne "S_AXI_RST"} {
        puts "removing inferred interface $bn"
        ipx::remove_bus_interface $bn $core
    }
}

set clock_if [ipx::get_bus_interfaces S_AXI_CLK -of_objects $core]
set freq [ipx::get_bus_parameters FREQ_HZ -of_objects $clock_if]
if {[llength $freq] == 0} { set freq [ipx::add_bus_parameter FREQ_HZ $clock_if] }
set_property value 100000000 $freq
set_property value_resolve_type dependent $freq
set_property value_dependency {spirit:decode(id('PARAM_VALUE.CLK_FREQ_HZ'))} $freq

set axi_if [ipx::get_bus_interfaces S_AXI -of_objects $core]
set map [ipx::get_memory_maps S_AXI -of_objects $core]
if {[llength $map] == 0} { set map [ipx::add_memory_map S_AXI $core] }
set_property slave_memory_map_ref S_AXI $axi_if
set block [ipx::get_address_blocks reg0 -of_objects $map]
if {[llength $block] == 0} { set block [ipx::add_address_block reg0 $map] }
set_property base_address 0 $block
set_property range 4096 $block
set_property width 32 $block
set_property usage register $block

ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity $core
ipx::save_core $core
puts "OC_HOP_PACKAGE_OK: [file join $ip_dir component.xml]"
close_project
