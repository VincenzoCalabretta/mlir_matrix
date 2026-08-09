create_bd_design zub_mmaccel

set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:* ps]
zub1cg_apply_ps_preset $ps
set_property -dict [list \
  CONFIG.PSU__USE__M_AXI_GP0 {1} \
  CONFIG.PSU__USE__M_AXI_GP1 {0} \
  CONFIG.PSU__USE__M_AXI_GP2 {0} \
  CONFIG.PSU__USE__S_AXI_GP2 {1} \
  CONFIG.PSU__FPGA_PL0_ENABLE {1} \
  CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100}] $ps
zub1cg_write_ps_fingerprint $ps [file join $output_dir ps_configuration.json]

set dma [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:* matrix_dma]
set_property -dict [list \
  CONFIG.c_include_sg {0} \
  CONFIG.c_include_mm2s {1} \
  CONFIG.c_include_s2mm {1} \
  CONFIG.c_sg_length_width {26} \
  CONFIG.c_m_axis_mm2s_tdata_width {64} \
  CONFIG.c_s_axis_s2mm_tdata_width {64} \
  CONFIG.c_mm2s_burst_size {64} \
  CONFIG.c_s2mm_burst_size {64}] $dma

set accel [create_bd_cell -type module -reference mmaccel_axi_wrapper accelerator]
make_bd_pins_external -name status_rgb_led \
  [get_bd_pins accelerator/status_rgb_led]
set control_ic [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:* control_ic]
set_property CONFIG.NUM_MI {2} $control_ic
set data_ic [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:* data_ic]
set_property CONFIG.NUM_SI {2} $data_ic
set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:* pl_reset]

connect_bd_intf_net [get_bd_intf_pins ps/M_AXI_HPM0_FPD] [get_bd_intf_pins control_ic/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins control_ic/M00_AXI] [get_bd_intf_pins accelerator/s_axi]
connect_bd_intf_net [get_bd_intf_pins control_ic/M01_AXI] [get_bd_intf_pins matrix_dma/S_AXI_LITE]
connect_bd_intf_net [get_bd_intf_pins matrix_dma/M_AXIS_MM2S] [get_bd_intf_pins accelerator/s_axis]
connect_bd_intf_net [get_bd_intf_pins accelerator/m_axis] [get_bd_intf_pins matrix_dma/S_AXIS_S2MM]
connect_bd_intf_net [get_bd_intf_pins matrix_dma/M_AXI_MM2S] [get_bd_intf_pins data_ic/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins matrix_dma/M_AXI_S2MM] [get_bd_intf_pins data_ic/S01_AXI]
connect_bd_intf_net [get_bd_intf_pins data_ic/M00_AXI] [get_bd_intf_pins ps/S_AXI_HP0_FPD]

connect_bd_net [get_bd_pins ps/pl_clk0] \
  [get_bd_pins ps/maxihpm0_fpd_aclk] [get_bd_pins ps/saxihp0_fpd_aclk] \
  [get_bd_pins control_ic/aclk] [get_bd_pins data_ic/aclk] \
  [get_bd_pins matrix_dma/s_axi_lite_aclk] \
  [get_bd_pins matrix_dma/m_axi_mm2s_aclk] [get_bd_pins matrix_dma/m_axi_s2mm_aclk] \
  [get_bd_pins accelerator/aclk] [get_bd_pins pl_reset/slowest_sync_clk]
connect_bd_net [get_bd_pins ps/pl_resetn0] [get_bd_pins pl_reset/ext_reset_in]
connect_bd_net [get_bd_pins pl_reset/peripheral_aresetn] \
  [get_bd_pins accelerator/aresetn] [get_bd_pins matrix_dma/axi_resetn]

assign_bd_address
set_property offset 0xA0000000 [get_bd_addr_segs ps/Data/SEG_accelerator_reg0]
set_property range 64K [get_bd_addr_segs ps/Data/SEG_accelerator_reg0]
set_property offset 0xA0010000 [get_bd_addr_segs ps/Data/SEG_matrix_dma_Reg]
set_property range 64K [get_bd_addr_segs ps/Data/SEG_matrix_dma_Reg]
