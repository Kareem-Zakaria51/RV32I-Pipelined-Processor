`timescale 1ns/1ps


module tlb #(
    parameter int ENTRIES   = 8,
    parameter int PAGE_BITS = 12
) (
    input  logic        clk,
    input  logic        rst_n,

    // Lookup interface
    input  logic        lookup_valid,
    input  logic [31:0] vaddr,
    output logic        tlb_hit,
    output logic [31:0] paddr,

    // Refill interface
    input  logic                    refill_en,
    input  logic [31-PAGE_BITS:0]   refill_vpn,
    input  logic [31-PAGE_BITS:0]   refill_ppn
);

    localparam int VPN_W = 32 - PAGE_BITS;
    localparam int PTR_W = (ENTRIES <= 1) ? 1 : $clog2(ENTRIES);

    // TLB storage
    logic [VPN_W-1:0] vpn_array [0:ENTRIES-1];
    logic [VPN_W-1:0] ppn_array [0:ENTRIES-1];
    logic             valid_array [0:ENTRIES-1];

    // FIFO replacement pointer
    logic [PTR_W-1:0] fifo_ptr;

    // Lookup signals
    logic [VPN_W-1:0] lookup_vpn;
    logic [VPN_W-1:0] lookup_ppn;
    logic            hit_found;

    assign lookup_vpn = vaddr[31:PAGE_BITS];

    // Combinational lookup
    always_comb begin
        hit_found  = 1'b0;
        lookup_ppn = '0;

        for (int i = 0; i < ENTRIES; i++) begin
            if (valid_array[i] &&
                vpn_array[i] == lookup_vpn &&
                !hit_found) begin

                hit_found  = 1'b1;
                lookup_ppn = ppn_array[i];
            end
        end
    end

    assign tlb_hit = lookup_valid && hit_found;

    assign paddr = tlb_hit
                 ? {lookup_ppn, vaddr[PAGE_BITS-1:0]}
                 : 32'b0;

    // Refill index selection
    integer match_idx;
    integer free_idx;
    logic [PTR_W-1:0] target_idx;

    always_comb begin
        match_idx  = -1;
        free_idx   = -1;
        target_idx = '0;

        for (int i = 0; i < ENTRIES; i++) begin
            if (valid_array[i] &&
                vpn_array[i] == refill_vpn) begin
                match_idx = i;
            end

            if (!valid_array[i] && free_idx == -1) begin
                free_idx = i;
            end
        end

        if (match_idx != -1)
            target_idx = PTR_W'(match_idx);
        else if (free_idx != -1)
            target_idx = PTR_W'(free_idx);
        else
            target_idx = fifo_ptr;
    end

    // Sequential refill
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fifo_ptr <= '0;

            for (int i = 0; i < ENTRIES; i++) begin
                valid_array[i] <= 1'b0;
                vpn_array[i]   <= '0;
                ppn_array[i]   <= '0;
            end

        end else if (refill_en) begin

            vpn_array[target_idx]   <= refill_vpn;
            ppn_array[target_idx]   <= refill_ppn;
            valid_array[target_idx] <= 1'b1;

            // Advance FIFO only when replacing
            // an already occupied entry.
            if (match_idx == -1 && free_idx == -1) begin
                if (fifo_ptr == PTR_W'(ENTRIES-1))
                    fifo_ptr <= '0;
                else
                    fifo_ptr <= fifo_ptr + 1'b1;
            end
        end
    end

endmodule
