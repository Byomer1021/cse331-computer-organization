# Directed test: at least one instruction from every class the CPU
# implements, with each result stored to data memory so the testbench can
# check it without reaching into the register file.
#
# Results land at 0x100 upwards, one word each. The testbench holds the
# expected values.
#
# This CPU has no branch delay slot: the instruction after a taken branch
# is NOT executed. Several checks below depend on that -- a "+100" after
# a branch that should be taken would poison the score if it ran.

        li    $s0, 0x100           # base of the result block

# ---- arithmetic -----------------------------------------------------
        addi  $t0, $0, 10          # 10
        addi  $t1, $0, -3          # -3
        add   $t2, $t0, $t1
        sw    $t2, 0($s0)          # [0x100] = 7
        addu  $t2, $t0, $t1
        sw    $t2, 4($s0)          # [0x104] = 7
        sub   $t2, $t0, $t1
        sw    $t2, 8($s0)          # [0x108] = 13
        subu  $t2, $t0, $t1
        sw    $t2, 12($s0)         # [0x10C] = 13
        addiu $t2, $t0, 5
        sw    $t2, 16($s0)         # [0x110] = 15

# ---- logical --------------------------------------------------------
        li    $t3, 0x00FF
        li    $t4, 0x0F0F
        and   $t5, $t3, $t4
        sw    $t5, 20($s0)         # [0x114] = 0x000F
        or    $t5, $t3, $t4
        sw    $t5, 24($s0)         # [0x118] = 0x0FFF
        xor   $t5, $t3, $t4
        sw    $t5, 28($s0)         # [0x11C] = 0x0FF0
        nor   $t5, $t3, $t4
        sw    $t5, 32($s0)         # [0x120] = 0xFFFFF000
        andi  $t5, $t3, 0x00F0
        sw    $t5, 36($s0)         # [0x124] = 0x00F0
        ori   $t5, $t3, 0xF000     # immediate is ZERO-extended
        sw    $t5, 40($s0)         # [0x128] = 0xF0FF
        xori  $t5, $t3, 0x00FF
        sw    $t5, 44($s0)         # [0x12C] = 0

# ---- shifts ---------------------------------------------------------
        li    $t6, 0x80000001
        sll   $t7, $t6, 4
        sw    $t7, 48($s0)         # [0x130] = 0x00000010
        srl   $t7, $t6, 4
        sw    $t7, 52($s0)         # [0x134] = 0x08000000
        sra   $t7, $t6, 4          # arithmetic: the sign bit is copied in
        sw    $t7, 56($s0)         # [0x138] = 0xF8000000
        li    $t8, 4
        sllv  $t7, $t6, $t8
        sw    $t7, 60($s0)         # [0x13C] = 0x00000010
        srlv  $t7, $t6, $t8
        sw    $t7, 64($s0)         # [0x140] = 0x08000000
        srav  $t7, $t6, $t8
        sw    $t7, 68($s0)         # [0x144] = 0xF8000000

# ---- comparison -----------------------------------------------------
        slt   $t9, $t1, $t0        # -3 < 10 signed
        sw    $t9, 72($s0)         # [0x148] = 1
        sltu  $t9, $t1, $t0        # 0xFFFFFFFD < 10 unsigned is false
        sw    $t9, 76($s0)         # [0x14C] = 0
        slti  $t9, $t1, 0
        sw    $t9, 80($s0)         # [0x150] = 1
        sltiu $t9, $t1, 0          # immediate sign-extends, compare unsigned
        sw    $t9, 84($s0)         # [0x154] = 0

# ---- lui and a memory round trip -------------------------------------
        lui   $s1, 0xABCD
        sw    $s1, 88($s0)         # [0x158] = 0xABCD0000
        li    $s2, 0x12345678
        sw    $s2, 92($s0)
        lw    $s3, 92($s0)         # read it back
        sw    $s3, 96($s0)         # [0x160] = 0x12345678

# ---- bytes and halfwords ---------------------------------------------
# Byte 0 is negative inside a positive halfword, byte 2 the other way
# around, so a load that looks at the wrong sign bit gets caught.
        li    $t0, 0x803412F2
        sw    $t0, 192($s0)
        lb    $t1, 192($s0)
        sw    $t1, 116($s0)        # [0x174] = 0xFFFFFFF2
        lb    $t1, 194($s0)
        sw    $t1, 120($s0)        # [0x178] = 0x00000034
        lbu   $t1, 195($s0)
        sw    $t1, 124($s0)        # [0x17C] = 0x00000080
        lh    $t1, 194($s0)
        sw    $t1, 128($s0)        # [0x180] = 0xFFFF8034
        lhu   $t1, 194($s0)
        sw    $t1, 132($s0)        # [0x184] = 0x00008034
        li    $t2, 0x11223344      # a store changes only its own bytes
        li    $t3, 0xAABBCCDD
        sw    $t2, 136($s0)
        sb    $t3, 137($s0)        # [0x188] = 0x1122DD44
        sw    $t2, 140($s0)
        sh    $t3, 142($s0)        # [0x18C] = 0xCCDD3344
        li    $t0, 10              # the branches below use these again
        li    $t1, -3

# ---- branches --------------------------------------------------------
# Each branch that should be taken skips a "+100"; each that should not
# be taken falls through to a "+1". A wrong decision is visible as a
# score far from 6.
        li    $s4, 0
        beq   $t0, $t0, b1
        addi  $s4, $s4, 100
b1:     addi  $s4, $s4, 1
        bne   $t0, $t0, b2         # not taken
        addi  $s4, $s4, 1
b2:     bltz  $t1, b3              # -3 < 0
        addi  $s4, $s4, 100
b3:     addi  $s4, $s4, 1
        bgez  $t0, b4              # 10 >= 0
        addi  $s4, $s4, 100
b4:     addi  $s4, $s4, 1
        blez  $t1, b5              # -3 <= 0
        addi  $s4, $s4, 100
b5:     addi  $s4, $s4, 1
        bgtz  $t0, b6              # 10 > 0
        addi  $s4, $s4, 100
b6:     addi  $s4, $s4, 1
        sw    $s4, 100($s0)        # [0x164] = 6

# ---- j, jal, jr ------------------------------------------------------
        li    $s5, 0
        j     jtarget
        addi  $s5, $s5, 100        # never runs
jtarget:
        addi  $s5, $s5, 1
        jal   subroutine
        addi  $s5, $s5, 1          # runs after the return
        j     after_sub
subroutine:
        addi  $s5, $s5, 10
        jr    $ra
after_sub:
        sw    $s5, 104($s0)        # [0x168] = 12

# ---- jalr ------------------------------------------------------------
        li    $s6, 0
        la    $t1, jalr_target
        jalr  $s7, $t1             # $s7 = return address
        addi  $s6, $s6, 1          # runs after jr $s7
        j     jalr_done
jalr_target:
        addi  $s6, $s6, 5
        jr    $s7
jalr_done:
        sw    $s6, 108($s0)        # [0x16C] = 6

# ---- a loop, to prove branches work under repetition ------------------
# Sum 1..10 with a counted loop: 55.
        li    $t0, 0               # accumulator
        li    $t1, 1               # i
loop:   slti  $t2, $t1, 11
        beq   $t2, $0, loop_done
        add   $t0, $t0, $t1
        addi  $t1, $t1, 1
        j     loop
loop_done:
        sw    $t0, 112($s0)        # [0x170] = 55

halt:   j     halt
