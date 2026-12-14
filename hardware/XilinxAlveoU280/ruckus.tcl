# Load RUCKUS environment and library
source $::env(RUCKUS_PROC_TCL)

# Load shared source code
loadRuckusTcl "$::DIR_PATH/../../shared"

# Set the target language for Verilog (removes warning messages in PCIe IP core)
set_property target_language Verilog [current_project]

# Check for valid FPGA part number
# Note: The XCU280 part was removed from Vivado (2024.1+). The U280 and U55C
#       share the same die (JTAG IDCODE) and FSVH2892 package, so the U280
#       builds use the xcu55c part. The au280 board part cannot be set because
#       it forces the project part back to XCU280.
if { $::env(PRJ_PART) != "xcu55c-fsvh2892-2L-e" } {
   puts "\n\nERROR: PRJ_PART was not defined as xcu55c-fsvh2892-2L-e in the Makefile\n\n"; exit -1
}

# Check which type of PCIe build to generate
if { [info exists ::env(BUILD_PCIE_GEN4)] != 1 || $::env(BUILD_PCIE_GEN4) == 0 } {
   set pcieType "pcie-3x16"
} else {
   set pcieType "pcie-gen4x8x2"
   puts "\n\nERROR: PCIe GEN4 is not supported in the Xilinx AXI PCIe bridge IP core yet\n\n"; exit -1
}

# Load local Source Code and Constraints
loadSource -lib axi_pcie_core      -dir "$::DIR_PATH/misc"
loadConstraints                   -path "$::DIR_PATH/xdc/XilinxAlveoU280Core.xdc"
loadConstraints                   -path "$::DIR_PATH/xdc/XilinxAlveoU280App.xdc"

# Load the PCIe core
loadRuckusTcl "$::DIR_PATH/${pcieType}"

#######################################################################################
# Note: The hardware/XilinxAlveoU280/ddr is not included in this ruckus.tcl.
#       You can use your user ruckus.tcl script to load
#       either of these "optional" modules into your firmware target
#######################################################################################
