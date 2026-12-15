; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; ==============================================================================
; MSX HARDWARE & BIOS DEFINITIONS
; ==============================================================================

; --- MSX BIOS Entry Points ---
BEEP:    equ $00C0  ; Used for debugging only
DISSCR:  equ $0041  ; Disable screen display
ENASCR:  equ $0044  ; Enable screen display
CHGMOD:  equ $005F  ; Change VDP Screen Mode (Input: A)
CHGCLR:  equ $0062  ; Apply Foreground/Background/Border colors
LDIRVM:  equ $005C  ; MSX BIOS routine: Block transfer to VRAM
WRTVRM:  equ $004D  ; MSX BIOS: Write single byte in A to VRAM address HL

; --- MSX System Variables ---
CLIKSW:  equ $F3DB  ; Key Click Switch (0=Off, 1=On)
FORCLR:  equ $F3E9  ; Foreground Color Storage
BAKCLR:  equ $F3EA  ; Background Color Storage
BDRCLR:  equ $F3EB  ; Border Color Storage
HTIMI:   equ $FD9F  ; VBLANK Interrupt Handler
HKEYI:   equ $FD9A  ; HBLANK Interrupt Handler (line interrupt hook)

; --- VDP (Video Display Processor) Ports ---
VDP_DATA_PORT:          equ $98  ; VRAM Data Read/Write
VDP_CONTROL_PORT:       equ $99  ; Register Write / Status Read
VDP_PALETTE_PORT:       equ $9A  ; Palette Register Write
VDP_INDIRECT_PORT:      equ $9B  ; VDP Command Engine / Indirect Register Write

; --- MSX Colors ---
TRANSPARENT:  equ 0
BLACK:        equ 1
DARK_GREEN:   equ 2
LIGHT_GREEN:  equ 3
DARK_BLUE:    equ 4
CYAN:         equ 5
RED:          equ 6
LIGHT_BLUE:   equ 7
DARK_RED:     equ 8
LIGHT_RED:    equ 9
YELLOW:       equ 10
LIGHT_YELLOW: equ 11
GREEN:        equ 12
MAGENTA:      equ 13
GRAY:         equ 14
WHITE:        equ 15

