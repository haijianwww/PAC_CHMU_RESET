# SignalTap II Configuration Script for CHMU Debug
# This script sets up a SignalTap instance to capture CHMU signals

# Load required packages
load_package stp

# Create SignalTap instance
set stp_file "chmu_debug.stp"

# Check if project is open
if {[is_project_open]} {
    puts "Project is already open"
} else {
    puts "Opening project..."
    project_open cxltyp2_ed
}

# Create or open SignalTap file
if {[file exists $stp_file]} {
    puts "Opening existing SignalTap file: $stp_file"
    stp_open_file $stp_file
} else {
    puts "Creating new SignalTap file: $stp_file"
    stp_create_file
}

# Set instance name
set stp_instance "auto_signaltap_0"

# Configure Signal Tap settings
puts "Configuring SignalTap settings..."

# Set clock signal - using ip2hdm_clk (125 MHz)
stp_set_clock_name "ed_top_wrapper_typ2|ip2hdm_clk"

# Set sample depth (4096 samples = 32.768 us @ 125MHz)
stp_set_depth 4096

# Set trigger position to center
stp_set_trigger_position 2048

# Set acquisition mode to continuous
stp_set_acquisition_mode "CONTINUOUS"

# Add signals to capture
puts "Adding signals to SignalTap..."

# AXI handshaking signals
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arvalid"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arready"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|araddr_h2c"

# FIFO signals
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arvalid_h2c"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arready_h2c"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arvalid_fifo"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arready_fifo"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|ar_entry"

# State machine and critical signals
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|state"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|input_addr"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|input_addr_valid"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|input_addr_ready"

# Query and migration signals
stp_add_probe "ed_top_wrapper_typ2|chmu_query_en"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|query_ready"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|mig_addr_cnt_en_h2c"
stp_add_probe "ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|mig_addr_cnt_h2c"

# Debug status registers (CDC crossed versions)
stp_add_probe "ed_top_wrapper_typ2|chmu_debug_axi_status"
stp_add_probe "ed_top_wrapper_typ2|chmu_debug_fifo_status"
stp_add_probe "ed_top_wrapper_typ2|chmu_debug_state_status"

# Set trigger condition: Trigger when arvalid goes high (CXL traffic detected)
puts "Setting trigger condition..."
stp_set_trigger_type "BASIC"
stp_set_trigger_condition 0 "arvalid" "RISING_EDGE"

# Save the SignalTap file
puts "Saving SignalTap file..."
stp_save_file $stp_file

puts "SignalTap configuration complete!"
puts "File saved as: $stp_file"
puts ""
puts "Next steps:"
puts "1. Open Quartus GUI"
puts "2. Open project: cxltyp2_ed.qpf"
puts "3. Tools -> SignalTap II Logic Analyzer"
puts "4. File -> Open -> chmu_debug.stp"
puts "5. Compile the design"
puts "6. Program FPGA"
puts "7. In SignalTap: Processing -> Run Analysis"
puts "8. Trigger workload on server: numactl --membind=1 dd if=/dev/zero of=/dev/null bs=1M count=100"

# Close SignalTap
stp_close_file

# Close project if you opened it
if {[is_project_open]} {
    puts "Keeping project open for compilation"
}
