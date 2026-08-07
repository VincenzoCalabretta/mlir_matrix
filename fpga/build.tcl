set script_dir [file dirname [file normalize [info script]]]
set source_dir [file normalize [lindex $argv 0]]
set output_dir [file normalize [lindex $argv 1]]
set board_psinit [file normalize [lindex $argv 2]]
file mkdir $output_dir

create_project -force zub_mmaccel $output_dir -part xczu1cg-sbva484-1-e
set_property target_language Verilog [current_project]
set_property simulator_language Mixed [current_project]
read_verilog -sv [file join $source_dir rtl mmaccel_core.sv]
read_verilog -sv [file join $source_dir rtl mmaccel_axi.sv]
read_verilog -sv [file join $source_dir rtl mmaccel_status_rgb.sv]
read_verilog [file join $source_dir rtl mmaccel_axi_wrapper.v]
read_xdc [file join $source_dir fpga zuboard_rgb_led.xdc]
source [file join $script_dir create_bd.tcl]
validate_bd_design
save_bd_design
generate_target all [get_files zub_mmaccel.bd]
make_wrapper -files [get_files zub_mmaccel.bd] -top
add_files -norecurse [file join $output_dir zub_mmaccel.gen sources_1 bd zub_mmaccel hdl zub_mmaccel_wrapper.v]
set_property top zub_mmaccel_wrapper [current_fileset]

launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property STATUS [get_runs synth_1]] ne "synth_design Complete!"} { error "synthesis failed" }
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property STATUS [get_runs impl_1]] ne "write_bitstream Complete!"} { error "implementation failed" }
open_run impl_1
report_timing_summary -file [file join $output_dir timing_summary.rpt]
report_utilization -file [file join $output_dir utilization.rpt]
report_methodology -file [file join $output_dir methodology.rpt]
if {[get_property SLACK [get_timing_paths -delay_type max -max_paths 1]] < 0} { error "negative setup slack" }
if {[get_property SLACK [get_timing_paths -delay_type min -max_paths 1]] < 0} { error "negative hold slack" }

file copy -force [file join $output_dir zub_mmaccel.runs impl_1 zub_mmaccel_wrapper.bit] \
                 [file join $output_dir mmaccel.bit]
write_hw_platform -fixed -include_bit -force -file [file join $output_dir mmaccel.xsa]

# The PS cell contains only the PL-facing configuration. DDR and board MIO
# must use the validated ZUBoard handoff supplied by the zub_1cg dependency.
file copy -force $board_psinit [file join $output_dir psu_init.tcl]
