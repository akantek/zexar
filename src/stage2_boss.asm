; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 2 Boss Configuration (Data Generated in bosses.asm) ---
; Anchored statically at (24, 15): rows 15..22 stand flush on Stage 2's row 23 floor
; (row 15 is in Bank 1; rows 16..22 are in Bank 2).
STAGE2_BOSS_PGT_BANK1: equ VRAM_PGT_BANK1 + stage2_boss_TILE_BASE * 8 ; Bank 1 PGT ($0C00)
STAGE2_BOSS_PGT_BANK2: equ VRAM_PGT_BANK2 + stage2_boss_TILE_BASE * 8 ; Bank 2 PGT ($1400)
STAGE2_BOSS_CT_BANK1:  equ VRAM_CT_BANK1  + stage2_boss_TILE_BASE * 8 ; Bank 1 CT  ($2C00)
STAGE2_BOSS_CT_BANK2:  equ VRAM_CT_BANK2  + stage2_boss_TILE_BASE * 8 ; Bank 2 CT  ($3400)
STAGE2_BOSS_VRAM_TOP:  equ VRAM_PNT + stage2_boss_ANCHOR_Y * SCREEN_COLS + stage2_boss_ANCHOR_X
STAGE2_BOSS_COL_TOP:   equ collision_map + stage2_boss_ANCHOR_Y * SCREEN_COLS + stage2_boss_ANCHOR_X


; ==============================================================================
; Routine:      load_stage2_boss_tiles
; Description:  Preloads stage2_boss_tiles ($80..$AF, 48 tiles) patterns and
;               colors into Banks 1 and 2 while the display is blanked during
;               Stage 2 setup.
;
; [!] WARNING:  Call only with display disabled and interrupts disabled (DI).
;
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
load_stage2_boss_tiles:
  ld de, STAGE2_BOSS_PGT_BANK1    ; Bank 1 PGT ($0C00) for row 15
  call upload_stage2_boss_patterns
  ld de, STAGE2_BOSS_PGT_BANK2    ; Bank 2 PGT ($1400) for rows 16..22
  call upload_stage2_boss_patterns
  ld de, STAGE2_BOSS_CT_BANK1     ; Bank 1 CT ($2C00)
  call upload_stage2_boss_colors
  ld de, STAGE2_BOSS_CT_BANK2     ; Bank 2 CT ($3400)
  jp upload_stage2_boss_colors


; ==============================================================================
; Routine:      spawn_stage2_boss
; Description:  Activates stage2_boss statically at (stage2_boss_ANCHOR_X,
;               stage2_boss_ANCHOR_Y) = (24, 15) once Bank 2 scrolling reaches
;               the right end of Stage 2. Stamps non-empty boss cells into
;               collision_map as TILE_SOLID and sets boss_dirty = 1 so the next
;               VBlank draws the 8x8 boss to VRAM_PNT.
; Outputs:      boss_state = BOSS_STATE_ACTIVE, boss_dirty = 1, collision_map
; Destroys:     A, BC, DE, HL
; ==============================================================================
spawn_stage2_boss:
  ld a, BOSS_STATE_ACTIVE         ; Mark boss active (prevents re-spawning)
  ld (boss_state), a
  ld a, 1
  ld (boss_dirty), a              ; Queue draw_stage2_boss on next VBlank

  ; Stamp non-empty cells of stage2_boss_frame_0 into collision_map (8 rows x 8 cols)
  ld hl, stage2_boss_frame_0         ; Source: 8x8 tile ID grid ($FF = empty)
  ld de, STAGE2_BOSS_COL_TOP      ; Destination: collision_map[15][24]
  ld c, stage2_boss_HEIGHT        ; 8 rows
.s2b_stamp_row:
  ld b, stage2_boss_WIDTH         ; 8 columns per row
.s2b_stamp_col:
  ld a, (hl)                      ; Read tile ID
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty cell ($FF)?
  jr z, .s2b_stamp_skip
  ld a, TILE_SOLID                ; Solid boss hull
  ld (de), a
.s2b_stamp_skip:
  inc de
  djnz .s2b_stamp_col
  ; Advance DE to next row (+24 bytes = SCREEN_COLS - stage2_boss_WIDTH)
  ld a, e
  add a, SCREEN_COLS - stage2_boss_WIDTH
  ld e, a
  jr nc, .s2b_stamp_nc
  inc d
.s2b_stamp_nc:
  dec c
  jr nz, .s2b_stamp_row
  ret


; ==============================================================================
; Routine:      draw_stage2_boss
; Description:  Draws all non-empty tiles of stage2_boss_frame_0 (8x8) at
;               (24, 15) into VRAM_PNT during VBlank, preserving background
;               stars in $FF empty cells. Latches the VDP address only at the
;               start of each contiguous run of non-empty tiles (VRAM_PNT
;               auto-increments), instead of once per tile.
; Outputs:      Clears boss_dirty; updates VRAM_PNT
; Destroys:     A, A', BC, DE, HL
; ==============================================================================
draw_stage2_boss:
  xor a
  ld (boss_dirty), a              ; Clear dirty flag

  ld hl, stage2_boss_frame_0      ; Source: 8x8 tile ID grid
  ld de, STAGE2_BOSS_VRAM_TOP     ; Destination: VRAM_PNT + 15*32 + 24
  ld c, stage2_boss_HEIGHT        ; 8 rows

  di                              ; Protect VDP address latches in VBlank
.s2b_draw_row:
  ld b, stage2_boss_WIDTH         ; 8 columns per row
  xor a
  ex af, af'                      ; A' = 0 -> VDP address not latched for this row
.s2b_draw_col:
  ld a, (hl)                      ; Read tile ID
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty cell ($FF)?
  jr z, .s2b_draw_skip            ; Preserve background tile (breaks the run)
  ex af, af'                      ; A = latched flag, A' = tile ID
  or a                            ; Already inside a latched run?
  jr nz, .s2b_draw_latched
  call set_vram_write_address     ; Latch VRAM_PNT at DE (preserves BC, DE, HL)
  ld a, 1                         ; Mark run as latched
.s2b_draw_latched:
  ex af, af'                      ; A = tile ID, A' = latched flag (1)
  out (VDP_DATA_PORT), a          ; Write tile (VDP auto-increments to next column)
  jr .s2b_draw_next
.s2b_draw_skip:
  xor a
  ex af, af'                      ; A' = 0 -> next non-empty tile must re-latch
.s2b_draw_next:
  inc de                          ; Keep DE in sync with VDP column
  djnz .s2b_draw_col
  ; Advance DE to next row (+24 bytes = SCREEN_COLS - stage2_boss_WIDTH)
  ld a, e
  add a, SCREEN_COLS - stage2_boss_WIDTH
  ld e, a
  jr nc, .s2b_draw_nc
  inc d
.s2b_draw_nc:
  dec c
  jr nz, .s2b_draw_row
  ei                              ; Re-enable interrupts
  ret


; ==============================================================================
; Internal Helpers
; ==============================================================================

; Streams 48 x 8-byte pattern blocks from stage2_boss_tiles to VRAM address DE.
; Call under DI. Destroys: A, BC, DE, HL, IX
upload_stage2_boss_patterns:
  call set_vram_write_address     ; Latch VRAM destination DE
  ld ix, stage2_boss_tiles        ; Base of 6-byte tile descriptor table
  ld b, stage2_boss_TILE_COUNT    ; 48 tiles
.s2b_pat_loop:
  ld l, (ix + 2)                  ; Pattern pointer low byte
  ld h, (ix + 3)                  ; Pattern pointer high byte
  call write_8_vram_bytes         ; Stream 8 pattern bytes to VDP_DATA_PORT
  ld de, BOSS_TILE_DESC_SIZE      ; Advance IX by 6 bytes
  add ix, de
  djnz .s2b_pat_loop
  ret

; Streams 48 x 8-byte color blocks from stage2_boss_tiles to VRAM address DE.
; Call under DI. Destroys: A, BC, DE, HL, IX
upload_stage2_boss_colors:
  call set_vram_write_address     ; Latch VRAM destination DE
  ld ix, stage2_boss_tiles        ; Base of 6-byte tile descriptor table
  ld b, stage2_boss_TILE_COUNT    ; 48 tiles
.s2b_col_loop:
  ld l, (ix + 4)                  ; Color pointer low byte
  ld h, (ix + 5)                  ; Color pointer high byte
  call write_8_vram_bytes         ; Stream 8 color bytes to VDP_DATA_PORT
  ld de, BOSS_TILE_DESC_SIZE      ; Advance IX by 6 bytes
  add ix, de
  djnz .s2b_col_loop
  ret

; Writes 8 bytes from (HL) to VDP_DATA_PORT. Preserves B and IX. Destroys: A, C, HL
write_8_vram_bytes:
  push bc                         ; Preserve outer tile loop counter B
  ld b, 8                         ; 8 bytes per 8x8 tile
  ld c, VDP_DATA_PORT
  otir                            ; Stream 8 bytes to VDP
  pop bc                          ; Restore outer tile loop counter B
  ret
