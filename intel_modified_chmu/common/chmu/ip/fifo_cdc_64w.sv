// =============================================================================
// CHMU Dual-Clock FIFO (64-bit width, 16 entries)
// Clock Domain Crossing FIFO using gray-code pointers
// Used for crossing CHMU signals from eclk (400MHz) to aclk (125MHz)
// =============================================================================

module fifo_cdc_64w #(
    parameter DATA_WIDTH = 64,
    parameter DEPTH = 16,
    parameter ADDR_WIDTH = 4  // log2(DEPTH)
)(
    // Write side (eclk domain - 400MHz)
    input  logic                    wrclk,
    input  logic                    wrrst_n,
    input  logic [DATA_WIDTH-1:0]   data,
    input  logic                    wrreq,
    output logic                    wrfull,

    // Read side (aclk domain - 125MHz)
    input  logic                    rdclk,
    input  logic                    rdrst_n,
    input  logic                    rdreq,
    output logic [DATA_WIDTH-1:0]   q,
    output logic                    rdempty
);

    // Memory array
    logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Write pointer (wrclk domain)
    logic [ADDR_WIDTH:0] wr_ptr_bin;       // Binary write pointer
    logic [ADDR_WIDTH:0] wr_ptr_gray;      // Gray-coded write pointer
    logic [ADDR_WIDTH:0] rd_ptr_gray_sync1, rd_ptr_gray_sync2;  // Synchronized read pointer

    // Read pointer (rdclk domain)
    logic [ADDR_WIDTH:0] rd_ptr_bin;       // Binary read pointer
    logic [ADDR_WIDTH:0] rd_ptr_gray;      // Gray-coded read pointer
    logic [ADDR_WIDTH:0] wr_ptr_gray_sync1, wr_ptr_gray_sync2;  // Synchronized write pointer

    // Binary to Gray conversion
    function logic [ADDR_WIDTH:0] bin2gray(logic [ADDR_WIDTH:0] bin);
        return bin ^ (bin >> 1);
    endfunction

    // Gray to Binary conversion
    function logic [ADDR_WIDTH:0] gray2bin(logic [ADDR_WIDTH:0] gray);
        logic [ADDR_WIDTH:0] bin;
        bin[ADDR_WIDTH] = gray[ADDR_WIDTH];
        for (int i = ADDR_WIDTH-1; i >= 0; i--)
            bin[i] = bin[i+1] ^ gray[i];
        return bin;
    endfunction

    // ==========================================================================
    // Write Side Logic (wrclk domain)
    // ==========================================================================

    // Synchronize read pointer to write clock domain
    always_ff @(posedge wrclk or negedge wrrst_n) begin
        if (!wrrst_n) begin
            rd_ptr_gray_sync1 <= '0;
            rd_ptr_gray_sync2 <= '0;
        end else begin
            rd_ptr_gray_sync1 <= rd_ptr_gray;
            rd_ptr_gray_sync2 <= rd_ptr_gray_sync1;
        end
    end

    // Write pointer update
    always_ff @(posedge wrclk or negedge wrrst_n) begin
        if (!wrrst_n) begin
            wr_ptr_bin <= '0;
            wr_ptr_gray <= '0;
        end else if (wrreq && !wrfull) begin
            wr_ptr_bin <= wr_ptr_bin + 1'b1;
            wr_ptr_gray <= bin2gray(wr_ptr_bin + 1'b1);
        end
    end

    // Write data to memory
    always_ff @(posedge wrclk) begin
        if (wrreq && !wrfull)
            mem[wr_ptr_bin[ADDR_WIDTH-1:0]] <= data;
    end

    // Full flag generation
    // Full when write pointer is one complete cycle ahead of read pointer
    wire [ADDR_WIDTH:0] rd_ptr_bin_wrclk = gray2bin(rd_ptr_gray_sync2);
    assign wrfull = (wr_ptr_bin[ADDR_WIDTH] != rd_ptr_bin_wrclk[ADDR_WIDTH]) &&
                    (wr_ptr_bin[ADDR_WIDTH-1:0] == rd_ptr_bin_wrclk[ADDR_WIDTH-1:0]);

    // ==========================================================================
    // Read Side Logic (rdclk domain)
    // ==========================================================================

    // Synchronize write pointer to read clock domain
    always_ff @(posedge rdclk or negedge rdrst_n) begin
        if (!rdrst_n) begin
            wr_ptr_gray_sync1 <= '0;
            wr_ptr_gray_sync2 <= '0;
        end else begin
            wr_ptr_gray_sync1 <= wr_ptr_gray;
            wr_ptr_gray_sync2 <= wr_ptr_gray_sync1;
        end
    end

    // Read pointer update
    always_ff @(posedge rdclk or negedge rdrst_n) begin
        if (!rdrst_n) begin
            rd_ptr_bin <= '0;
            rd_ptr_gray <= '0;
        end else if (rdreq && !rdempty) begin
            rd_ptr_bin <= rd_ptr_bin + 1'b1;
            rd_ptr_gray <= bin2gray(rd_ptr_bin + 1'b1);
        end
    end

    // Read data from memory (registered output)
    always_ff @(posedge rdclk or negedge rdrst_n) begin
        if (!rdrst_n)
            q <= '0;
        else if (!rdempty)
            q <= mem[rd_ptr_bin[ADDR_WIDTH-1:0]];
    end

    // Empty flag generation
    // Empty when read pointer equals write pointer
    assign rdempty = (rd_ptr_gray == wr_ptr_gray_sync2);

endmodule
