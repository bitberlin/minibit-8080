; =============================================================================
; minibit-8080 - POST + Software-PWM Chaser + Bit-Bang UART Wozmon
; Target:    Intel 8080A @ ~1.17 MHz + P8156 (v1.0 breadboard memory map)
; Serial:    2400 baud, 8N1 (TXD = P8156 PC0 Pin 37, RXD = P8156 PB0 Pin 29)
; Assembler: zmac -8
; =============================================================================

; --- Hardware Configuration (v1.0) ---
; For v2.0, change RAM_PAGE to 0F0H and P8156_CMD to 0F800H.
RAM_PAGE    EQU 080H                 ; High byte of P8156 256-byte SRAM
RAM_BASE    EQU RAM_PAGE * 256       ; 0x8000
STACK_TOP   EQU (RAM_PAGE + 1) * 256 ; 0x8100

P8156_CMD   EQU 0C000H               ; Command / Status register
P8156_PA    EQU P8156_CMD + 1        ; Port A (8x LED probes, Output)
P8156_PB    EQU P8156_CMD + 2        ; Port B (PB0 = UART RXD, Input)
P8156_PC    EQU P8156_CMD + 3        ; Port C (PC0 = UART TXD, Output ALT2)

; --- Bit-Bang UART Timing (2400 baud @ 1.17 MHz -> 470.8 T-states/bit) ---
; Formula: BIT_DLY = round((f_CPU / baud - 85) / 15), HALF_DLY = BIT_DLY/2 - 1
; For 1200 baud @ 1.13 MHz: BIT_DLY = 57, HALF_DLY = 27
BIT_DLY     EQU 26
HALF_DLY    EQU 12

; --- POST Error Codes (Port A + HLT) ---
ERR_CPU     EQU 0E1H
ERR_DAA     EQU 0E2H
ERR_RAM_PAT EQU 0E3H
ERR_RAM_ADR EQU 0E4H
ERR_STACK   EQU 0E5H

; --- Boot Chaser Configuration (temporary RAM 0x8000..0x800A) ---
PWM_BUF     EQU RAM_BASE + 0         ; 8 bytes: LED0..LED7 brightness (0..15)
CHASER_POS  EQU RAM_BASE + 8         ; Head LED index (0..7)
CHASER_DIR  EQU RAM_BASE + 9         ; +1 (01H) or -1 (0FFH)
CHASER_CNT  EQU RAM_BASE + 10        ; Remaining animation steps

PWM_LEVELS  EQU 15                   ; 15 slots * 425T (+49T) = 6424T -> ~176 Hz @ 1.13 MHz
FRAME_HOLD  EQU 24                   ; 24 * 5.68 ms = ~136 ms/step (~4.5 s total boot animation)
SWEEP_STEPS EQU 29                   ; 1 + 4*7 steps: 2x full back-and-forth (0->7->0->7->0)
FADE_STEPS  EQU 4                    ; 4 right-shifts fade brightness 15->7->3->1->0

; --- Wozmon RAM Map (0x80A0..0x80C7; leaves 0x8000..0x809F free for user!) ---
INBUF       EQU RAM_BASE + 0A0H      ; 32-byte command line buffer
INBUF_MAX   EQU 31                   ; Max chars excluding NUL terminator
XAM_L       EQU RAM_BASE + 0C0H      ; 16-bit examine pointer
XAM_H       EQU RAM_BASE + 0C1H
ST_L        EQU RAM_BASE + 0C2H      ; 16-bit store pointer
ST_H        EQU RAM_BASE + 0C3H
MON_MODE    EQU RAM_BASE + 0C4H      ; 0 = XAM, 1 = BLOCK XAM (.), 2 = STORE (:)

MODE_XAM    EQU 0
MODE_BLK    EQU 1
MODE_STOR   EQU 2

; =============================================================================
            ORG 0000H

START:
            DI

            ; P8156 init: PA = Out (1), PB = In (0), PC = Out ALT2 (11) -> 0x0D
            MVI A, 0DH
            STA P8156_CMD
            MVI A, 01H               ; Set PC0 = HIGH immediately (UART idle)
            STA P8156_PC

; -----------------------------------------------------------------------------
; STAGE 1: Power-On Self-Test (Tests 1-4 run without RAM or Stack)
; -----------------------------------------------------------------------------
TEST1_CPU:
            MVI A, 01H
            STA P8156_PA

            MVI A, 05AH
            MOV B, A
            MOV C, B
            MOV D, C
            MOV E, D
            MOV H, E
            MOV L, H

            XRA A
            JNZ FAIL_CPU
            JC  FAIL_CPU

            MOV A, L
            CPI 05AH
            JNZ FAIL_CPU

            CMA
            CPI 0A5H
            JNZ FAIL_CPU

            ORI 05AH
            CPI 0FFH
            JNZ FAIL_CPU

            ADI 01H
            JNZ FAIL_CPU
            JNC FAIL_CPU

            RAL
            JC  FAIL_CPU
            CPI 01H
            JNZ FAIL_CPU

            RAR
            JNC FAIL_CPU
            CPI 00H
            JNZ FAIL_CPU

TEST2_DAA:
            MVI A, 02H
            STA P8156_PA

            MVI A, 019H
            ADI 028H
            DAA
            JC  FAIL_DAA
            CPI 047H
            JNZ FAIL_DAA

            MVI A, 099H
            ADI 001H
            DAA
            JNC FAIL_DAA
            JNZ FAIL_DAA

            MVI A, 058H
            ADI 067H
            DAA
            JNC FAIL_DAA
            CPI 025H
            JNZ FAIL_DAA

TEST3_RAM_PAT:
            MVI A, 03H
            STA P8156_PA

            MVI B, 055H
RAM_PAT_PASS:
            LXI H, RAM_BASE
RAM_PAT_WR:
            MOV M, B
            INR L
            JNZ RAM_PAT_WR

            LXI H, RAM_BASE
RAM_PAT_RD:
            MOV A, M
            CMP B
            JNZ FAIL_RAM_PAT
            INR L
            JNZ RAM_PAT_RD

            MOV A, B
            CPI 0AAH
            JZ  TEST4_RAM_ADR
            MVI B, 0AAH
            JMP RAM_PAT_PASS

TEST4_RAM_ADR:
            MVI A, 04H
            STA P8156_PA

            LXI H, RAM_BASE
RAM_AD1_WR:
            MOV M, L
            INR L
            JNZ RAM_AD1_WR

            LXI H, RAM_BASE
RAM_AD1_RD:
            MOV A, M
            CMP L
            JNZ FAIL_RAM_ADR
            INR L
            JNZ RAM_AD1_RD

            LXI H, RAM_BASE
RAM_AD2_WR:
            MOV A, L
            CMA
            MOV M, A
            INR L
            JNZ RAM_AD2_WR

            LXI H, RAM_BASE
RAM_AD2_RD:
            MOV A, L
            CMA
            CMP M
            JNZ FAIL_RAM_ADR
            INR L
            JNZ RAM_AD2_RD

            LXI H, RAM_BASE
            MVI B, 00H
RAM_CLR_WR:
            MOV M, B
            INR L
            JNZ RAM_CLR_WR

            LXI H, RAM_BASE
RAM_CLR_RD:
            MOV A, M
            ORA A
            JNZ FAIL_RAM_ADR
            INR L
            JNZ RAM_CLR_RD

TEST5_STACK:
            MVI A, 05H
            STA P8156_PA

            LXI SP, STACK_TOP

            LXI B, 1234H
            LXI D, 5678H
            LXI H, 9ABCH
            PUSH B
            PUSH D
            XTHL

            MOV A, H
            CPI 056H
            JNZ FAIL_STACK
            MOV A, L
            CPI 078H
            JNZ FAIL_STACK

            POP B
            MOV A, B
            CPI 09AH
            JNZ FAIL_STACK
            MOV A, C
            CPI 0BCH
            JNZ FAIL_STACK

            POP D
            MOV A, D
            CPI 012H
            JNZ FAIL_STACK
            MOV A, E
            CPI 034H
            JNZ FAIL_STACK

            MVI A, 03CH
            CALL SUB_TEST
            CPI 0C3H
            JNZ FAIL_STACK

            LXI H, 0000H
            DAD SP
            MOV A, H
            CPI RAM_PAGE + 1
            JNZ FAIL_STACK
            MOV A, L
            CPI 00H
            JNZ FAIL_STACK

            JMP POST_OK

SUB_TEST:
            CMA
            RET

FAIL_CPU:
            MVI A, ERR_CPU
            JMP POST_FAIL
FAIL_DAA:
            MVI A, ERR_DAA
            JMP POST_FAIL
FAIL_RAM_PAT:
            MVI A, ERR_RAM_PAT
            JMP POST_FAIL
FAIL_RAM_ADR:
            MVI A, ERR_RAM_ADR
            JMP POST_FAIL
FAIL_STACK:
            MVI A, ERR_STACK
POST_FAIL:
            STA P8156_PA
            HLT

; =============================================================================
; STAGE 2: Software-PWM Chaser (2x back & forth at 1/3 speed, then fade out)
; =============================================================================
POST_OK:
            LXI H, PWM_BUF
            MVI B, 11
            XRA A
PWM_INIT:
            MOV M, A
            INX H
            DCR B
            JNZ PWM_INIT

            MVI A, 01H
            STA CHASER_DIR
            MVI A, SWEEP_STEPS
            STA CHASER_CNT

CHASER_LOOP:
            CALL CHASER_STEP
            CALL HOLD_FRAME

            LDA CHASER_CNT
            DCR A
            STA CHASER_CNT
            JNZ CHASER_LOOP

            ; Smoothly fade out remaining tail (4 steps)
            MVI A, FADE_STEPS
            STA CHASER_CNT
FADE_LOOP:
            CALL PWM_DECAY
            CALL HOLD_FRAME

            LDA CHASER_CNT
            DCR A
            STA CHASER_CNT
            JNZ FADE_LOOP

            ; Turn off Port A LEDs & clean temporary chaser RAM (0x8000..0x800A)
            XRA A
            STA P8156_PA
            LXI H, PWM_BUF
            MVI B, 11
CLEAN_LOOP:
            MOV M, A
            INX H
            DCR B
            JNZ CLEAN_LOOP

            JMP WOZMON

HOLD_FRAME:
            MVI E, FRAME_HOLD
HOLD_LOOP:
            CALL PWM_CYCLE
            DCR E
            JNZ HOLD_LOOP
            RET

PWM_CYCLE:
            MVI C, 0
PWM_SLOT:
            LXI H, PWM_BUF
            MVI B, 8
PWM_BIT:
            MOV A, C
            CMP M
            MOV A, D
            RAR
            MOV D, A
            INX H
            DCR B
            JNZ PWM_BIT

            STA P8156_PA
            INR C
            MOV A, C
            CPI PWM_LEVELS
            JNZ PWM_SLOT
            RET

PWM_DECAY:
            LXI H, PWM_BUF
            MVI B, 8
DECAY_LOOP:
            MOV A, M
            ORA A
            RAR
            MOV M, A
            INX H
            DCR B
            JNZ DECAY_LOOP
            RET

CHASER_STEP:
            CALL PWM_DECAY

            LDA CHASER_POS
            MVI H, RAM_PAGE
            MOV L, A
            MVI M, PWM_LEVELS

            CPI 0
            JNZ CHK_HIGH
            MVI B, 01H
            JMP SET_DIR
CHK_HIGH:
            CPI 7
            JNZ KEEP_DIR
            MVI B, 0FFH
SET_DIR:
            MOV A, B
            STA CHASER_DIR
            LDA CHASER_POS
KEEP_DIR:
            MOV B, A
            LDA CHASER_DIR
            ADD B
            STA CHASER_POS
            RET

; =============================================================================
; STAGE 3: Wozmon-Style Hex Monitor (Bit-Bang Serial on PC0=TXD, PB0=RXD)
; Commands:
;   ADDR              Examine byte at ADDR (sets examine & store pointer)
;   ADDR1.ADDR2       Hex dump from ADDR1 through ADDR2 (8 bytes/line)
;   .ADDR2            Continue hex dump from last address through ADDR2
;   ADDR: B1 B2 ...   Write hex bytes starting at ADDR
;   : B1 B2 ...       Continue writing from last store address
;   ADDR R (or R)     CALL code at ADDR (RET returns cleanly to monitor)
; =============================================================================
WOZMON:
            LXI H, 0000H
            SHLD XAM_L               ; Default examine address = 0x0000
            LXI H, RAM_BASE
            SHLD ST_L                ; Default store address   = 0x8000

            LXI H, MSG_BANNER
            CALL PRINT_STR

MON_PROMPT:
            LXI SP, STACK_TOP        ; Keep stack clean after user runs/errors
            CALL PRINT_CRLF
            MVI A, '\'
            CALL PUTC
            CALL GETLINE             ; Read command line into INBUF

            ; Parse command line starting in XAM mode
            XRA A
            STA MON_MODE
            LXI H, INBUF

PARSE_SKIP:
            MOV A, M
            ORA A                    ; End of line?
            JZ  MON_PROMPT
            CPI ' '
            JNZ PARSE_TOK
            INX H
            JMP PARSE_SKIP

PARSE_TOK:
            CPI '.'                  ; Block examine mode
            JNZ CHK_COLON
            MVI A, MODE_BLK
            STA MON_MODE
            INX H
            JMP PARSE_SKIP

CHK_COLON:
            CPI ':'                  ; Store mode
            JNZ CHK_RUN
            MVI A, MODE_STOR
            STA MON_MODE
            INX H
            JMP PARSE_SKIP

CHK_RUN:
            ANI 0DFH                 ; 'r' (0x72) -> 'R' (0x52)
            CPI 'R'
            JNZ PARSE_HEX

DO_RUN:
            CALL PRINT_CRLF
            LHLD XAM_L               ; HL = target address
            CALL CALL_HL             ; Indirect CALL; user RET returns here
            JMP MON_PROMPT

CALL_HL:
            PCHL

; --- Parse 16-bit Hex Value into DE (digit count in B) ---
PARSE_HEX:
            LXI D, 0000H
            MVI B, 0
HEX_LOOP:
            MOV A, M
            CALL HEX_NIBBLE          ; Returns 0..15 in A (CY=0), or CY=1
            JC  HEX_DONE

            PUSH H                   ; Save text pointer
            XCHG                     ; HL = current 16-bit value
            DAD H                    ; Shift left 4 bits
            DAD H
            DAD H
            DAD H
            ORA L                    ; Merge new low nibble
            MOV L, A
            XCHG                     ; DE = updated value
            POP H                    ; Restore text pointer
            INX H
            INR B
            JMP HEX_LOOP

HEX_DONE:
            MOV A, B
            ORA A                    ; Any valid hex digits found?
            JNZ EXEC_VALUE

            MVI A, '?'               ; Unknown character -> abort line
            CALL PUTC
            JMP MON_PROMPT

; --- Execute Parsed Hex Value DE according to MON_MODE ---
EXEC_VALUE:
            PUSH H                   ; Save text pointer

            LDA MON_MODE
            CPI MODE_STOR
            JZ  DO_STORE
            CPI MODE_BLK
            JZ  DO_BLOCK

; --- Mode 0: Examine Single Byte at DE ---
DO_XAM:
            XCHG                     ; HL = DE
            SHLD XAM_L
            SHLD ST_L
            CALL PRINT_CRLF
            CALL PRINT_HEX16
            MVI A, ':'
            CALL PUTC
            MVI A, ' '
            CALL PUTC
            MOV A, M
            CALL PRINT_HEX8
            POP H
            JMP PARSE_SKIP

; --- Mode 2: Store Low Byte E at [ST] and Increment ST ---
DO_STORE:
            LHLD ST_L
            MOV M, E
            INX H
            SHLD ST_L
            POP H
            JMP PARSE_SKIP

; --- Mode 1: Block Dump from XAM+1 through DE ---
DO_BLOCK:
BLK_LOOP:
            LHLD XAM_L               ; Compare unsigned: HL < DE ?
            MOV A, H
            CMP D
            JC  BLK_NEXT             ; H < D -> continue
            JNZ BLK_DONE             ; H > D -> done
            MOV A, L
            CMP E
            JNC BLK_DONE             ; L >= E -> done

BLK_NEXT:
            INX H
            SHLD XAM_L
            MOV A, L
            ANI 07H                  ; Start new line every 8 bytes?
            JNZ BLK_BYTE

            CALL PRINT_CRLF
            CALL PRINT_HEX16
            MVI A, ':'
            CALL PUTC

BLK_BYTE:
            MVI A, ' '
            CALL PUTC
            MOV A, M
            CALL PRINT_HEX8
            JMP BLK_LOOP

BLK_DONE:
            XRA A                    ; Return to XAM mode after block dump
            STA MON_MODE
            POP H
            JMP PARSE_SKIP

; =============================================================================
; Line Input & Formatting Helpers
; =============================================================================

; GETLINE: Reads line into INBUF (NUL-terminated). Supports BS/DEL and ESC.
GETLINE:
            LXI H, INBUF
            MVI B, 0                 ; B = current line length
GL_LOOP:
            CALL GETC
            MOV C, A                 ; Save received char in C
            CPI 0DH                  ; CR = end of line
            JZ  GL_END
            CPI 0AH                  ; Ignore LF (handles CR+LF terminals)
            JZ  GL_LOOP
            CPI 1BH                  ; ESC = cancel line
            JZ  MON_PROMPT
            CPI 08H                  ; Backspace
            JZ  GL_BS
            CPI 7FH                  ; DEL
            JZ  GL_BS

            CPI 20H                  ; Printable ASCII only (0x20..0x7E)
            JC  GL_LOOP
            CPI 7FH
            JNC GL_LOOP

            MOV A, B                 ; Check buffer capacity
            CPI INBUF_MAX
            JNC GL_LOOP

            MOV A, C                 ; Restore char, store and echo
            MOV M, A
            INX H
            INR B
            CALL PUTC
            JMP GL_LOOP

GL_BS:
            MOV A, B                 ; Anything to delete?
            ORA A
            JZ  GL_LOOP
            DCR B
            DCX H
            MVI A, 08H
            CALL PUTC
            MVI A, ' '
            CALL PUTC
            MVI A, 08H
            CALL PUTC
            JMP GL_LOOP

GL_END:
            MVI M, 00H               ; NUL-terminate INBUF
            RET

; HEX_NIBBLE: Converts ASCII hex char in A to 0..15 (CY=0), or CY=1 if invalid
HEX_NIBBLE:
            CPI '0'
            RC
            CPI '9' + 1
            JC  HEX_DIG
            ANI 0DFH                 ; Lowercase a..f -> uppercase A..F
            CPI 'A'
            RC
            CPI 'F' + 1
            CMC
            RC
            SUI 'A' - 10
            ORA A
            RET
HEX_DIG:
            SUI '0'
            ORA A
            RET

; PRINT_CRLF: Prints CR + LF (preserves BC, DE, HL)
PRINT_CRLF:
            MVI A, 0DH
            CALL PUTC
            MVI A, 0AH
            JMP PUTC

; PRINT_HEX16: Prints 16-bit value in HL as 4 hex digits (preserves BC, DE, HL)
PRINT_HEX16:
            MOV A, H
            CALL PRINT_HEX8
            MOV A, L
            ; fall through to PRINT_HEX8

; PRINT_HEX8: Prints 8-bit value in A as 2 hex digits (preserves BC, DE, HL)
PRINT_HEX8:
            PUSH PSW
            RRC
            RRC
            RRC
            RRC
            CALL PRINT_NIB
            POP PSW
PRINT_NIB:
            ANI 0FH
            ADI '0'
            CPI '9' + 1
            JC  PUTC
            ADI 7                    ; 'A' - ('9' + 1)
            JMP PUTC

; PRINT_STR: Prints NUL-terminated string pointed to by HL
PRINT_STR:
            MOV A, M
            ORA A
            RZ
            CALL PUTC
            INX H
            JMP PRINT_STR

; =============================================================================
; Bit-Bang UART Driver (2400 baud, 8N1 @ ~1.17 MHz)
;   TXD = P8156 PC0 (Pin 37), Idle = HIGH (1)
;   RXD = P8156 PB0 (Pin 29), Idle = HIGH (1)
; =============================================================================

; PUTC: Transmits byte in A (preserves A, F, B, C, D, E, H, L)
; Bit period: 88 + 15*BIT_DLY = 493 T-states (~2373 baud @ 1.17 MHz, -1.1%)
PUTC:
            PUSH PSW
            PUSH B
            MOV C, A                 ; C = shift register

            ; Output Start bit (LOW = 0)
            XRA A
            STA P8156_PC             ; <--- Start bit edge
            MVI B, 9                 ; 1 start delay + 8 data bits
            JMP PUTC_WAIT

PUTC_LOOP:
            MOV A, C
            ANI 01H                  ; Isolate LSB -> PC0
            STA P8156_PC             ; <--- Data bit edge
            MOV A, C
            RRC
            MOV C, A
PUTC_WAIT:
            MVI A, BIT_DLY
            CALL BIT_DELAY
            DCR B
            JNZ PUTC_LOOP

            ; Output Stop bit (HIGH = 1) and hold for 2 bit periods
            MVI A, 01H
            STA P8156_PC             ; <--- Stop bit edge
            MVI A, BIT_DLY
            CALL BIT_DELAY
            MVI A, BIT_DLY
            CALL BIT_DELAY

            POP B
            POP PSW
            RET

; GETC: Receives 1 byte into A (preserves B, C, D, E, H, L)
; Sample period: 82 + 15*BIT_DLY = 487 T-states (~2402 baud @ 1.17 MHz, +0.1%)
GETC:
            PUSH B
            PUSH H
            LXI H, P8156_PB          ; HL = Port B (PB0 = RXD)

GETC_IDLE:
            MOV A, M                 ; 7 T - fast 21 T-state start-bit poll
            RAR                      ; 4 T (PB0 -> CY)
            JC  GETC_IDLE            ; 10 T (wait for falling edge -> LOW)

            ; Wait 0.5 bit to center of Start bit and verify still LOW
            MVI A, HALF_DLY
            CALL BIT_DELAY
            MOV A, M
            RAR
            JC  GETC_IDLE            ; False glitch -> keep waiting

            MVI B, 8                 ; 8 data bits
            MVI C, 0
GETC_BIT:
            MVI A, BIT_DLY           ; 7 T
            CALL BIT_DELAY           ; 27 + 15*BIT_DLY T
            NOP                      ; 4 T (fine-tunes period to 487 T)
            NOP                      ; 4 T
            MOV A, M                 ; 7 T <--- Sample PB0 at bit center
            RAR                      ; 4 T (sampled bit -> CY)
            MOV A, C                 ; 5 T
            RAR                      ; 4 T (shift CY into MSB of C)
            MOV C, A                 ; 5 T
            DCR B                    ; 5 T
            JNZ GETC_BIT             ; 10 T

            ; Advance ~0.5 bit into Stop bit before returning
            MVI A, HALF_DLY
            CALL BIT_DELAY

            MOV A, C                 ; Return received byte in A
            POP H
            POP B
            RET

; BIT_DELAY: 15*A + 10 T-states (including RET; +17 T for CALL = 15*A + 27 T)
BIT_DELAY:
            DCR A                    ; 5 T
            JNZ BIT_DELAY            ; 10 T (always 10 T on 8080A)
            RET                      ; 10 T

; --- Messages ---
MSG_BANNER:
            DB 0DH, 0AH, 'minibit-8080 v1.0 POST OK', 0

            END
