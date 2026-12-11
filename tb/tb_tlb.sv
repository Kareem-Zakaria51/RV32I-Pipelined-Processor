

`timescale 1ns/1ps

module tb_tlb;

    localparam int PAGE_BITS = 12;

    logic clk;
    logic rst_n;
    logic lookup_valid;
    logic [31:0] vaddr;
    logic tlb_hit;
    logic [31:0] paddr;
    logic refill_en;
    logic [19:0] refill_vpn;
    logic [19:0] refill_ppn;

    tlb #(
        .ENTRIES(8),
        .PAGE_BITS(PAGE_BITS)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .lookup_valid(lookup_valid),
        .vaddr(vaddr),
        .tlb_hit(tlb_hit),
        .paddr(paddr),
        .refill_en(refill_en),
        .refill_vpn(refill_vpn),
        .refill_ppn(refill_ppn)
    );

    initial clk = 0;
    always #5 clk <= ~clk;

    task automatic refill(input logic [19:0] vpn,
                          input logic [19:0] ppn);
        begin
            @(negedge clk);
            refill_en  = 1;
            refill_vpn = vpn;
            refill_ppn = ppn;
            @(posedge clk);
            #1;
            refill_en = 0;
        end
    endtask

    task automatic check_hit(input logic [19:0] vpn,
                             input logic [19:0] expected_ppn);
        begin
            @(negedge clk);
            lookup_valid = 1;
            vaddr = {vpn, 12'hABC};
            #1;

            if (tlb_hit !== 1)
                $fatal(1, "FAIL: Expected hit for VPN %h", vpn);

            if (paddr !== {expected_ppn, 12'hABC})
                $fatal(1, "FAIL: Wrong PADDR for VPN %h", vpn);
        end
    endtask

    task automatic check_miss(input logic [19:0] vpn);
        begin
            @(negedge clk);
            lookup_valid = 1;
            vaddr = {vpn, 12'hABC};
            #1;

            if (tlb_hit !== 0)
                $fatal(1, "FAIL: Expected miss for VPN %h", vpn);
        end
    endtask

    initial begin
        rst_n = 0;
        lookup_valid = 0;
        vaddr = 0;
        refill_en = 0;
        refill_vpn = 0;
        refill_ppn = 0;

        // Reset
        repeat (2) @(posedge clk);
        #1;
        rst_n = 1;

        // Test 1: Empty TLB
        check_miss(20'h12345);

        // Test 2: Refill and lookup
        refill(20'h12345, 20'hABCDE);
        check_hit(20'h12345, 20'hABCDE);

        // Test 3: Different VPN must miss
        check_miss(20'h54321);

        // Test 4: Fill all 8 entries
        refill(20'h00001, 20'h10001);
        refill(20'h00002, 20'h10002);
        refill(20'h00003, 20'h10003);
        refill(20'h00004, 20'h10004);
        refill(20'h00005, 20'h10005);
        refill(20'h00006, 20'h10006);
        refill(20'h00007, 20'h10007);

        // TLB now contains 8 entries.
        // The oldest entry (12345) should still hit.
        check_hit(20'h12345, 20'hABCDE);

        // Test 5: Ninth new entry triggers FIFO replacement
        refill(20'h00008, 20'h10008);

        // Oldest entry should have been evicted
        check_miss(20'h12345);

        // New entry should hit
        check_hit(20'h00008, 20'h10008);

        // Other entries should remain
        check_hit(20'h00001, 20'h10001);
        check_hit(20'h00007, 20'h10007);

        $display("PASS: All TLB tests passed!");
        $finish;
    end

endmodule
