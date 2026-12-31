; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- ASCII Tile IDs (Glyphs Are Loaded at Their ASCII Codes, So Tile ID = ASCII) ---
ASCII_SPACE:                equ 32  ; Tile ID for space glyph
ASCII_0:                    equ 48  ; Tile ID for digit 0 (digits 0-9 = 48..57)
ASCII_A:                    equ 65  ; Tile ID for letter A (letters A-Z = 65..90)
ASCII_UNDERSCORE:           equ 95  ; Tile ID for underscore glyph

TEXT_NUM_DIGITS:            equ 10  ; Glyphs 0-9 (contiguous in fonts.asm)
TEXT_NUM_LETTERS:           equ 26  ; Glyphs A-Z (contiguous in fonts.asm, right after 9)

; --- Stage Title Card Layout ("STAGE N" Centered on Bank 1) ---
STAGE_TITLE_FRAMES:         equ 120 ; Stage title card duration (2 seconds at 60 Hz)
STAGE_TITLE_ROW:            equ 11  ; Title row (Bank 1: rows 8-15)
STAGE_TITLE_COL:            equ 12  ; Title column (centers 7-char "STAGE N")
STAGE_TITLE_VRAM:           equ VRAM_PNT + STAGE_TITLE_ROW * SCREEN_COLS + STAGE_TITLE_COL


; ==============================================================================
; Routine:      clear_screen2
; Description:  Blanks the whole SCREEN 2 tile map: makes tile 0 an empty
;               pattern colored BLACK on BLACK in all 3 banks, then fills all
;               768 Name Table cells with tile 0.
;
; [!] WARNING:  Call with display disabled and interrupts disabled (DI).
;
; Destroys:     A, BC, DE
; ==============================================================================
clear_screen2:
  ; --- 1. Make Tile 0 Blank (Empty Pattern, BLACK/BLACK Color) in Banks 0-2 ---
  ld c, VRAM_PGT_BANK0 >> 8       ; C = bank PGT high byte ($00 -> $08 -> $10)
.clear_screen2_bank:
  ld d, c                         ; DE = tile 0 pattern address of this bank
  ld e, 0                         ;
  call set_vram_write_address     ; Latch PGT write address (preserves BC, DE)
  xor a                           ; A = 0 (no pixels set)
  ld b, 8                         ; 8 pattern rows
.clear_screen2_pattern:
  out (VDP_DATA_PORT), a          ; Write empty pattern row
  djnz .clear_screen2_pattern     ; Repeat for all 8 rows

  set 5, d                        ; DE = matching Color Table address (+$2000)
  call set_vram_write_address     ; Latch CT write address
  ld a, BLACK | (BLACK << 4)      ; Foreground and background both BLACK ($11)
  ld b, 8                         ; 8 color rows
.clear_screen2_color:
  out (VDP_DATA_PORT), a          ; Write BLACK/BLACK color row
  djnz .clear_screen2_color       ; Repeat for all 8 rows

  ld a, c                         ; Advance to next bank (+$0800)
  add a, VRAM_PGT_BANK1 >> 8      ; $00 -> $08 -> $10 -> $18
  ld c, a                         ;
  cp VRAM_PNT >> 8                ; Past Bank 2 ($18)?
  jr nz, .clear_screen2_bank      ; No -> blank tile 0 in next bank

  ; --- 2. Fill All 768 Name Table Cells with Tile 0 ---
  ld de, VRAM_PNT                 ; Destination: Name Table ($1800)
  call set_vram_write_address     ; Latch VRAM write address
  xor a                           ; A = tile 0 (blank)
  ld c, 3                         ; 3 banks x 256 cells
.clear_screen2_pnt_bank:
  ld b, 0                         ; 0 = 256 cells
.clear_screen2_pnt_cell:
  out (VDP_DATA_PORT), a          ; Write blank tile ID
  djnz .clear_screen2_pnt_cell    ; Repeat for 256 cells
  dec c                           ; Next bank of cells
  jr nz, .clear_screen2_pnt_bank  ; Repeat for all 3 banks
  ret                             ; Return to caller


; ==============================================================================
; Routine:      load_text_font
; Description:  Uploads font glyphs 0-9, A-Z, and space into one SCREEN 2 bank
;               at their ASCII tile IDs (48-57, 65-90, 32), colored with the
;               gray/white text gradient, so plain ASCII strings can be written
;               straight to the Name Table with print_text.
;
; [!] WARNING:  Call with display disabled and interrupts disabled (DI).
;               Text only shows on screen rows that belong to the loaded bank
;               (Bank 0 = rows 0-7, Bank 1 = rows 8-15, Bank 2 = rows 16-23).
;
; Inputs:       DE = Bank PGT base (VRAM_PGT_BANK0, VRAM_PGT_BANK1, or VRAM_PGT_BANK2)
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_text_font:
  ; --- 1. Patterns: Digits 0-9 Then A-Z (One Contiguous Run in fonts.asm) ---
  push de                         ; Save bank PGT base
  ld hl, ASCII_0 * 8              ; Offset of tile 48 in the bank
  add hl, de                      ;
  ex de, hl                       ; DE = PGT address of '0'
  ld hl, _font_0_pattern          ; Source: digit 0 glyph in ROM
  ld bc, TEXT_NUM_DIGITS * 8      ; 10 digits * 8 bytes
  call write_vram_large           ; Copy 0-9 (HL now points at _font_A_pattern)

  pop de                          ; DE = bank PGT base
  push de                         ; Keep it saved for later steps
  push hl                         ; Save source pointer (_font_A_pattern)
  ld hl, ASCII_A * 8              ; Offset of tile 65 in the bank
  add hl, de                      ;
  ex de, hl                       ; DE = PGT address of 'A'
  pop hl                          ; HL = _font_A_pattern
  ld bc, TEXT_NUM_LETTERS * 8     ; 26 letters * 8 bytes
  call write_vram_large           ; Copy A-Z

  pop de                          ; DE = bank PGT base
  push de                         ; Keep it saved for the color steps
  ld hl, ASCII_SPACE * 8          ; Offset of tile 32 in the bank
  add hl, de                      ;
  ex de, hl                       ; DE = PGT address of ' '
  ld hl, _font_space_pattern      ; Source: space glyph in ROM
  ld bc, 8                        ; 1 glyph * 8 bytes
  call write_vram_large           ; Copy space

  ; --- 2. Colors: Same 8-Row Gradient for Every Glyph (CT = PGT + $2000) ---
  pop de                          ; DE = bank PGT base
  set 5, d                        ; DE = bank Color Table base (+$2000)
  push de                         ; Save bank CT base
  ld hl, ASCII_0 * 8              ;
  add hl, de                      ;
  ex de, hl                       ; DE = CT address of '0'
  ld b, TEXT_NUM_DIGITS           ; 10 glyphs
  call .load_text_font_colors     ; Color 0-9

  pop de                          ; DE = bank CT base
  push de                         ;
  ld hl, ASCII_A * 8              ;
  add hl, de                      ;
  ex de, hl                       ; DE = CT address of 'A'
  ld b, TEXT_NUM_LETTERS          ; 26 glyphs
  call .load_text_font_colors     ; Color A-Z

  pop de                          ; DE = bank CT base
  ld hl, ASCII_SPACE * 8          ;
  add hl, de                      ;
  ex de, hl                       ; DE = CT address of ' '
  ld b, 1                         ; 1 glyph
  ; Fall through: color space and return

; Internal helper: writes text_font_color to B consecutive glyphs at VRAM DE.
.load_text_font_colors:
  call set_vram_write_address     ; Point VDP at Color Table address DE
.load_text_font_glyph:
  push bc                         ; Save remaining glyph count
  ld hl, text_font_color          ; Source: 8-byte color gradient
  ld b, 8                         ; 8 color rows per glyph
  ld c, VDP_DATA_PORT             ; VDP data port for OTIR
  otir                            ; Write 8 color bytes
  pop bc                          ; Restore glyph count
  djnz .load_text_font_glyph      ; Repeat for each glyph
  ret                             ; Return to caller


; ==============================================================================
; Routine:      load_digits_font
; Description:  Uploads only digits 0-9 into one SCREEN 2 bank at their ASCII
;               tile IDs (48..57), colored with text_font_color. Ideal for HUD
;               scoreboards in Bank 0 without uploading unused letters.
;
; [!] WARNING:  Call with display disabled and interrupts disabled (DI).
;
; Inputs:       DE = Bank PGT base (VRAM_PGT_BANK0, VRAM_PGT_BANK1, or VRAM_PGT_BANK2)
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_digits_font:
  push de                         ; Save bank PGT base
  ld hl, ASCII_0 * 8              ; Offset of tile 48 ('0') in the bank
  add hl, de                      ;
  ex de, hl                       ; DE = PGT address of '0'
  ld hl, _font_0_pattern          ; Source: digit 0 glyph in ROM (0-9 contiguous)
  ld bc, TEXT_NUM_DIGITS * 8      ; 10 digits * 8 bytes = 80 bytes
  call write_vram_large           ; Copy 0-9 patterns to PGT

  pop de                          ; Restore bank PGT base
  set 5, d                        ; DE = bank Color Table base (+$2000)
  ld hl, ASCII_0 * 8              ; Offset of tile 48 ('0') in CT
  add hl, de                      ;
  ex de, hl                       ; DE = CT address of '0'
  ld b, TEXT_NUM_DIGITS           ; 10 digit glyphs
  jp .load_text_font_colors       ; Color 0-9 and return


; ==============================================================================
; Routine:      prepare_text_screen
; Description:  Prepares a clean centered text screen: blanks display (DI),
;               clears SCREEN 2 Name Table and tile 0, hides all hardware
;               sprites, and loads the ASCII font (0-9, A-Z, space) into
;               Bank 1 (rows 8-15). Leaves display blanked with DI set so
;               the caller can print one or more lines with print_text.
; Destroys:     A, BC, DE, HL
; ==============================================================================
prepare_text_screen:
  call disable_display            ; Blank screen via DISSCR and leave DI set
  call clear_screen2              ; Blank tile 0 in all banks & clear Name Table
  xor a                           ; A = 0 active sprites (fill SAT with $D0)
  call init_sprite_attributes     ; Clear shadow_sat and upload to VRAM_SAT
  ld de, VRAM_PGT_BANK1           ; Bank 1 owns centered screen rows 8-15
  jp load_text_font               ; Load 0-9, A-Z, space at ASCII IDs & return


; ==============================================================================
; Routine:      wait_frames
; Description:  Waits for B VBlank frames (1..255, or 256 if B = 0) using
;               wait_vsync. Call with display on and interrupts enabled (EI).
; Inputs:       B = Number of VBlank frames to wait (e.g. 120 = 2s, 180 = 3s)
; Destroys:     A, B
; ==============================================================================
wait_frames:
  call wait_vsync                 ; Wait for next VBlank (preserves B)
  djnz wait_frames                ; Loop until B frames have elapsed
  ret                             ; Return to caller


; ==============================================================================
; Routine:      show_stage_title
; Description:  Shows a centered stage title card (e.g. "STAGE 1", "STAGE 2"):
;               blanks the display, clears the screen, hides all sprites, prints
;               the zero-terminated string in HL at STAGE_TITLE_VRAM (row 11,
;               col 12), turns the display on, and waits STAGE_TITLE_FRAMES
;               (120 frames = 2 seconds at 60 Hz). Returns with display ON and
;               interrupts enabled.
; Inputs:       HL = Zero-terminated stage title string (7 chars, e.g. "STAGE 1")
; Destroys:     A, BC, DE, HL
; ==============================================================================
show_stage_title:
  push hl                         ; Preserve title string pointer across screen setup
  call prepare_text_screen        ; Blank display, clear screen/sprites, load Bank 1 font
  pop hl                          ; Restore HL = stage title string
  ld de, STAGE_TITLE_VRAM         ; Destination: row 11, column 12
  call print_text                 ; Write string to the Name Table
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank
  ld b, STAGE_TITLE_FRAMES        ; Wait 2 seconds (120 frames at 60 Hz)
  jp wait_frames                  ; Wait and return to caller


; ==============================================================================
; Routine:      print_text
; Description:  Writes a zero-terminated ASCII string to the Name Table starting
;               at VRAM address DE. Each character byte is used directly as the
;               tile ID, so the glyphs must already be loaded at their ASCII
;               codes (see load_text_font) in the bank that owns that row.
;
; [!] WARNING:  Call with display disabled and interrupts disabled (DI), or
;               during VBlank with interrupts disabled.
;
; Inputs:       HL = Zero-terminated ASCII string
;               DE = Name Table address (VRAM_PNT + row * SCREEN_COLS + col)
; Outputs:      HL = Address of the terminating zero
; Destroys:     A
; ==============================================================================
print_text:
  call set_vram_write_address     ; Latch Name Table write address
.print_text_loop:
  ld a, (hl)                      ; Read next character
  or a                            ; End of string (0)?
  ret z                           ; Yes -> done
  out (VDP_DATA_PORT), a          ; Write character as tile ID
  inc hl                          ; Advance to next character
  jr .print_text_loop             ; Repeat until terminator


; --- Text Glyph Color Gradient (Gray/White on Black, Matches font_color) ---
text_font_color:
  defb (GRAY << 4) | BLACK, (GRAY << 4) | BLACK
  defb (WHITE << 4) | BLACK, (WHITE << 4) | BLACK
  defb (WHITE << 4) | BLACK, (WHITE << 4) | BLACK
  defb (GRAY << 4) | BLACK, (GRAY << 4) | BLACK
