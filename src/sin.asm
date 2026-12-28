; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Shared 64-Entry Signed Sine Lookup Table (Normalized Amplitude = 64) ---
; Scale output with arithmetic right shifts (SRA A) to reuse for any amplitude:
;   no shift = +/-64 px | 1x SRA = +/-32 px | 2x SRA = +/-16 px | 3x SRA = +/-8 px
SIN_TABLE_SIZE: equ 64            ; Entries covering a full 360-degree cycle
SIN_TABLE_MASK: equ 63            ; Bitmask to wrap any 0..255 phase into 0..63


; ==============================================================================
; Routine:      get_sin
; Description:  Returns the signed 8-bit sine value (-64..+64) from sin_table
;               for phase index A (automatically masked to 0..63).
; Inputs:       A = Phase index (0..255; wraps every 64 steps)
; Outputs:      A = Signed sine value (-64..+64)
; Destroys:     A, HL (BC, DE, IX preserved)
; ==============================================================================
get_sin:
  and SIN_TABLE_MASK              ; Wrap phase index into 0..63
  ld hl, sin_table                ; Base address of 64-byte sine LUT
  add a, l                        ; Compute sin_table + index (16-bit safe)
  ld l, a
  jr nc, .get_sin_nc
  inc h
.get_sin_nc:
  ld a, (hl)                      ; Read signed sine byte (-64..+64)
  ret                             ; Return (BC, DE, IX preserved)


; 64-entry signed sine LUT: round(64 * sin(2 * pi * i / 64))
sin_table:
  defb $00, $06, $0C, $13, $18, $1E, $24, $29 ;  0.. 7:  +0,  +6, +12, +19, +24, +30, +36, +41
  defb $2D, $31, $35, $38, $3B, $3D, $3F, $40 ;  8..15: +45, +49, +53, +56, +59, +61, +63, +64
  defb $40, $40, $3F, $3D, $3B, $38, $35, $31 ; 16..23: +64, +64, +63, +61, +59, +56, +53, +49
  defb $2D, $29, $24, $1E, $18, $13, $0C, $06 ; 24..31: +45, +41, +36, +30, +24, +19, +12,  +6
  defb $00, $FA, $F4, $ED, $E8, $E2, $DC, $D7 ; 32..39:  +0,  -6, -12, -19, -24, -30, -36, -41
  defb $D3, $CF, $CB, $C8, $C5, $C3, $C1, $C0 ; 40..47: -45, -49, -53, -56, -59, -61, -63, -64
  defb $C0, $C0, $C1, $C3, $C5, $C8, $CB, $CF ; 48..55: -64, -64, -63, -61, -59, -56, -53, -49
  defb $D3, $D7, $DC, $E2, $E8, $ED, $F4, $FA ; 56..63: -45, -41, -36, -30, -24, -19, -12,  -6
