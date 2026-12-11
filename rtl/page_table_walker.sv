`timescale 1ns/1ps


module page_table_walker #(
    parameter int PT_ENTRIES = 8,
    parameter int VPN_WIDTH  = 20,
    parameter int PPN_WIDTH  = 20
) (
    input  logic                 clk,
    input  logic                 rst_n,

    input  logic                 req_valid,
    input  logic [VPN_WIDTH-1:0] req_vpn,

    input  logic                 map_we,
    input  logic                 map_valid,
    input  logic [VPN_WIDTH-1:0] map_vpn,
    input  logic [PPN_WIDTH-1:0] map_ppn,

    output logic                 busy,
    output logic                 done,
    output logic                 pte_valid,
    output logic [PPN_WIDTH-1:0] resp_ppn
);

    localparam int INDEX_WIDTH =
        (PT_ENTRIES <= 1) ? 1 : $clog2(PT_ENTRIES);

    typedef enum logic {
        IDLE,
        WALK
    } state_t;

    state_t state_q;

    logic [VPN_WIDTH-1:0] vpn_table [0:PT_ENTRIES-1];
    logic [PPN_WIDTH-1:0] ppn_table [0:PT_ENTRIES-1];
    logic                 valid_table [0:PT_ENTRIES-1];

    logic [VPN_WIDTH-1:0] req_vpn_q;
    logic [INDEX_WIDTH-1:0] index_q;

    integer map_target_index;

    // Find an existing mapping, otherwise the first free entry.
    always_comb begin
        map_target_index = -1;

        for (int i = 0; i < PT_ENTRIES; i++) begin
            if (valid_table[i] &&
                vpn_table[i] == map_vpn &&
                map_target_index == -1) begin
                map_target_index = i;
            end
        end

        if (map_target_index == -1 && map_valid) begin
            for (int i = 0; i < PT_ENTRIES; i++) begin
                if (!valid_table[i] && map_target_index == -1) begin
                    map_target_index = i;
                end
            end
        end
    end

    assign busy = (state_q == WALK);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q   <= IDLE;
            req_vpn_q <= '0;
            index_q   <= '0;
            done      <= 1'b0;
            pte_valid <= 1'b0;
            resp_ppn  <= '0;

            for (int i = 0; i < PT_ENTRIES; i++) begin
                vpn_table[i]   <= '0;
                ppn_table[i]   <= '0;
                valid_table[i] <= 1'b0;
            end
        end else begin
            done <= 1'b0;

            // Update or invalidate one page-table entry.
            if (map_we && map_target_index >= 0) begin
                if (map_valid) begin
                    vpn_table[map_target_index]   <= map_vpn;
                    ppn_table[map_target_index]   <= map_ppn;
                    valid_table[map_target_index] <= 1'b1;
                end else begin
                    valid_table[map_target_index] <= 1'b0;
                end
            end

            case (state_q)
                IDLE: begin
                    if (req_valid) begin
                        req_vpn_q <= req_vpn;
                        index_q   <= '0;
                        pte_valid <= 1'b0;
                        resp_ppn  <= '0;
                        state_q   <= WALK;
                    end
                end

                WALK: begin
                    if (valid_table[index_q] &&
                        vpn_table[index_q] == req_vpn_q) begin

                        resp_ppn  <= ppn_table[index_q];
                        pte_valid <= 1'b1;
                        done      <= 1'b1;
                        state_q   <= IDLE;

                    end else if (
                        index_q == INDEX_WIDTH'(PT_ENTRIES - 1)
                    ) begin

                        resp_ppn  <= '0;
                        pte_valid <= 1'b0;
                        done      <= 1'b1;
                        state_q   <= IDLE;

                    end else begin
                        index_q <= index_q + 1'b1;
                    end
                end

                default: begin
                    state_q <= IDLE;
                end
            endcase
        end
    end

endmodule
