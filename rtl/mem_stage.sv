`timescale 1ns/1ps

module mem_stage import rv32i_pkg::*; #(
    parameter int PAGE_BITS   = 12,
    parameter int TLB_ENTRIES = 8,
    parameter int PT_ENTRIES  = 8
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        valid,
    input  ctrl_t       ctrl,
    input  logic [31:0] alu_result,
    input  logic [31:0] store_data,

    input  logic        map_we,
    input  logic        map_valid,
    input  logic [(31-PAGE_BITS):0] map_vpn,
    input  logic [(31-PAGE_BITS):0] map_ppn,

    output logic        mem_stall,
    output logic        page_fault,
    output logic        translation_done,
    output logic [31:0] mem_rdata
);

    logic        mem_req;
    logic        translation_busy;
    logic        tlb_hit;
    logic [31:0] physical_addr;
    logic [31:0] dmem_rdata;
    logic        dmem_we;

    assign mem_req = valid && (ctrl.mem_read || ctrl.mem_write);

    address_translation #(
        .TLB_ENTRIES(TLB_ENTRIES),
        .PAGE_BITS(PAGE_BITS),
        .PT_ENTRIES(PT_ENTRIES)
    ) translation_inst (
        .clk(clk),
        .rst_n(rst_n),
        .req_valid(mem_req),
        .vaddr(alu_result),
        .map_we(map_we),
        .map_valid(map_valid),
        .map_vpn(map_vpn),
        .map_ppn(map_ppn),
        .busy(translation_busy),
        .done(translation_done),
        .page_fault(page_fault),
        .tlb_hit(tlb_hit),
        .paddr(physical_addr)
    );

    assign mem_stall = mem_req && !translation_done &&
                       (translation_busy || !tlb_hit);

    assign dmem_we = mem_req && ctrl.mem_write &&
                     translation_done && !page_fault;

    dmem #(
        .BYTES(16384)
    ) dmem_inst (
        .clk(clk),
        .addr(physical_addr),
        .wdata(store_data),
        .we(dmem_we),
        .size(ctrl.mem_size),
        .is_unsigned(ctrl.mem_unsigned),
        .rdata(dmem_rdata)
    );

    always_comb begin
        mem_rdata = 32'b0;
        if (mem_req && ctrl.mem_read && translation_done && !page_fault)
            mem_rdata = dmem_rdata;
    end

endmodule
