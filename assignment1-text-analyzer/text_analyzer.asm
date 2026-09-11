# =====================================================================
#  CSE 331 — Computer Organization, Assignment 1
#  Text Analyzer in MIPS assembly (MARS)
#
#  Reads a line of text and reports how many characters, vowels,
#  consonants, digits and spaces it contains, then prints the line in
#  upper case. Repeats until the user enters an empty line.
#
#  Run:
#      java -jar Mars4_5.jar text_analyzer.asm
#      java -jar Mars4_5.jar nc text_analyzer.asm     # headless
#
#  Register conventions, as the brief requires:
#      $a0-$a3  arguments          $v0-$v1  return values
#      $t0-$t9  temporaries        $s0-$s7  saved across calls
#
#  Every counter is its own function, reached with jal and returning
#  with jr $ra. countVowels and countConsonants both call isVowel, so
#  they save $ra on the stack before doing it -- a leaf function may
#  keep $ra in the register, a non-leaf one may not.
# =====================================================================

# ---------------------------------------------------------------------
#  Buffer size.
#
#  The brief asks for two things that do not fit together: "read a line
#  of text (up to 500 characters)" and "define a string buffer with
#  .space 200". 500 characters do not fit in 200 bytes. The functional
#  requirement wins -- a buffer that cannot hold the input it is
#  specified to read is a defect, not a style choice -- so the buffer is
#  501 bytes: 500 characters plus the null terminator.
#
#  MARS syscall 8 never writes more than the length it is given, so the
#  read is bounded either way; only the usable line length differs.
# ---------------------------------------------------------------------

        .data
buffer:     .space 501              # 500 characters + '\0'
upperBuf:   .space 501              # uppercase copy, built by toUpper

prompt:     .asciiz "Enter text: "
msgChars:   .asciiz "Characters: "
msgVowels:  .asciiz "Vowels: "
msgCons:    .asciiz "Consonants: "
msgDigits:  .asciiz "Digits: "
msgSpaces:  .asciiz "Spaces: "
msgUpper:   .asciiz "Uppercase: "
msgBye:     .asciiz "Empty line -- done.\n"
newline:    .asciiz "\n"

        .text
        .globl main

# =====================================================================
#  main
#
#  Loop: prompt, read a line, stop on an empty one, otherwise print the
#  five counts and the uppercase form.
#
#  $s0 holds the buffer address across the calls, which is exactly what
#  the saved registers are for: it survives every jal below.
# =====================================================================
main:
        la      $s0, buffer             # $s0 = the line, kept across calls

mainLoop:
        li      $v0, 4                  # print_string
        la      $a0, prompt
        syscall

        li      $v0, 8                  # read_string
        move    $a0, $s0
        li      $a1, 501                # at most 500 chars + '\0'
        syscall

        move    $a0, $s0                # strip the trailing '\n' that
        jal     stripNewline            # syscall 8 leaves in the buffer

        move    $a0, $s0                # an empty line ends the program
        jal     countChars
        beq     $v0, $zero, mainDone
        move    $s1, $v0                # $s1 = length, already computed

        # ---- Characters -------------------------------------------
        li      $v0, 4
        la      $a0, msgChars
        syscall
        li      $v0, 1                  # print_int
        move    $a0, $s1
        syscall
        jal     printNewline

        # ---- Vowels -----------------------------------------------
        li      $v0, 4
        la      $a0, msgVowels
        syscall
        move    $a0, $s0
        jal     countVowels
        move    $a0, $v0                # the count first -- li $v0 below
        li      $v0, 1                  #   would otherwise destroy it
        syscall
        jal     printNewline

        # ---- Consonants -------------------------------------------
        li      $v0, 4
        la      $a0, msgCons
        syscall
        move    $a0, $s0
        jal     countConsonants
        move    $a0, $v0                # the count first -- li $v0 below
        li      $v0, 1                  #   would otherwise destroy it
        syscall
        jal     printNewline

        # ---- Digits -----------------------------------------------
        li      $v0, 4
        la      $a0, msgDigits
        syscall
        move    $a0, $s0
        jal     countDigits
        move    $a0, $v0                # the count first -- li $v0 below
        li      $v0, 1                  #   would otherwise destroy it
        syscall
        jal     printNewline

        # ---- Spaces -----------------------------------------------
        li      $v0, 4
        la      $a0, msgSpaces
        syscall
        move    $a0, $s0
        jal     countSpaces
        move    $a0, $v0                # the count first -- li $v0 below
        li      $v0, 1                  #   would otherwise destroy it
        syscall
        jal     printNewline

        # ---- Uppercase (bonus) ------------------------------------
        li      $v0, 4
        la      $a0, msgUpper
        syscall
        move    $a0, $s0
        la      $a1, upperBuf
        jal     toUpper
        li      $v0, 4
        la      $a0, upperBuf
        syscall
        jal     printNewline
        jal     printNewline

        j       mainLoop

mainDone:
        li      $v0, 4
        la      $a0, msgBye
        syscall
        li      $v0, 10                 # exit
        syscall


# =====================================================================
#  printNewline  --  leaf
#
#  Prints "\n". A leaf function: it calls nothing, so $ra stays in the
#  register and no stack frame is needed.
# =====================================================================
printNewline:
        li      $v0, 4
        la      $a0, newline
        syscall
        jr      $ra


# =====================================================================
#  stripNewline(char *s)  --  leaf
#
#  syscall 8 keeps the newline the user typed. The brief counts
#  "Hello World 123" as 15 characters, so the newline is not part of
#  the text and is overwritten with '\0'.
#
#  $a0  string
# =====================================================================
stripNewline:
        move    $t0, $a0
stripScan:
        lb      $t1, 0($t0)
        beq     $t1, $zero, stripDone   # end of string, nothing to strip
        li      $t2, 10                 # '\n'
        beq     $t1, $t2, stripHit
        addi    $t0, $t0, 1
        j       stripScan
stripHit:
        sb      $zero, 0($t0)           # cut the string here
stripDone:
        jr      $ra


# =====================================================================
#  countChars(char *s) -> int  --  leaf
#
#  Length of the string, not counting the null terminator.
# =====================================================================
countChars:
        move    $t0, $a0
        li      $v0, 0
countCharsLoop:
        lb      $t1, 0($t0)
        beq     $t1, $zero, countCharsDone
        addi    $v0, $v0, 1
        addi    $t0, $t0, 1
        j       countCharsLoop
countCharsDone:
        jr      $ra


# =====================================================================
#  toLower(char c) -> char  --  leaf
#
#  'A'-'Z' become 'a'-'z'; everything else passes through. Used so the
#  vowel test is written once instead of once per case.
#
#  $a0  character        $v0  folded character
# =====================================================================
toLower:
        move    $v0, $a0
        li      $t0, 65                 # 'A'
        blt     $a0, $t0, toLowerDone
        li      $t0, 90                 # 'Z'
        bgt     $a0, $t0, toLowerDone
        addi    $v0, $a0, 32            # 'A' + 32 == 'a'
toLowerDone:
        jr      $ra


# =====================================================================
#  isAlpha(char c) -> 0/1  --  leaf
# =====================================================================
isAlpha:
        li      $v0, 0
        li      $t0, 65                 # 'A'
        li      $t1, 90                 # 'Z'
        blt     $a0, $t0, isAlphaLower
        bgt     $a0, $t1, isAlphaLower
        li      $v0, 1
        jr      $ra
isAlphaLower:
        li      $t0, 97                 # 'a'
        li      $t1, 122                # 'z'
        blt     $a0, $t0, isAlphaDone
        bgt     $a0, $t1, isAlphaDone
        li      $v0, 1
isAlphaDone:
        jr      $ra


# =====================================================================
#  isVowel(char c) -> 0/1  --  NOT a leaf, it calls toLower
#
#  Saves $ra on the stack before the jal, because the call would
#  otherwise overwrite the return address it needs itself.
# =====================================================================
isVowel:
        addi    $sp, $sp, -4            # open a frame
        sw      $ra, 0($sp)             # save the return address

        jal     toLower                 # $v0 = lowercase character
        move    $t0, $v0

        li      $v0, 1                  # assume vowel, prove otherwise
        li      $t1, 97                 # 'a'
        beq     $t0, $t1, isVowelDone
        li      $t1, 101                # 'e'
        beq     $t0, $t1, isVowelDone
        li      $t1, 105                # 'i'
        beq     $t0, $t1, isVowelDone
        li      $t1, 111                # 'o'
        beq     $t0, $t1, isVowelDone
        li      $t1, 117                # 'u'
        beq     $t0, $t1, isVowelDone
        li      $v0, 0                  # none matched

isVowelDone:
        lw      $ra, 0($sp)             # restore and close the frame
        addi    $sp, $sp, 4
        jr      $ra


# =====================================================================
#  countVowels(char *s) -> int  --  non-leaf, calls isVowel
#
#  $s2 and $s3 are callee-saved, so they are pushed before use and
#  popped before returning: the caller is entitled to find them intact.
# =====================================================================
countVowels:
        addi    $sp, $sp, -12
        sw      $ra, 0($sp)
        sw      $s2, 4($sp)             # $s2 = cursor
        sw      $s3, 8($sp)             # $s3 = running count

        move    $s2, $a0
        li      $s3, 0

countVowelsLoop:
        lb      $t0, 0($s2)
        beq     $t0, $zero, countVowelsDone
        move    $a0, $t0
        jal     isVowel
        beq     $v0, $zero, countVowelsNext
        addi    $s3, $s3, 1
countVowelsNext:
        addi    $s2, $s2, 1
        j       countVowelsLoop

countVowelsDone:
        move    $v0, $s3
        lw      $ra, 0($sp)
        lw      $s2, 4($sp)
        lw      $s3, 8($sp)
        addi    $sp, $sp, 12
        jr      $ra


# =====================================================================
#  countConsonants(char *s) -> int  --  non-leaf
#
#  Alphabetic and not a vowel.
# =====================================================================
countConsonants:
        addi    $sp, $sp, -12
        sw      $ra, 0($sp)
        sw      $s2, 4($sp)
        sw      $s3, 8($sp)

        move    $s2, $a0
        li      $s3, 0

countConsLoop:
        lb      $t0, 0($s2)
        beq     $t0, $zero, countConsDone

        move    $a0, $t0
        jal     isAlpha
        beq     $v0, $zero, countConsNext   # not a letter at all

        lb      $t0, 0($s2)                 # $a0 was clobbered by the call
        move    $a0, $t0
        jal     isVowel
        bne     $v0, $zero, countConsNext   # a vowel, not a consonant

        addi    $s3, $s3, 1
countConsNext:
        addi    $s2, $s2, 1
        j       countConsLoop

countConsDone:
        move    $v0, $s3
        lw      $ra, 0($sp)
        lw      $s2, 4($sp)
        lw      $s3, 8($sp)
        addi    $sp, $sp, 12
        jr      $ra


# =====================================================================
#  countDigits(char *s) -> int  --  leaf
# =====================================================================
countDigits:
        move    $t0, $a0
        li      $v0, 0
        li      $t2, 48                 # '0'
        li      $t3, 57                 # '9'
countDigitsLoop:
        lb      $t1, 0($t0)
        beq     $t1, $zero, countDigitsDone
        blt     $t1, $t2, countDigitsNext
        bgt     $t1, $t3, countDigitsNext
        addi    $v0, $v0, 1
countDigitsNext:
        addi    $t0, $t0, 1
        j       countDigitsLoop
countDigitsDone:
        jr      $ra


# =====================================================================
#  countSpaces(char *s) -> int  --  leaf
#
#  Counts the space character only. Tabs are not spaces here; the brief
#  says "spaces", and widening that silently would make the five counts
#  stop adding up the way the worked example does.
# =====================================================================
countSpaces:
        move    $t0, $a0
        li      $v0, 0
        li      $t2, 32                 # ' '
countSpacesLoop:
        lb      $t1, 0($t0)
        beq     $t1, $zero, countSpacesDone
        bne     $t1, $t2, countSpacesNext
        addi    $v0, $v0, 1
countSpacesNext:
        addi    $t0, $t0, 1
        j       countSpacesLoop
countSpacesDone:
        jr      $ra


# =====================================================================
#  toUpper(char *src, char *dst)  --  leaf
#
#  Copies src to dst folding 'a'-'z' to 'A'-'Z'. Writes into a second
#  buffer so the original line survives for anything that runs after.
#
#  $a0  source        $a1  destination
# =====================================================================
toUpper:
        move    $t0, $a0
        move    $t1, $a1
        li      $t4, 97                 # 'a'
        li      $t5, 122                # 'z'
toUpperLoop:
        lb      $t2, 0($t0)
        beq     $t2, $zero, toUpperDone
        blt     $t2, $t4, toUpperStore
        bgt     $t2, $t5, toUpperStore
        addi    $t2, $t2, -32           # 'a' - 32 == 'A'
toUpperStore:
        sb      $t2, 0($t1)
        addi    $t0, $t0, 1
        addi    $t1, $t1, 1
        j       toUpperLoop
toUpperDone:
        sb      $zero, 0($t1)           # terminate the copy
        jr      $ra
