# ============================================================
# phase1_hazards.s — Comprehensive Phase 1 Hazard Test Suite
# Covers:
#   1. EX/MEM forwarding (rs1, rs2, both)
#   2. MEM/WB forwarding (rs1, rs2)
#   3. Forwarding priority (EX/MEM overrides MEM/WB)
#   4. x0 write protection (no forwarding from x0)
#   5. WB-to-ID register file bypass (3-cycle RAW)
#   6. Load-use stall (rs1, rs2, both, sw data, lw base, load-over-addi)
#   7. Load to x0 (no stall, x0 remains 0)
#   8. Chained load-use + EX/MEM forwarding
# ============================================================

# --- 1. EX/MEM Forwarding (rs1, rs2, both) ---
    addi x1, x0, 10        # x1 = 10 (0x0a)
    add  x2, x1, x0        # EX/MEM fwd on rs1 -> x2 = 10
    add  x3, x0, x2        # EX/MEM fwd on rs2 -> x3 = 10
    add  x4, x3, x3        # EX/MEM fwd on both -> x4 = 20 (0x14)

# --- 2. MEM/WB Forwarding ---
    addi x5, x0, 7         # x5 = 7
    addi x6, x0, 3         # x6 = 3
    add  x7, x5, x0        # MEM/WB fwd on rs1 -> x7 = 7
    add  x8, x0, x6        # MEM/WB fwd on rs2 -> x8 = 3

# --- 3. Forwarding Priority (EX/MEM over MEM/WB) ---
    addi x9, x0, 100       # older write (MEM/WB)
    addi x9, x0, 25        # newer write (EX/MEM)
    add  x10, x9, x9       # must pick 25 -> x10 = 50 (0x32)

# --- 4. x0 Protection ---
    addi x0, x0, 99        # attempt to write x0
    add  x11, x0, x1       # EX/MEM x0 check -> x11 = 10
    addi x0, x0, 55        # attempt to write x0
    addi x12, x0, 4        # x12 = 4
    add  x13, x12, x0      # MEM/WB x0 check -> x13 = 4

# --- 5. WB-to-ID Bypass (3-cycle RAW) ---
    addi x14, x0, 42       # x14 = 42 (0x2a)
    addi x15, x0, 1        # x15 = 1
    addi x16, x0, 2        # x16 = 2
    add  x17, x14, x15     # WB-to-ID on x14, MEM/WB on x15 -> x17 = 43 (0x2b)

# --- 6. Load-Use Stalls (rs1, rs2, both, sw data, lw base, load-over-addi) ---
    sw   x4, 0(x0)         # mem[0] = 20
    sw   x10, 4(x0)        # mem[4] = 50
    sw   x14, 8(x0)        # mem[8] = 42

    lw   x18, 0(x0)        # x18 = 20
    add  x19, x18, x5      # Load-use stall on rs1 -> x19 = 27 (0x1b)

    lw   x20, 4(x0)        # x20 = 50
    add  x21, x5, x20      # Load-use stall on rs2 -> x21 = 57 (0x39)

    lw   x22, 8(x0)        # x22 = 42
    add  x23, x22, x22     # Load-use stall on both -> x23 = 84 (0x54)

    lw   x24, 0(x0)        # x24 = 20
    sw   x24, 12(x0)       # Load-use stall on sw data (rs2) -> mem[12] = 20

    addi x25, x0, 12       # x25 = 12
    sw   x25, 16(x0)       # EX/MEM fwd on sw data -> mem[16] = 12
    lw   x26, 16(x0)       # x26 = 12
    lw   x27, 0(x26)       # Load-use stall on lw base (rs1) -> x27 = mem[12] = 20

    addi x28, x0, 99       # older writer to x28
    lw   x28, 4(x0)        # newer load to x28 = 50
    add  x29, x28, x0      # Load-use stall + newer load overrides addi -> x29 = 50 (0x32)

# --- 7. Load to x0 ---
    lw   x0, 4(x0)         # must NOT corrupt x0 or stall
    add  x30, x0, x5       # x30 = 7

# --- 8. Chained Load-Use + EX/MEM Forward ---
    lw   x31, 8(x0)        # x31 = 42
    add  x31, x31, x1      # Load-use stall -> x31 = 52 (0x34)
    sub  x31, x31, x2      # EX/MEM fwd -> x31 = 42 (0x2a)
    ebreak
