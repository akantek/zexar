; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; ==============================================================================
; MSX HARDWARE & BIOS DEFINITIONS
; ==============================================================================

; --- MSX BIOS Entry Points ---
ENASLT:            equ $0024  ; Select slot A (FxxxSSPP) for page of address HL
BEEP:              equ $00C0  ; Used for debugging only
DISSCR:            equ $0041  ; Disable screen display
ENASCR:            equ $0044  ; Enable screen display
CHGMOD:            equ $005F  ; Change VDP Screen Mode (Input: A)
CHGCLR:            equ $0062  ; Apply Foreground/Background/Border colors
LDIRVM:            equ $005C  ; MSX BIOS routine: Block transfer to VRAM
WRTVRM:            equ $004D  ; MSX BIOS: Write single byte in A to VRAM address HL
RSLREG:            equ $0138  ; Read Primary Slot Register (PPI Port A $A8) into A

; --- MSX System Variables ---
CLIKSW:            equ $F3DB  ; Key Click Switch (0=Off, 1=On)
RG1SAV:            equ $F3E0  ; Mirror of VDP Register 1 (Display/IRQ/Sprite Size)
FORCLR:            equ $F3E9  ; Foreground Color Storage
BAKCLR:            equ $F3EA  ; Background Color Storage
BDRCLR:            equ $F3EB  ; Border Color Storage
EXPTBL:            equ $FCC1  ; Slot expansion flags for primary slots 0-3 (bit 7)
SLTTBL:            equ $FCC5  ; Secondary slot mirrors for primary slots 0-3
HTIMI:             equ $FD9F  ; VBLANK Interrupt Handler
HKEYI:             equ $FD9A  ; HBLANK Interrupt Handler (line interrupt hook)

; --- VDP (Video Display Processor) Ports ---
VDP_DATA_PORT:     equ $98    ; VRAM Data Read/Write
VDP_CONTROL_PORT:  equ $99    ; Register Write / Status Read
VDP_PALETTE_PORT:  equ $9A    ; Palette Register Write
VDP_INDIRECT_PORT: equ $9B    ; VDP Command Engine / Indirect Register Write

; --- SCREEN 2 VRAM Layout ---
VRAM_PGT_BANK0:    equ $0000  ; Pattern Generator Table - Bank 0 (Rows  0-7)
VRAM_PGT_BANK1:    equ $0800  ; Pattern Generator Table - Bank 1 (Rows  8-15)
VRAM_PGT_BANK2:    equ $1000  ; Pattern Generator Table - Bank 2 (Rows 16-23)
VRAM_PNT:          equ $1800  ; Pattern Name Table (32x24 Tile Map, 768 bytes)
VRAM_SAT:          equ $1B00  ; Sprite Attribute Table (32 sprites x 4 bytes)
VRAM_CT_BANK0:     equ $2000  ; Color Table - Bank 0 (Rows  0-7)
VRAM_CT_BANK1:     equ $2800  ; Color Table - Bank 1 (Rows  8-15)
VRAM_CT_BANK2:     equ $3000  ; Color Table - Bank 2 (Rows 16-23)
VRAM_SPT:          equ $3800  ; Sprite Pattern Generator Table

SCREEN_COLS:       equ 32     ; Tiles per horizontal row
SCREEN_ROWS:       equ 24     ; Tile rows on screen
SCREEN_WIDTH:      equ 256    ; Screen width in pixels (32 * 8)
SCREEN_HEIGHT:     equ 192    ; Screen height in pixels (24 * 8)

; --- Sprite Attribute Table (SAT) Layout ---
SAT_NUM_SPRITES:   equ 32                               ; Hardware sprite slots
SAT_ENTRY_SIZE:    equ 4                                ; Bytes per sprite (Y, X, Pattern, Color)
SAT_OFF_Y:         equ 0                                ; Offset of Y coordinate byte
SAT_OFF_X:         equ 1                                ; Offset of X coordinate byte
SAT_OFF_PAT:       equ 2                                ; Offset of Pattern index byte
SAT_OFF_COLOR:     equ 3                                ; Offset of Color / Early Clock byte
SAT_SIZE:          equ SAT_NUM_SPRITES * SAT_ENTRY_SIZE ; 128 bytes
SPRITE_HIDE_Y:     equ $D0    ; SAT Y value that hides this and all following sprites
SPRITE_OFFSCREEN_Y: equ SCREEN_HEIGHT ; Off-screen Y (hides 1 sprite without SAT $D0 stop)
SPRITE_Y_BIAS:     equ 1      ; VDP draws a sprite at screen Y = SAT Y + 1
SPRITE_EC_BIT:     equ 7      ; Bit 7 of SAT color byte = Early Clock (-32 px)
SPRITE_EC_MASK:    equ $80    ; Mask to set Early Clock bit
SPRITE_COLOR_MASK: equ $7F    ; Mask to clear Early Clock bit (keep color nibble)

; --- Active Boss Hook Table Layout (3 x 2-Byte Routine Pointers; $0000 = No-Op) ---
BOSS_HOOK_HIT:           equ 0 ; Called on player laser TILE_WEAK hit (must preserve BC, DE)
BOSS_HOOK_BEFORE_SCROLL: equ 2 ; Called by update_scroll before Bank 2 shift
BOSS_HOOK_AFTER_SCROLL:  equ 4 ; Called by update_scroll after Bank 2 shift

; --- PPI (Programmable Peripheral Interface) ---
; Used for Keyboard scanning, Memory mapping, etc.
PPI_PORT_B:        equ $A9    ; Read: Keyboard Column Status
PPI_PORT_C:        equ $AA    ; Write: Select Keyboard Row

; --- PSG (AY-3-8910 Programmable Sound Generator) ---
PSG_REG_PORT:      equ $A0    ; Write: Select PSG register (0-15)
PSG_DATA_PORT:     equ $A1    ; Write: Data for the selected PSG register

; --- MSX Colors ---
TRANSPARENT:       equ 0
BLACK:             equ 1
DARK_GREEN:        equ 2
LIGHT_GREEN:       equ 3
DARK_BLUE:         equ 4
CYAN:              equ 5
RED:               equ 6
LIGHT_BLUE:        equ 7
DARK_RED:          equ 8
LIGHT_RED:         equ 9
YELLOW:            equ 10
LIGHT_YELLOW:      equ 11
GREEN:             equ 12
MAGENTA:           equ 13
GRAY:              equ 14
WHITE:             equ 15
