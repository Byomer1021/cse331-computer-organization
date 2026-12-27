# The text analyzer from assignment 1, running on the processor from
# assignment 3.
#
# Not the same source. The algorithm is identical -- fold to lower case,
# classify, count -- but the string is stored one character per word and
# the answers are left in memory for the testbench to read instead of
# printed. It dates from the first version of the processor, which had
# neither lb nor syscall. Now the original runs too, word for word:
# tb/against_mars.py does that.
#
#   input   NUL-terminated string, one character per word, from 0x200
#   output  0x300 characters   0x304 vowels   0x308 consonants
#           0x30C digits       0x310 spaces
#
# The testbench writes the string and checks the five results.

        li    $s0, 0x200          # cursor over the string
        li    $s1, 0              # characters
        li    $s2, 0              # vowels
        li    $s3, 0              # consonants
        li    $s4, 0              # digits
        li    $s5, 0              # spaces

scan:
        lw    $t1, 0($s0)
        beq   $t1, $0, done       # NUL ends the string
        addi  $s1, $s1, 1

# ---- space? ----------------------------------------------------------
        addi  $t2, $t1, -32       # ' ' is 32
        bne   $t2, $0, not_space
        addi  $s5, $s5, 1
        j     next
not_space:

# ---- digit?  '0' is 48, '9' is 57 ------------------------------------
        slti  $t2, $t1, 48
        bne   $t2, $0, not_digit  # below '0'
        slti  $t2, $t1, 58
        beq   $t2, $0, not_digit  # above '9'
        addi  $s4, $s4, 1
        j     next
not_digit:

# ---- fold 'A'-'Z' to 'a'-'z', so the vowel test is written once ------
        move  $t3, $t1
        slti  $t2, $t1, 65        # 'A'
        bne   $t2, $0, folded     # below 'A', nothing to fold
        slti  $t2, $t1, 91        # one past 'Z'
        beq   $t2, $0, folded     # above 'Z', nothing to fold
        addi  $t3, $t1, 32
folded:

# ---- a letter at all?  'a' is 97, 'z' is 122 -------------------------
        slti  $t2, $t3, 97
        bne   $t2, $0, next       # not a letter: counted as none of them
        slti  $t2, $t3, 123
        beq   $t2, $0, next

# ---- vowel or consonant ----------------------------------------------
        addi  $t2, $t3, -97       # 'a'
        beq   $t2, $0, is_vowel
        addi  $t2, $t3, -101      # 'e'
        beq   $t2, $0, is_vowel
        addi  $t2, $t3, -105      # 'i'
        beq   $t2, $0, is_vowel
        addi  $t2, $t3, -111      # 'o'
        beq   $t2, $0, is_vowel
        addi  $t2, $t3, -117      # 'u'
        beq   $t2, $0, is_vowel
        addi  $s3, $s3, 1         # alphabetic and not a vowel
        j     next
is_vowel:
        addi  $s2, $s2, 1

next:
        addi  $s0, $s0, 4         # one character per word
        j     scan

done:
        li    $t9, 0x300
        sw    $s1, 0($t9)
        sw    $s2, 4($t9)
        sw    $s3, 8($t9)
        sw    $s4, 12($t9)
        sw    $s5, 16($t9)

halt:   j     halt
