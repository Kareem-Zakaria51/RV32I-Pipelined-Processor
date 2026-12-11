`timescale 1ns/1ps

module tb_core;

    logic clk   = 1'b0;
    logic rst_n = 1'b0;

    logic map_we    = 1'b0;
    logic map_valid = 1'b0;
    logic [19:0] map_vpn = '0;
    logic [19:0] map_ppn = '0;

    logic page_fault;
logic monitor_enable = 1'b0;

    core_top dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .map_we    (map_we),
        .map_valid (map_valid),
        .map_vpn   (map_vpn),
        .map_ppn   (map_ppn),
        .page_fault(page_fault)
    );

    always #5 clk <= ~clk;

    integer trace_fd;
    string  program_hex;
    int     max_cycles;
    int     cycle_count = 0;

    int unsigned tlb_miss_count = 0;
    int unsigned tlb_hit_count  = 0;
    int unsigned mem_stall_count = 0;
    int unsigned page_fault_count = 0;

    initial begin
        if (!$value$plusargs("PROGRAM=%s", program_hex))
            program_hex = "tb/programs/sample_hazards.hex";

        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
            max_cycles = 1000;

        $dumpfile("dump.vcd");
        $dumpvars(0, tb_core);

        $readmemh(program_hex, dut.if_stage_inst.imem_inst.mem);

        trace_fd = $fopen("retire_log.txt", "w");
        if (trace_fd == 0)
            $fatal(1, "ERROR: could not open retire_log.txt");

        rst_n = 1'b0;
        repeat (2) @(posedge clk);

        // Program VPN 0 -> PPN 0.
        @(negedge clk);
        rst_n     = 1'b1;
        map_we    = 1'b1;
        map_valid = 1'b1;
        map_vpn   = 20'h00000;
        map_ppn   = 20'h00000;

        @(posedge clk);

        // Program VPN 1 -> PPN 1.
        @(negedge clk);
        map_vpn = 20'h00001;
        map_ppn = 20'h00001;

        @(posedge clk);

        @(negedge clk);
        map_we = 1'b0;
        monitor_enable = 1'b1;

        while (cycle_count < max_cycles) begin
            @(posedge clk);
            cycle_count++;
        end

        $fclose(trace_fd);
        $display("tb_core: reached MAX_CYCLES (%0d) on %s",
                 max_cycles, program_hex);
        $display("TLB coverage: misses=%0d hits=%0d stalls=%0d page_faults=%0d",
                 tlb_miss_count, tlb_hit_count,
                 mem_stall_count, page_fault_count);
        $finish;
    end

    // Count one miss when a new request first enters the walker.
    always @(posedge clk) begin
        if (monitor_enable) begin
            if (dut.mem_stage_inst.mem_req)
                $display("DBG t=%0t req=%b busy=%b done=%b hit=%b fault=%b ptw_done=%b ptw_valid=%b alu=%h current_vpn=%h req_vpn=%h entry0_valid=%b entry0_vpn=%h entry1_valid=%b entry1_vpn=%h",
                    $time,
                    dut.mem_stage_inst.mem_req,
                    dut.mem_stage_inst.translation_busy,
                    dut.mem_stage_inst.translation_done,
                    dut.mem_stage_inst.tlb_hit,
                    page_fault,
                    dut.mem_stage_inst.translation_inst.ptw_done,
                    dut.mem_stage_inst.translation_inst.ptw_valid,
                    dut.mem_stage_inst.alu_result,
                    dut.mem_stage_inst.translation_inst.vpn,
                    dut.mem_stage_inst.translation_inst.ptw_inst.req_vpn_q,
                    dut.mem_stage_inst.translation_inst.ptw_inst.valid_table[0],
                    dut.mem_stage_inst.translation_inst.ptw_inst.vpn_table[0],
                    dut.mem_stage_inst.translation_inst.ptw_inst.valid_table[1],
                    dut.mem_stage_inst.translation_inst.ptw_inst.vpn_table[1]);
            if (dut.mem_stage_inst.mem_req &&
                !dut.mem_stage_inst.tlb_hit &&
                !dut.mem_stage_inst.translation_busy &&
                !dut.mem_stage_inst.translation_done)
                tlb_miss_count <= tlb_miss_count + 1;

            if (dut.mem_stage_inst.mem_req &&
                dut.mem_stage_inst.tlb_hit &&
                dut.mem_stage_inst.translation_done)
                tlb_hit_count <= tlb_hit_count + 1;

            if (dut.mem_stall)
                mem_stall_count <= mem_stall_count + 1;

            if (page_fault)
                page_fault_count <= page_fault_count + 1;
        end
    end

    logic [31:0] retire_pc;
    assign retire_pc = dut.memwb_pc4_q - 32'd4;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // No retirement during reset.
        end else if (dut.memwb_valid_q) begin
            if (dut.memwb_ctrl_q.is_ebreak) begin
                $fclose(trace_fd);

                $display(
                    "tb_core: EBREAK retired at PC=0x%08h after %0d cycles (%s)",
                    retire_pc, cycle_count, program_hex
                );

                $display(
                    "TLB coverage: misses=%0d hits=%0d stalls=%0d page_faults=%0d",
                    tlb_miss_count, tlb_hit_count,
                    mem_stall_count, page_fault_count
                );

                if (tlb_miss_count == 0 ||
                    tlb_hit_count == 0 ||
                    mem_stall_count == 0)
                    $fatal(1, "TLB coverage failure: expected miss, hit and stall");

                if (page_fault_count != 0)
                    $fatal(1, "Unexpected page fault in core test");

                $display("PASS: TLB miss/hit/stall coverage observed");
                $finish;

            end else if (
                dut.memwb_ctrl_q.reg_write &&
                (dut.memwb_rd_addr_q != 5'd0)
            ) begin
                $fdisplay(
                    trace_fd, "%08h R %0d %08h",
                    retire_pc,
                    dut.memwb_rd_addr_q,
                    dut.memwb_wb_data_q
                );
            end else if (dut.memwb_ctrl_q.mem_write) begin
                $fdisplay(
                    trace_fd, "%08h M %08h %08h %0d",
                    retire_pc,
                    dut.memwb_store_addr_q,
                    dut.memwb_store_data_q,
                    dut.memwb_ctrl_q.mem_size
                );
            end
        end
    end

endmodule : tb_core
