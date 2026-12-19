; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

TILE_EMPTY:        equ $FF                       ; Unused blank Tile ID
BRICK_COLOR:       equ (RED << 4) | WHITE        ; FG (1s) = RED, BG (0s) = WHITE
BERZERK_COLOR:     equ (YELLOW << 4) | BLACK     ; FG (1s) = YELLOW, BG (0s) = BLACK
ROBO_TILE_0_COLOR: equ (DARK_BLUE << 4) | WHITE  ; FG (1s) = DARK_BLUE, BG (0s) = WHITE

; ==============================================================================
; Routine:      intro
; Description:  Clears the SCREEN 2 Name Table, colors and draws a full 32-tile
;               brick row at row 1, and draws the robo_tile_0 tile at (10, 12).
; ==============================================================================
intro:
  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call DISSCR                                   ; BIOS ($0041): Disable display (enables EI)
  di                                            ; Re-disable interrupts before VDP port access

  ; --- 2. Clear Pattern Name Table ($1800-$1AFF) ---
  ld a, TILE_EMPTY                              ; Blank tile ($FF) clears stray CHGMOD Tile 0s
  ld hl, VRAM_PNT                               ; Top third Name Table ($1800-$18FF)
  ld b, 0                                       ; 0 = fill 256 sequential tiles
  call draw_tile_row                            ; Clear rows 0-7

  ld a, TILE_EMPTY                              ; Blank tile ID ($FF)
  ld hl, VRAM_PNT + $0100                       ; Middle third Name Table ($1900-$19FF)
  ld b, 0                                       ; 0 = fill 256 sequential tiles
  call draw_tile_row                            ; Clear rows 8-15

  ld a, TILE_EMPTY                              ; Blank tile ID ($FF)
  ld hl, VRAM_PNT + $0200                       ; Bottom third Name Table ($1A00-$1AFF)
  ld b, 0                                       ; 0 = fill 256 sequential tiles
  call draw_tile_row                            ; Clear rows 16-23

  ; --- 3. Paint Brick Tile Colors in Bank 0 (1s = RED, 0s = WHITE) ---
  ld a, BRICK_COLOR                             ; High nibble = FG (1s: RED), Low = BG (0s: WHITE)
  ld hl, VRAM_CT_BANK0 + (TILE_BRICK * 8)       ; Bank 0 Color Table address for brick ($2000)
  ld b, 8                                       ; 8 color bytes (one per pixel row of 8x8 tile)
  call draw_tile_row                            ; Fill VRAM $2000-$2007 with $6F

  ; --- 4. Draw Full Row of Brick Tiles at Row 1 ---
  ld a, TILE_BRICK                              ; Brick tile ID ($00)
  ld hl, VRAM_PNT + (1 * SCREEN_COLS)           ; Row 1, Column 0 in Name Table ($1820)
  ld b, SCREEN_COLS                             ; Full row = 32 columns
  call draw_tile_row                            ; Fill VRAM $1820-$183F with brick tile ID

  ; --- 5. Paint Robo Tile Colors in Bank 1 (1s = DARK_BLUE, 0s = WHITE) ---
  ld a, ROBO_TILE_0_COLOR                       ; High nibble = FG (1s), Low = BG (0s)
  ld hl, VRAM_CT_BANK1 + (TILE_ROBO_TILE_0 * 8) ; Bank 1 Color Table address for robo_tile_0
  ld b, 8                                       ; 8 color bytes (one per pixel row of 8x8 tile)
  call draw_tile_row                            ; Write 8 color bytes to Bank 1 Color Table

  ; --- 6. Draw Robo Tile at Row 10, Column 12 ---
  ld a, TILE_ROBO_TILE_0                        ; Robo tile ID ($02)
  ld hl, VRAM_PNT + (10 * SCREEN_COLS) + 12     ; Row 10, Column 12 in Name Table ($194C)
  ld b, 1                                       ; Draw 1 tile
  call draw_tile_row                            ; Write tile ID to VRAM $194C

  ; --- 7. Initialize Hardware Sprites ---
  call init_sprite_attributes                   ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 8. Re-enable Display & Start VBlank-Synced Intro Loop ---
  xor a                                         ; A = 0
  ld (vsync_flag), a                            ; Clear any stale VBlank flag before loop
  call ENASCR                                   ; BIOS ($0044): Turn display on (enables EI)
  ei                                            ; Ensure interrupts are enabled for wait_vsync

.intro_loop:
  call wait_vsync                               ; Spin until next VBlank interrupt fires
.intro_vblank_trace_start:
.intro_vblank_trace_end:

  ; --- Increment Frame Counter (Beep Every 60 Frames / ~1 Second) ---
  ld hl, frame_count                            ; Point HL to frame_count in RAM
  inc (hl)                                      ; frame_count++

  ld a, (hl)                                    ; Load updated frame_count into A
  cp 60                                         ; Compare A against 60 frames
  jr nz, .not_60_frames                         ; Skip reset/beep if frame_count != 60

  ld (hl), 0                                    ; Reset frame_count back to 0
  call BEEP                                     ; BIOS ($00C0): Play debug beep (~1 Hz)

.not_60_frames:
  jr .intro_loop                                ; Loop indefinitely on intro screen


; ==============================================================================
; Routine:      init_sprite_attributes
; Description:  Initializes the Sprite Attribute Table (SAT) at startup.
;               First, it copies the default sprite configuration data (Y, X, 
;               Pattern, Color) from ROM into the shadow SAT in RAM. Then, it 
;               transfers this freshly initialized shadow memory into the VDP 
;               VRAM so sprites are correctly positioned for the first frame.
;
; [!] WARNING:  Interrupts MUST be disabled (DI) before calling this routine,
;               as it relies on 'write_vram_large' which uses direct VDP port
;               I/O and will corrupt if a VBlank interrupts the address setup.
;
; Inputs:       None (Relies on INIT_NUM_SPRITES constant)
; Outputs:      - Populates 'shadow_sat' buffer in RAM
;               - Writes to VRAM $1B00 (SCREEN 2 Sprite Attribute Table)
; Destroys:     A, BC, DE, HL (from LDIR and write_vram_large)
; ==============================================================================
init_sprite_attributes:
  ; 1. Fill all 128 bytes of shadow_sat with $D0 (hide all 32 sprites)
  ld hl, shadow_sat                 ; Start at first byte of shadow SAT in RAM
  ld a, $D0                         ; Y = $D0 hides sprite and all following sprites
  ld b, 128                         ; 32 sprites * 4 bytes = 128 bytes total
.clear_shadow_sat_loop:
  ld (hl), a                        ; Write $D0 to current shadow SAT byte
  inc hl                            ; Advance to next byte in shadow SAT
  djnz .clear_shadow_sat_loop       ; Repeat for all 128 bytes

  ; 2. Copy initial sprite attributes into shadow_sat (if BC > 0)
  ld hl, stage1_sprites_attributes_data ; Source sprite attributes in ROM
  ld de, shadow_sat                     ; Destination shadow SAT in RAM
  ld bc, INIT_NUM_SPRITES * 4           ; Number of active sprite bytes
  ld a, b                               ; Load high byte of BC into A
  or c                                  ; Check if BC == 0
  jr z, .skip_sat_copy                  ; Skip LDIR if 0 (avoids 64 KB copy)
  ldir                                  ; Copy active sprites into shadow_sat
.skip_sat_copy:

  ; 3. Copy full 128-byte shadow_sat to VRAM_SAT ($1B00)
  ld hl, shadow_sat                     ; Source shadow SAT in RAM
  ld de, VRAM_SAT                       ; Destination Sprite Attribute Table ($1B00)
  ld bc, 128                            ; Copy all 32 sprites * 4 bytes (128 bytes)
  call write_vram_large                 ; Upload entire SAT so RAM and VRAM match
  ret                                   ; Return to caller


; --- Initial Sprite Attributes (Y - 1, X, Pattern Index, Color) ---
INIT_NUM_SPRITES: equ 2

stage1_sprites_attributes_data:
  db 96 - 1, 120, SPRITE_ZEXAR_HEAD_GRAY, GRAY        ; Sprite 0: gray helmet layer
  db 96 - 1, 120, SPRITE_ZEXAR_HEAD_BLUE, LIGHT_BLUE  ; Sprite 1: blue visor layer

