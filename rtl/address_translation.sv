`timescale 1ns/1ps

module address_translation #(
    parameter int TLB_ENTRIES = 8,
    parameter int PAGE_BITS   = 12,
    parameter int PT_ENTRIES  = 8
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        req_valid,
    input  logic [31:0] vaddr,

    input  logic        map_we,
    input  logic        map_valid,
    input  logic [(31-PAGE_BITS):0] map_vpn,
    input  logic [(31-PAGE_BITS):0] map_ppn,

    output logic        busy,
    output logic        done,
    output logic        page_fault,
    output logic        tlb_hit,
    output logic [31:0] paddr
);

    localparam int VPN_WIDTH = 32 - PAGE_BITS;

    typedef enum logic [1:0] {
        IDLE,
        WALK,
        RESP
    } state_t;

    state_t state_q;

    logic [VPN_WIDTH-1:0] vpn;
    logic [PAGE_BITS-1:0] page_offset;

    logic [VPN_WIDTH-1:0] saved_vpn;
    logic [PAGE_BITS-1:0] saved_offset;

    logic [31:0] tlb_paddr;
    logic        tlb_lookup_valid;
    logic        tlb_refill_en;

    logic        ptw_req_valid;
    logic        ptw_busy;
    logic        ptw_done;
    logic        ptw_valid;
    logic [VPN_WIDTH-1:0] ptw_ppn;

    assign vpn         = vaddr[31:PAGE_BITS];
    assign page_offset = vaddr[PAGE_BITS-1:0];

    // TLB
    tlb #(
        .ENTRIES(TLB_ENTRIES),
        .PAGE_BITS(PAGE_BITS)
    ) tlb_inst (
        .clk(clk),
        .rst_n(rst_n),

        .lookup_valid(tlb_lookup_valid),
        .vaddr(vaddr),
        .tlb_hit(tlb_hit),
        .paddr(tlb_paddr),

        .refill_en(tlb_refill_en),
        .refill_vpn(saved_vpn),
        .refill_ppn(ptw_ppn)
    );

    // Page Table Walker
    page_table_walker #(
        .PT_ENTRIES(PT_ENTRIES),
        .VPN_WIDTH(VPN_WIDTH),
        .PPN_WIDTH(VPN_WIDTH)
    ) ptw_inst (
        .clk(clk),
        .rst_n(rst_n),

        .req_valid(ptw_req_valid),
        .req_vpn(saved_vpn),

        .map_we(map_we),
        .map_valid(map_valid),
        .map_vpn(map_vpn),
        .map_ppn(map_ppn),

        .busy(ptw_busy),
        .done(ptw_done),
        .pte_valid(ptw_valid),
        .resp_ppn(ptw_ppn)
    );

    // Control signals
    always_comb begin
        tlb_lookup_valid = (state_q == IDLE) && req_valid;

        ptw_req_valid =
            (state_q == WALK) && !ptw_busy && !ptw_done;

        // Refill TLB after a successful page walk.
        tlb_refill_en =
            (state_q == RESP) && ptw_valid;

        busy = (state_q == WALK);

        // A hit completes immediately.
        // A miss completes after the page walk.
        done =
            ((state_q == IDLE) && req_valid && tlb_hit) ||
            (state_q == RESP);

        page_fault =
            (state_q == RESP) && !ptw_valid;

        paddr = 32'b0;

        if ((state_q == IDLE) && req_valid && tlb_hit)
            paddr = tlb_paddr;
        else if ((state_q == RESP) && ptw_valid)
            paddr = {ptw_ppn, saved_offset};
    end

    // FSM
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q      <= IDLE;
            saved_vpn    <= '0;
            saved_offset <= '0;
        end else begin
            case (state_q)

                IDLE: begin
                    if (req_valid && !tlb_hit) begin
                        saved_vpn    <= vpn;
                        saved_offset <= page_offset;
                        state_q      <= WALK;
                    end
                end

                WALK: begin
                    if (ptw_done)
                        state_q <= RESP;
                end

                RESP: begin
                    state_q <= IDLE;
                end

                default: begin
                    state_q <= IDLE;
                end

            endcase
        end
    end

endmodule
