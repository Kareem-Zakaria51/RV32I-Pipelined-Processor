`timescale 1ns/1ps

module tb_mem_stage;

    import rv32i_pkg::*;

    logic clk;
    logic rst_n;

    logic valid;
    ctrl_t ctrl;
    logic [31:0] alu_result;
    logic [31:0] store_data;

    logic map_we;
    logic map_valid;
    logic [19:0] map_vpn;
    logic [19:0] map_ppn;

    logic mem_stall;
    logic page_fault;
    logic translation_done;
    logic [31:0] mem_rdata;

    logic saw_stall;

    mem_stage dut (
        .clk(clk),
        .rst_n(rst_n),
        .valid(valid),
        .ctrl(ctrl),
        .alu_result(alu_result),
        .store_data(store_data),
        .map_we(map_we),
        .map_valid(map_valid),
        .map_vpn(map_vpn),
        .map_ppn(map_ppn),
        .mem_stall(mem_stall),
        .page_fault(page_fault),
        .translation_done(translation_done),
        .mem_rdata(mem_rdata)
    );

    always #5 clk <= ~clk;

    always @(negedge clk) begin
        if (valid && (ctrl.mem_read || ctrl.mem_write)) begin
            $display("DBG t=%0t req=%b done=%b busy=%b hit=%b stall=%b saw=%b state=%b",
                     $time, dut.mem_req, translation_done,
                     dut.translation_busy, dut.tlb_hit,
                     mem_stall, saw_stall, dut.translation_inst.state_q);
        end
        if (mem_stall)
            saw_stall <= 1'b1;
    end

    initial begin
        clk = 0;
        rst_n = 0;
        valid = 0;
        ctrl = '0;
        alu_result = 0;
        store_data = 0;

        map_we = 0;
        map_valid = 0;
        map_vpn = 0;
        map_ppn = 0;

        saw_stall = 0;

        repeat (3) @(posedge clk);
        @(negedge clk);
        rst_n = 1;

        // Program VPN 0x00010 -> PPN 0x00001.
        map_we = 1;
        map_valid = 1;
        map_vpn = 20'h00010;
        map_ppn = 20'h00001;

        @(negedge clk);
        map_we = 0;

        // STORE: VA 0x00010ABC -> PA 0x00001ABC.
        ctrl.mem_write = 1;
        ctrl.mem_size = 2'b10;
        alu_result = 32'h00010ABC;
        store_data = 32'hDEADBEEF;
        valid = 1;

        wait (translation_done);
        if (page_fault)
            $fatal(1, "Unexpected page fault during STORE");

        @(posedge clk);
        #1;

        if (!saw_stall)
            $fatal(1, "Expected a stall during the first page walk");

        $display("PASS: STORE translation completed after page walk");

        @(negedge clk);
        valid = 0;
        ctrl = '0;

        // LOAD the same virtual address. This should be a TLB hit.
        @(negedge clk);
        ctrl.mem_read = 1;
        ctrl.mem_size = 2'b10;
        alu_result = 32'h00010ABC;
        valid = 1;

        #1;
        if (!translation_done || !dut.translation_inst.tlb_hit)
            $fatal(1, "Expected TLB hit on second access");

        if (mem_rdata !== 32'hDEADBEEF)
            $fatal(1, "LOAD mismatch: expected DEADBEEF, got %h",
                   mem_rdata);

        $display("PASS: TLB hit and LOAD data = %h", mem_rdata);

        @(posedge clk);
        #1;
        @(negedge clk);
        valid = 0;
        ctrl = '0;

        // Access an unmapped VPN: must page fault.
        @(negedge clk);
        alu_result = 32'h00020123;
        ctrl.mem_read = 1;
        ctrl.mem_size = 2'b10;
        valid = 1;

        wait (page_fault);

        if (!translation_done)
            $fatal(1, "Page fault must complete the translation request");

        if (mem_rdata !== 32'b0)
            $fatal(1, "Faulting LOAD must not return memory data");

        $display("PASS: Unmapped VPN raises page fault");

        @(posedge clk);
        #1;
        @(negedge clk);
        valid = 0;

        $display("------------------------------------");
        $display("PASS: All MEM stage tests passed!");
        $display("------------------------------------");

        $finish;
    end

    initial begin
        #5000;
        $fatal(1, "Testbench timeout");
    end

endmodule
