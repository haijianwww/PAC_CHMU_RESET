# CHMU Debug Instrumentation Guide

## Overview

This document describes the debug instrumentation added to the CHMU design in the `intel_modified_chmu` folder to help diagnose the handshaking bug.

## Modifications Summary

### 1. **Timing Fix Applied** ✅

**File**: `common/chmu/chmu_wrapper.sv` (lines 189-233)

**Issue**: Original code used registered `input_addr_valid`, causing 1-cycle delay that prevented handshaking.

**Fix**: Changed `input_addr_valid` to combinational assignment:
```systemverilog
// BEFORE (BUGGY):
always_ff @ (posedge clk or negedge rstn) begin
    case(state)
        STATE_IDLE: input_addr_valid <= 1'b0;
        STATE_ARADDR: input_addr_valid <= arvalid_h2c;  // 1-cycle delay!
    endcase
end

// AFTER (FIXED):
always_comb begin
    case(state)
        STATE_IDLE: input_addr_valid = 1'b0;
        STATE_ARADDR: input_addr_valid = arvalid_h2c;  // Immediate!
    endcase
end
```

### 2. **Debug CSR Signals Added** ✅

**Files Modified**:
- `common/chmu/chmu_wrapper.sv` - Added 5 debug output ports and signal capture logic
- `common/afu/afu_top.sv` - Wired debug signals through AFU module

**Debug Signals Created**:

| CSR Name | Bit Fields | Purpose |
|----------|------------|---------|
| `debug_axi_status` | [63:32] AXI address<br>[15:6] FIFO entry count<br>[3] arvalid_h2c<br>[2] arready_h2c<br>[1] arvalid (from CXL)<br>[0] arready (to CXL) | Track AXI4 interface handshaking |
| `debug_fifo_status` | [63:32] Address from FIFO<br>[7] FIFO empty<br>[6] FIFO full<br>[5:4] FIFO input handshake<br>[3:2] FIFO output handshake<br>[1:0] State machine | Track FIFO health and flow |
| `debug_state_status` | [63:32] Input address to tracker<br>[3] **input_addr_valid** (THE BUG)<br>[2] input_addr_ready<br>[1:0] Current state | **MOST CRITICAL** - Shows handshaking bug |
| `debug_counter_status` | [31] query_ready<br>[30] query_en<br>[29] mig_addr_cnt_ready<br>[28] mig_addr_cnt_en<br>[23:0] Migration address | Track counter_set and query activity |
| `debug_hotlist_status` | [63:32] Address upper bound<br>[31:0] Address lower bound | Track address filtering |

### 3. **What Still Needs to Be Done** ⚠️

**File**: `ed_top_wrapper_typ2.sv`

Need to:
1. Add debug signal wires
2. Connect afu_top debug outputs to custom_csr inputs
3. Modify custom_csr.sv to expose new CSRs at specific offsets

**Recommended CSR Offsets**:
```
CSR[26] = debug_axi_status      (offset 0xD0)
CSR[27] = debug_fifo_status     (offset 0xD8)
CSR[28] = debug_state_status    (offset 0xE0) ← MOST IMPORTANT
CSR[29] = debug_counter_status  (offset 0xE8)
CSR[30] = debug_hotlist_status  (offset 0xF0)
```

## Using Debug CSRs on the Server

Once the CSR wiring is complete and bitstream programmed, test with:

```bash
# Check the critical handshaking signal
echo 123!@# | sudo -S /fast-lab-share/haijian4/sw_chmu_ver1/sw/pcimem/pcimem \
    /sys/devices/virtual/iommu/dmar2/devices/0000:6a:00.1/resource2 0xE0 w

# Decode CSR[28] (debug_state_status):
# Bit [3] = input_addr_valid  (should be 1 when processing addresses)
# Bit [2] = input_addr_ready  (should be 1 when tracker ready)
# Bit [1:0] = state           (0=IDLE, 2=ARADDR)
```

**Expected Results**:
- **BEFORE FIX**: Bit [3] stays 0 even in ARADDR state → addresses blocked
- **AFTER FIX**: Bit [3] = 1 when in ARADDR state → addresses flowing

---

## SignalTap Logic Analyzer Setup

SignalTap is Quartus's embedded logic analyzer - it captures live signals from the FPGA hardware.

### Benefits of SignalTap
- Captures actual signals in real hardware (not simulation)
- Can trigger on specific conditions
- Shows timing diagrams like a real oscilloscope
- Perfect for debugging handshaking and state machines

### Setup Instructions

#### 1. Add SignalTap to Project

In Quartus:
1. **Tools** → **SignalTap II Logic Analyzer**
2. **File** → **New** (in SignalTap window)
3. **Setup** tab:
   - Clock: Select `ip2hdm_clk` (125 MHz)
   - Sample depth: 4096 (captures 32μs @ 125MHz)
   - Trigger position: Center

#### 2. Add Signals to Capture

Add these signals from chmu_wrapper hierarchy:
```
ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arvalid
ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arready
ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arvalid_h2c
ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|arready_h2c
ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|input_addr_valid  ← THE BUG
ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|input_addr_ready
ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|state[1:0]
ed_top_wrapper_typ2|afu_top_inst|u_chmu_wrapper|araddr_h2c[32:0]
```

#### 3. Set Trigger Condition

Trigger on: `arvalid == 1` (capture when CXL sends read requests)

#### 4. Compile with SignalTap

1. Save SignalTap file (`.stp`) in project directory
2. **Processing** → **Start Compilation**
3. Program FPGA with new `.sof` file

#### 5. Capture Live Data

On Windows machine (where Quartus is installed):
1. Open SignalTap `.stp` file
2. Ensure USB Blaster connected to FPGA
3. **Processing** → **Run Analysis**
4. On server: Run memory workload to generate CXL traffic
   ```bash
   numactl --membind=1 dd if=/dev/zero of=/dev/null bs=1M count=100
   ```
5. SignalTap will trigger and show waveforms

#### 6. Analyze Waveforms

**Look for**:
- `arvalid` pulses (CXL sending requests)
- `state` transitions from IDLE → ARADDR
- **`input_addr_valid` behavior** (this is the bug!)
  - BUGGY: Stays 0 one cycle after entering ARADDR
  - FIXED: Goes high immediately in ARADDR state

### Signal Tap vs Debug CSRs

| Method | Pros | Cons | Use When |
|--------|------|------|----------|
| **SignalTap** | • Captures timing relationships<br>• Shows waveforms<br>• Can trigger on conditions<br>• See exact cycle-by-cycle behavior | • Requires recompile<br>• Limited sample depth<br>• Needs Quartus connected | Finding timing bugs,<br>understanding state machines |
| **Debug CSRs** | • No recompile needed<br>• Can read anytime via SSH<br>• Good for counters/status<br>• Easy to script | • Snapshot only<br>• No timing info<br>• Can't see relationships | Production monitoring,<br>quick status checks |

**Recommendation**:
- Use **Debug CSRs** first for quick diagnostics
- Use **SignalTap** if CSRs show unexpected values and you need to see timing

---

## Next Steps

1. ✅ Create `intel_modified_chmu` folder
2. ✅ Apply timing fix to chmu_wrapper.sv
3. ✅ Add debug signal ports to chmu_wrapper.sv
4. ✅ Wire signals through afu_top.sv
5. ⚠️ **TODO**: Wire signals in ed_top_wrapper_typ2.sv
6. ⚠️ **TODO**: Add CSR registers in custom_csr.sv
7. ⚠️ **TODO**: Compile and program FPGA
8. ⚠️ **TODO**: Test with pcimem to read debug CSRs
9. ⚠️ **TODO**: (Optional) Add SignalTap for detailed waveform capture

---

## Testing Protocol

### Phase 1: CSR Verification (After compilation)

```bash
# Test 1: Check if FPGA is running
pcimem resource2 0x0 w    # CSR[0] clock should be incrementing

# Test 2: Read all debug CSRs BEFORE workload
pcimem resource2 0xD0 w   # debug_axi_status
pcimem resource2 0xD8 w   # debug_fifo_status
pcimem resource2 0xE0 w   # debug_state_status ← KEY
pcimem resource2 0xE8 w   # debug_counter_status
pcimem resource2 0xF0 w   # debug_hotlist_status

# Test 3: Run workload
numactl --membind=1 dd if=/dev/zero of=/dev/null bs=1M count=100

# Test 4: Read debug CSRs AFTER workload
pcimem resource2 0xE0 w   # Should show state=2, input_addr_valid=1

# Test 5: Check CHMU is working
pcimem resource2 0x30 w   # CSR[6] queue length - should be > 0 now!
pcimem resource2 0x38 w   # CSR[7] migration events - should increment
```

### Phase 2: SignalTap Verification (Optional)

1. Run SignalTap capture
2. Trigger on arvalid
3. Verify input_addr_valid timing is correct
4. Confirm addresses reaching chmu_tracker

---

## File Locations

```
intel_modified_chmu/
├── common/
│   ├── chmu/
│   │   └── chmu_wrapper.sv          ← Timing fix + debug signals
│   ├── afu/
│   │   └── afu_top.sv                ← Debug signal passthrough
│   └── page_access_counter/
│       └── hdl/
│           └── custom_csr.sv         ← TODO: Add new CSRs
├── ed_top_wrapper_typ2.sv            ← TODO: Wire debug signals
└── DEBUG_INSTRUMENTATION.md          ← This file
```

---

## References

- Original bug analysis: `claude.md` (lines about handshaking bug)
- CSR map: `claude.md` (CSR register documentation)
- chmu_wrapper module: `common/chmu/chmu_wrapper.sv`
- custom_csr module: `common/page_access_counter/hdl/custom_csr.sv`
