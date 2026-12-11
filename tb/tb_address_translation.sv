`timescale 1ns/1ps

module tb_address_translation;

    localparam int PAGE_BITS = 12;

    logic clk, rst_n;
    logic req_valid;
    logic [31:0] vaddr;

    logic busy, done, page_fault, tlb_hit;
    logic [31:0] paddr;

    logic map_we, map_valid;
    logic [19:0] map_vpn, map_ppn;

    int wait_cycles;

    address_translation #(
        .PAGE_BITS(PAGE_BITS),
        .TLB_ENTRIES(8),
        .PT_ENTRIES(8)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),

        .req_valid(req_valid),
        .vaddr(vaddr),

        .busy(busy),
        .done(done),
        .page_fault(page_fault),
        .tlb_hit(tlb_hit),
        .paddr(paddr),

        .map_we(map_we),
        .map_valid(map_valid),
        .map_vpn(map_vpn),
        .map_ppn(map_ppn)
    );

    always #5 clk <= ~clk;

    task automatic program_page(
        input logic [19:0] vpn,
        input logic [19:0] ppn
    );
        @(negedge clk);
        map_we    = 1'b1;
        map_valid = 1'b1;
        map_vpn   = vpn;
        map_ppn   = ppn;

        @(negedge clk);
        map_we    = 1'b0;
        map_valid = 1'b0;
    endtask

    task automatic translate_and_check(
        input logic [31:0] address,
        input logic [31:0] expected_paddr,
        input logic expected_fault,
        input logic expect_hit
    );
        wait_cycles = 0;

        // Present the request.
        @(negedge clk);
        vaddr     = address;
        req_valid = 1'b1;

        #1;

        if (expect_hit) begin
            // A TLB hit must complete combinationally.
            if (tlb_hit !== 1'b1 || done !== 1'b1)
                $fatal(1, "FAIL: Expected immediate TLB hit for VA=%h",
                       address);

            if (page_fault !== 1'b0 || paddr !== expected_paddr)
                $fatal(1, "FAIL: Wrong hit response for VA=%h PA=%h",
                       address, paddr);

            @(negedge clk);
            req_valid = 1'b0;

            $display("PASS: TLB hit VA=%h PA=%h", address, paddr);
        end
        else begin
            // A miss must not complete immediately.
            if (tlb_hit !== 1'b0 || done !== 1'b0)
                $fatal(1, "FAIL: Expected TLB miss for VA=%h", address);

            @(negedge clk);
            req_valid = 1'b0;

            // Wait for the page-table walk response.
            while ((done !== 1'b1) && (wait_cycles < 30)) begin
                @(negedge clk);
                wait_cycles++;
            end

            #1;

            if (done !== 1'b1)
                $fatal(1, "FAIL: Translation timeout for VA=%h",
                       address);

            if (page_fault !== expected_fault)
                $fatal(1, "FAIL: Wrong page_fault for VA=%h",
                       address);

            if (!expected_fault && paddr !== expected_paddr)
                $fatal(1, "FAIL: VA=%h expected PA=%h got PA=%h",
                       address, expected_paddr, paddr);

            if (expected_fault)
                $display("PASS: Page fault VA=%h cycles=%0d",
                         address, wait_cycles);
            else
                $display("PASS: Page walk VA=%h PA=%h cycles=%0d",
                         address, paddr, wait_cycles);

            // Allow the TLB refill edge and return to IDLE.
            @(negedge clk);
        end

        if (busy !== 1'b0)
            $fatal(1, "FAIL: busy remained high after VA=%h", address);

    endtask

    initial begin
        clk       = 1'b0;
        rst_n     = 1'b0;
        req_valid = 1'b0;
        vaddr     = '0;

        map_we    = 1'b0;
        map_valid = 1'b0;
        map_vpn   = '0;
        map_ppn   = '0;

        repeat (3) @(negedge clk);
        rst_n = 1'b1;

        // Program two valid mappings.
        program_page(20'h00123, 20'h00456);
        program_page(20'h00789, 20'h00ABC);

        // Test 1: TLB miss, successful page-table walk.
        translate_and_check(
            32'h00123ABC,
            32'h00456ABC,
            1'b0,
            1'b0
        );

        // Test 2: Same VPN must now hit in the refilled TLB.
        translate_and_check(
            32'h00123ABC,
            32'h00456ABC,
            1'b0,
            1'b1
        );

        // Test 3: Second mapping, another page-table walk.
        translate_and_check(
            32'h00789ABC,
            32'h00ABCABC,
            1'b0,
            1'b0
        );

        // Test 4: Unmapped VPN must produce a page fault.
        translate_and_check(
            32'h00FED123,
            32'h00000000,
            1'b1,
            1'b0
        );

        $display("----------------------------------------");
        $display("PASS: All address translation tests passed!");
        $display("----------------------------------------");

        $finish;
    end

endmodule
