// ============================================================
// tb_core.sv — Verilator 5+ self-checking testbench harness.
//
// Loads a .hex program into instruction memory, dumps waveforms
// to dump.vcd, writes retirement traces to retire_log.txt, and
// halts cleanly when EBREAK retires (or after MAX_CYCLES).
//
// Log format (matches sw/golden_model.py):
//   <pc_hex> R <rd_dec> <wdata_hex>          (reg writes, rd != 0)
//   <pc_hex> M <addr_hex> <data_hex> <size>  (stores)
// ============================================================
`timescale 1ns/1ps

module tb_core;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;

  core_top dut (
      .clk  (clk),
      .rst_n(rst_n)
  );

  always #5 clk <= ~clk;

  integer trace_fd;
  string  program_hex;
  int     max_cycles;
  int     cycle_count = 0;

  initial begin
    if (!$value$plusargs("PROGRAM=%s", program_hex))
      program_hex = "tb/programs/sample_hazards.hex";
    if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
      max_cycles = 1000;

    $dumpfile("dump.vcd");
    $dumpvars(0, tb_core);

    $readmemh(program_hex, dut.if_stage_inst.imem_inst.mem);

    trace_fd = $fopen("retire_log.txt", "w");
    if (trace_fd == 0) begin
      $fatal(1, "ERROR: could not open retire_log.txt for writing");
    end

    rst_n = 1'b0;
    repeat (2) @(posedge clk);
    rst_n = 1'b1;

    while (cycle_count < max_cycles) begin
      @(posedge clk);
      cycle_count++;
    end

    $fclose(trace_fd);
    $display("tb_core: reached MAX_CYCLES (%0d) on %s", max_cycles, program_hex);
    $finish;
  end

  logic [31:0] retire_pc;
  assign retire_pc = dut.memwb_pc4_q - 32'd4;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      // Held in reset: no trace logging
    end else if (dut.memwb_valid_q) begin
      if (dut.memwb_ctrl_q.is_ebreak) begin
        $fclose(trace_fd);
        $display("tb_core: EBREAK retired at PC=0x%08h after %0d cycles (%s)",
                 retire_pc, cycle_count, program_hex);
        $finish;
      end else if (dut.memwb_ctrl_q.reg_write && (dut.memwb_rd_addr_q != 5'd0)) begin
        $fdisplay(trace_fd, "%08h R %0d %08h",
                  retire_pc, dut.memwb_rd_addr_q, dut.memwb_wb_data_q);
      end else if (dut.memwb_ctrl_q.mem_write) begin
        $fdisplay(trace_fd, "%08h M %08h %08h %0d",
                  retire_pc, dut.memwb_store_addr_q, dut.memwb_store_data_q,
                  dut.memwb_ctrl_q.mem_size);
      end
    end
  end


  // ================= Load-Use Functional Coverage (Bonus) =================
  logic cov_lu_stall;
  logic cov_lu_rs1_match;
  logic cov_lu_rs2_match;
  logic cov_lu_rs1_only;
  logic cov_lu_rs2_only;
  logic cov_lu_both;
  logic cov_lu_x0_no_stall;
  logic cov_lu_prev;
  logic cov_lu_prev2;
  logic cov_lu_memwb_fwd;

  int cov_cnt_total;
  int cov_cnt_rs1_only;
  int cov_cnt_rs2_only;
  int cov_cnt_both;
  int cov_cnt_x0_no_stall;
  int cov_cnt_memwb_fwd;

  assign cov_lu_stall       = dut.hazard_unit_inst.stall_if &&
                              dut.hazard_unit_inst.stall_id &&
                              dut.hazard_unit_inst.bubble_ex;
  assign cov_lu_rs1_match   = (dut.hazard_unit_inst.idex_rd_addr == dut.hazard_unit_inst.id_rs1_addr);
  assign cov_lu_rs2_match   = (dut.hazard_unit_inst.idex_rd_addr == dut.hazard_unit_inst.id_rs2_addr);
  assign cov_lu_rs1_only    = cov_lu_stall &&  cov_lu_rs1_match && !cov_lu_rs2_match;
  assign cov_lu_rs2_only    = cov_lu_stall && !cov_lu_rs1_match &&  cov_lu_rs2_match;
  assign cov_lu_both        = cov_lu_stall &&  cov_lu_rs1_match &&  cov_lu_rs2_match;
  assign cov_lu_x0_no_stall = dut.hazard_unit_inst.idex_mem_read &&
                              (dut.hazard_unit_inst.idex_rd_addr == 5'd0) &&
                              !cov_lu_stall;
  assign cov_lu_memwb_fwd   = cov_lu_prev2 &&
                              ((dut.hazard_unit_inst.fwd_a_sel == 2'b10) ||
                               (dut.hazard_unit_inst.fwd_b_sel == 2'b10));

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cov_lu_prev         <= 1'b0;
      cov_lu_prev2        <= 1'b0;
      cov_cnt_total       <= 0;
      cov_cnt_rs1_only    <= 0;
      cov_cnt_rs2_only    <= 0;
      cov_cnt_both        <= 0;
      cov_cnt_x0_no_stall <= 0;
      cov_cnt_memwb_fwd   <= 0;
    end else begin
      cov_lu_prev  <= cov_lu_stall;
      cov_lu_prev2 <= cov_lu_prev;

      if (cov_lu_stall)       cov_cnt_total       <= cov_cnt_total + 1;
      if (cov_lu_rs1_only)    cov_cnt_rs1_only    <= cov_cnt_rs1_only + 1;
      if (cov_lu_rs2_only)    cov_cnt_rs2_only    <= cov_cnt_rs2_only + 1;
      if (cov_lu_both)        cov_cnt_both        <= cov_cnt_both + 1;
      if (cov_lu_x0_no_stall) cov_cnt_x0_no_stall <= cov_cnt_x0_no_stall + 1;
      if (cov_lu_memwb_fwd)   cov_cnt_memwb_fwd   <= cov_cnt_memwb_fwd + 1;

      cover (cov_lu_stall);
      cover (cov_lu_rs1_only);
      cover (cov_lu_rs2_only);
      cover (cov_lu_both);
      cover (cov_lu_x0_no_stall);
      cover (cov_lu_memwb_fwd);
    end
  end

  final begin
    $display("=== Load-Use Coverage Summary (%s) ===", program_hex);
    $display("  load_use_stall_total    : %0d", cov_cnt_total);
    $display("  load_use_rs1_only       : %0d", cov_cnt_rs1_only);
    $display("  load_use_rs2_only       : %0d", cov_cnt_rs2_only);
    $display("  load_use_both_rs1_rs2   : %0d", cov_cnt_both);
    $display("  load_to_x0_no_stall     : %0d", cov_cnt_x0_no_stall);
    $display("  load_use_then_memwb_fwd : %0d", cov_cnt_memwb_fwd);
  end

endmodule : tb_core
