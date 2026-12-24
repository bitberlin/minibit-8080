; =============================================================================
; minibit-8080 - LED Binary Counter on Intel P8156 Port A (PA0..PA7)
; =============================================================================
; Hardware revision: v1 (no GAL, no external SRAM)
;   0x0000 - 0x7FFF : 28C256 EEPROM (~CE = A15)
;   0x8000 - 0x80FF : P8156 internal SRAM (256 bytes, CE = A15, IO/~M = A14)
;   0xC000 - 0xC005 : P8156 I/O & Timer registers
;
; Expected machine code (31 bytes, bit-identical to v1 EEPROM image):
;   0000: 31 00 81 3E 01 32 00 C0  06 00 78 32 01 C0 04 CD
;   0010: 15 00 C3 0A 00 11 FF FF  1B 7A B3 C2 18 00 C9
; =============================================================================

STACK_TOP   EQU 8100H           ; Top of stack (grows downward from 0x80FF)
P8156_CMD   EQU 0C000H          ; P8156 Command/Status register
P8156_PA    EQU 0C001H          ; P8156 Port A (PA0..PA7)

            ORG 0000H

START:
            LXI SP, STACK_TOP   ; 31 00 81  - Point stack into P8156 SRAM
            MVI A, 01H          ; 3E 01     - Bit 0 = 1 -> configure Port A as output
            STA P8156_CMD       ; 32 00 C0  - Write Command register
            MVI B, 00H          ; 06 00     - Initialize counter in register B to 0

LOOP:
            MOV A, B            ; 78        - Load current count into accumulator
            STA P8156_PA        ; 32 01 C0  - Output count to Port A (PA0..PA7)
            INR B               ; 04        - Increment counter
            CALL DELAY          ; CD 15 00  - Delay loop (verifies stack in RAM)
            JMP LOOP            ; C3 0A 00  - Repeat forever

DELAY:
            LXI D, 0FFFFH       ; 11 FF FF  - 16-bit loop counter (65535 iterations)
DLOOP:
            DCX D               ; 1B        - DE = DE - 1 (does not affect flags)
            MOV A, D            ; 7A        - Move high byte to accumulator
            ORA E               ; B3        - OR with low byte to update Zero flag
            JNZ DLOOP           ; C2 18 00  - Continue while DE != 0
            RET                 ; C9        - Return via stack in P8156 SRAM

            END
