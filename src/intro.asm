; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

TILE_BRICK:  equ (_brick_pattern - tile_patterns_start) / 8 ; Brick Tile ID ($00)
TILE_EMPTY:  equ $FF                                        ; Unused blank Tile ID
BRICK_COLOR: equ (RED << 4) | WHITE                         ; FG (1s) = RED, BG (0s) = WHITE

; ==============================================================================
; Routine:      intro
; Description:  Clears the SCREEN 2 Name Table, colors the brick tile in red
;               (1s) and white (0s), and draws a full 32-tile brick row at row 1.
; ==============================================================================
intro:
  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call DISSCR                             ; BIOS ($0041): Disable display (enables EI)
  di                                      ; Re-disable interrupts before VDP port access

  ; --- 2. Clear Pattern Name Table ($1800-$1AFF) ---
  ld a, TILE_EMPTY                        ; Blank tile ($FF) clears stray CHGMOD Tile 0s
  ld hl, VRAM_PNT                         ; Top third Name Table ($1800-$18FF)
  ld b, 0                                 ; 0 = fill 256 sequential tiles
  call draw_tile_row                      ; Clear rows 0-7

  ld a, TILE_EMPTY                        ; Blank tile ID ($FF)
  ld hl, VRAM_PNT + $0100                 ; Middle third Name Table ($1900-$19FF)
  ld b, 0                                 ; 0 = fill 256 sequential tiles
  call draw_tile_row                      ; Clear rows 8-15

  ld a, TILE_EMPTY                        ; Blank tile ID ($FF)
  ld hl, VRAM_PNT + $0200                 ; Bottom third Name Table ($1A00-$1AFF)
  ld b, 0                                 ; 0 = fill 256 sequential tiles
  call draw_tile_row                      ; Clear rows 16-23

  ; --- 3. Paint Brick Tile Colors in Bank 0 (1s = RED, 0s = WHITE) ---
  ld a, BRICK_COLOR                       ; High nibble = FG (1s: RED), Low = BG (0s: WHITE)
  ld hl, VRAM_CT_BANK0 + (TILE_BRICK * 8) ; Bank 0 Color Table address for brick ($2000)
  ld b, 8                                 ; 8 color bytes (one per pixel row of 8x8 tile)
  call draw_tile_row                      ; Fill VRAM $2000-$2007 with $6F

  ; --- 4. Draw Full Row of Brick Tiles at Row 1 ---
  ld a, TILE_BRICK                        ; Brick tile ID ($00)
  ld hl, VRAM_PNT + (1 * SCREEN_COLS)     ; Row 1, Column 0 in Name Table ($1820)
  ld b, SCREEN_COLS                       ; Full row = 32 columns
  call draw_tile_row                      ; Fill VRAM $1820-$183F with brick tile ID

  ; --- 5. Re-enable Display & Hold Intro Screen ---
  call ENASCR                             ; BIOS ($0044): Turn screen display back on
  di                                      ; Keep interrupts disabled until VBlank is used

.intro_loop:
  jr .intro_loop                          ; Loop indefinitely on intro screen
