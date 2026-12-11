
`timescale 1ns/1ps

module tb_page_table_walker;

    logic clk = 0;
    logic rst_n = 0;

    logic req_valid;
    logic [19:0] req_vpn;

    logic map_we;
    logic map_valid;
    logic [19:0] map_vpn;
    logic [19:0] map_ppn;

    logic busy;
    logic done;
    logic pte_valid;
    logic [19:0] resp_ppn;

    page_table_walker dut (
        .clk(clk),
        .rst_n(rst_n),
        .req_valid(req_valid),
        .req_vpn(req_vpn),
        .map_we(map_we),
        .map_valid(map_valid),
        .map_vpn(map_vpn),
        .map_ppn(map_ppn),
        .busy(busy),
        .done(done),
        .pte_valid(pte_valid),
        .resp_ppn(resp_ppn)
    );

    always #5 clk <= ~clk;

    // Add a VPN-to-PPN mapping.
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

    // Request a page-table walk and check its response.
    task automatic walk_page(
        input logic [19:0] vpn,
        input logic expected_valid,
        input logic [19:0] expected_ppn
    );
        @(negedge clk);
        req_vpn   = vpn;
        req_valid = 1'b1;

        @(negedge clk);
        req_valid = 1'b0;

        wait(done);
        #1;

        if (busy !== 1'b0)
            $fatal(1, "ERROR: Busy still asserted after completion");

        if (pte_valid !== expected_valid)
            $fatal(1, "ERROR: Validity mismatch for VPN %h", vpn);

        if (expected_valid && resp_ppn !== expected_ppn)
            $fatal(1, "ERROR: PPN mismatch for VPN %h", vpn);

        $display("PASS: VPN=%h valid=%b PPN=%h",
                 vpn, pte_valid, resp_ppn);

        @(negedge clk);
    endtask

    initial begin
        req_valid = 0;
        req_vpn   = 0;

        map_we    = 0;
        map_valid = 0;
        map_vpn   = 0;
        map_ppn   = 0;

        // Reset
        repeat (2) @(negedge clk);
        rst_n = 1;

        // Program page-table mappings
        program_page(20'h00123, 20'h00456);
        program_page(20'h00789, 20'h00ABC);

        // Test successful translations
        walk_page(20'h00123, 1'b1, 20'h00456);
        walk_page(20'h00789, 1'b1, 20'h00ABC);

        // Test an unmapped page
        walk_page(20'h00FED, 1'b0, 20'h00000);

        $display("--------------------------------");
        $display("PASS: All page table walker tests passed!");
        $display("--------------------------------");

        $finish;
    end

    initial begin
        #5000;
        $fatal(1, "ERROR: Testbench timeout");
    end

endmodule
