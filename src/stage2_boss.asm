; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 2 Boss Configuration (Data Generated in bosses.asm) ---
; Anchored statically at (24, 15): rows 15..22 stand flush on Stage 2's row 23 floor
; (row 15 is in Bank 1 using tiles $80..$85; rows 16..22 are in Bank 2 using $86..$AF).
STAGE2_BOSS_INACTIVE:     equ 0        ; Not spawned yet
STAGE2_BOSS_ACTIVE:       equ 1        ; Visible on screen and vulnerable on TILE_WEAK
STAGE2_BOSS_DEFEATED:     equ 2        ; Defeated & erased (never respawns)
STAGE2_BOSS_START_HP:     equ 50       ; 25 hits (blue) + 25 hits (enraged red) = 50 total
STAGE2_BOSS_PHASE2_HP:    equ 25       ; At HP <= 25 (after 25 hits), shift blue -> red
STAGE2_BOSS_SCORE_POINTS: equ $50      ; +50 points (packed BCD) awarded on boss defeat
STAGE2_BOSS_BANK1_TILES:  equ 6        ; Row 15 (Bank 1) tiles: $80..$85
STAGE2_BOSS_BANK2_TILES:  equ stage2_boss_TILE_COUNT - STAGE2_BOSS_BANK1_TILES ; Rows 16..22 ($86..$AF)
STAGE2_BOSS_BANK2_HALF1:  equ 18       ; First VBlank restore chunk in Bank 2 ($86..$97; +6 Bank1 = 24 tiles)
STAGE2_BOSS_BANK2_HALF2:  equ STAGE2_BOSS_BANK2_TILES - STAGE2_BOSS_BANK2_HALF1 ; Second chunk ($98..$AF; 24 tiles)

STAGE2_BOSS_PGT_BANK1:    equ VRAM_PGT_BANK1 + stage2_boss_TILE_BASE * 8 ; Bank 1 PGT ($0C00)
STAGE2_BOSS_PGT_BANK2:    equ VRAM_PGT_BANK2 + stage2_boss_TILE_BASE * 8 ; Bank 2 PGT ($1400)
STAGE2_BOSS_CT_BANK1:     equ VRAM_CT_BANK1  + stage2_boss_TILE_BASE * 8 ; Bank 1 CT  ($2C00)
STAGE2_BOSS_CT_BANK2:     equ VRAM_CT_BANK2  + stage2_boss_TILE_BASE * 8 ; Bank 2 CT  ($3400)
STAGE2_BOSS_CT_BANK2_BODY:  equ STAGE2_BOSS_CT_BANK2 + STAGE2_BOSS_BANK1_TILES * 8 ; Bank 2 CT for $86..$AF ($3430)
STAGE2_BOSS_CT_BANK2_HALF2: equ STAGE2_BOSS_CT_BANK2_BODY + STAGE2_BOSS_BANK2_HALF1 * 8 ; Bank 2 CT for $98..$AF ($34C0)
STAGE2_BOSS_VRAM_TOP:     equ VRAM_PNT + stage2_boss_ANCHOR_Y * SCREEN_COLS + stage2_boss_ANCHOR_X
STAGE2_BOSS_COL_TOP:      equ collision_map + stage2_boss_ANCHOR_Y * SCREEN_COLS + stage2_boss_ANCHOR_X

; --- Stage 2 Boss Hook Table (Registered in boss_hooks_ptr During Stage 2 Init) ---
stage2_boss_hooks:
  defw hit_stage2_boss            ; BOSS_HOOK_HIT: TILE_WEAK laser hit
  defw stage2_boss_before_scroll  ; BOSS_HOOK_BEFORE_SCROLL: clear Bank 2 collision before shift
  defw stage2_boss_after_scroll   ; BOSS_HOOK_AFTER_SCROLL: re-stamp collision & redraw after shift


; ==============================================================================
; Routine:      reset_stage2_boss_state
; Description:  Resets all Stage 2 boss RAM variables to inactive/clean defaults
;               at Stage 2 startup (independent of Stage 1 boss state).
; Outputs:      Clears stage2_boss_state, stage2_boss_hp, stage2_boss_dirty,
;               stage2_boss_flash_timer, stage2_boss_flash_dirty
; Destroys:     A
; ==============================================================================
reset_stage2_boss_state:
  xor a                           ; A = 0 (STAGE2_BOSS_INACTIVE)
  ld (stage2_boss_state), a
  ld (stage2_boss_hp), a
  ld (stage2_boss_dirty), a
  ld (stage2_boss_flash_timer), a
  ld (stage2_boss_flash_dirty), a
  ret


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
;               stage2_boss_ANCHOR_Y) = (24, 15). Stamps non-empty boss cells
;               into collision_map using each tile's flag from stage2_boss_tiles
;               (TILE_SOLID or TILE_WEAK) and queues draw_stage2_boss in VBlank.
; Outputs:      stage2_boss_state = STAGE2_BOSS_ACTIVE, stage2_boss_hp = 10,
;               stage2_boss_dirty = 1, collision_map updated
; Destroys:     A, BC, DE, HL
; ==============================================================================
spawn_stage2_boss:
  ld a, STAGE2_BOSS_ACTIVE        ; Mark Stage 2 boss active
  ld (stage2_boss_state), a
  ld a, STAGE2_BOSS_START_HP      ; 50 laser hits (25 blue + 25 enraged red) to defeat
  ld (stage2_boss_hp), a
  xor a
  ld (stage2_boss_flash_timer), a ; Start with normal colors
  ld (stage2_boss_flash_dirty), a
  ld a, 1
  ld (stage2_boss_dirty), a       ; Queue draw_stage2_boss on next VBlank
  jp stamp_stage2_boss_collision  ; Stamp tile flags into collision_map & return


; ==============================================================================
; Routine:      hit_stage2_boss
; Description:  BOSS_HOOK_HIT callback for Stage 2. Invoked via call_boss_hook
;               when a player laser hits a TILE_WEAK ($03) cell on stage2_boss.
;               Ignored unless active with HP > 0 and not hit-flashing.
;               On hits 1-9, flashes Stage 2 boss white for 10 frames; on final
;               hit, clears collision_map, queues erase, plays boss explosion
;               FX, and awards +50 BCD points.
; Outputs:      Updates stage2_boss_hp/state/flash/dirty, collision_map, score
; Destroys:     A, HL (BC, DE preserved)
; ==============================================================================
hit_stage2_boss:
  ld a, (stage2_boss_state)       ; Only vulnerable while active on screen
  cp STAGE2_BOSS_ACTIVE
  ret nz
  ld a, (stage2_boss_hp)          ; Already at 0 HP?
  or a
  ret z
  ld a, (stage2_boss_flash_timer) ; Brief invulnerability while flashing white?
  or a
  ret nz
  ld a, (stage2_boss_flash_dirty) ; Wait for 2-frame normal CT restore to finish
  or a
  ret nz

  ld hl, stage2_boss_hp           ; Decrement remaining HP
  dec (hl)
  jr z, .s2b_hit_defeated         ; HP hit 0 -> Stage 2 boss defeated!

  ld a, stage2_boss_FLASH_FRAMES  ; Flash Stage 2 boss white for 10 frames
  ld (stage2_boss_flash_timer), a
  ld a, 1
  ld (stage2_boss_flash_dirty), a ; Queue Bank 1-2 CT flash upload in VBlank
  ret                             ; Return (BC, DE preserved)

.s2b_hit_defeated:
  ld a, STAGE2_BOSS_DEFEATED      ; Mark defeated so it never respawns
  ld (stage2_boss_state), a
  xor a
  ld (stage2_boss_flash_timer), a ; Cancel any pending flash
  ld (stage2_boss_flash_dirty), a
  push bc                         ; Preserve caller's BC (player_laser loop)
  push de                         ; Preserve caller's DE
  call clear_stage2_boss_collision ; Clear boss cells from collision_map
  pop de
  pop bc
  ld a, 1
  ld (stage2_boss_dirty), a       ; Queue draw_stage2_boss erase in VBlank
  call boss_explosion_fx          ; Play non-blocking explosion FX (preserves BC, DE)
  ld a, STAGE2_BOSS_SCORE_POINTS  ; Award +50 points (packed BCD)
  jp add_score                    ; Update score/hiscore & return (BC, DE preserved)


; ==============================================================================
; Routine:      update_stage2_boss
; Description:  Advances active Stage 2 boss per frame (ticks hit-flash timer
;               and queues normal CT restoration when the flash expires).
; Destroys:     A, HL
; ==============================================================================
update_stage2_boss:
  ld a, (stage2_boss_state)       ; Active?
  cp STAGE2_BOSS_ACTIVE
  ret nz                          ; Inactive or defeated -> nothing to do

  ld hl, stage2_boss_flash_timer
  ld a, (hl)
  or a
  ret z                           ; Not flashing -> done
  dec (hl)                        ; Decrement remaining flash frames
  ret nz                          ; Still flashing
  ld a, 1
  ld (stage2_boss_flash_dirty), a ; Flash ended -> restore normal Bank 1-2 CT
  ret


; ==============================================================================
; Routine:      stage2_boss_before_scroll
; Description:  BOSS_HOOK_BEFORE_SCROLL callback for Stage 2. If stage2_boss is
;               active during a Bank 2 scroll step, clears its collision cells
;               before the left shift so its hitbox never smears leftward.
; Destroys:     A, BC, DE, HL
; ==============================================================================
stage2_boss_before_scroll:
  ld a, (stage2_boss_state)
  cp STAGE2_BOSS_ACTIVE
  ret nz
  jp clear_stage2_boss_collision


; ==============================================================================
; Routine:      stage2_boss_after_scroll
; Description:  BOSS_HOOK_AFTER_SCROLL callback for Stage 2. If stage2_boss is
;               active during a Bank 2 scroll step, re-stamps its collision
;               cells and queues a VBlank redraw on top of the scrolled Bank 2.
; Destroys:     A, BC, DE, HL
; ==============================================================================
stage2_boss_after_scroll:
  ld a, (stage2_boss_state)
  cp STAGE2_BOSS_ACTIVE
  ret nz
  call stamp_stage2_boss_collision
  ld a, 1
  ld (stage2_boss_dirty), a
  ret


; ==============================================================================
; Routine:      draw_stage2_boss
; Description:  Draws (when STAGE2_BOSS_ACTIVE) or erases (when defeated) all
;               non-empty tiles of stage2_boss_frame_0 (8x8) at (24, 15) in
;               VRAM_PNT during VBlank, preserving background tiles in $FF
;               empty cells. Latches the VDP address only at the start of each
;               contiguous non-empty run (VRAM_PNT auto-increments).
; Outputs:      Clears stage2_boss_dirty; updates VRAM_PNT
; Destroys:     A, A', BC, DE, HL
; ==============================================================================
draw_stage2_boss:
  xor a
  ld (stage2_boss_dirty), a       ; Clear dirty flag

  ld hl, stage2_boss_frame_0      ; Source: 8x8 tile ID grid
  ld de, STAGE2_BOSS_VRAM_TOP     ; Destination: VRAM_PNT + 15*32 + 24
  ld c, stage2_boss_HEIGHT        ; 8 rows

  ld a, (stage2_boss_state)
  cp STAGE2_BOSS_ACTIVE           ; Active -> draw tiles; otherwise -> erase to $00
  jr nz, .s2b_erase_start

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

.s2b_erase_start:
  di                              ; Protect VDP address latches in VBlank
.s2b_erase_row:
  ld b, stage2_boss_WIDTH         ; 8 columns per row
  xor a
  ex af, af'                      ; A' = 0 -> VDP address not latched for this row
.s2b_erase_col:
  ld a, (hl)                      ; Read tile ID
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty cell ($FF)?
  jr z, .s2b_erase_skip           ; Preserve background tile (breaks the run)
  ex af, af'                      ; A = latched flag
  or a                            ; Already inside a latched run?
  jr nz, .s2b_erase_latched
  call set_vram_write_address     ; Latch VRAM_PNT at DE (preserves BC, DE, HL)
  ld a, 1                         ; Mark run as latched
.s2b_erase_latched:
  ex af, af'                      ; A' = latched flag (1)
  xor a                           ; Erase boss tile to blank tile $00
  out (VDP_DATA_PORT), a          ; Write $00 (VDP auto-increments to next column)
  jr .s2b_erase_next
.s2b_erase_skip:
  xor a
  ex af, af'                      ; A' = 0 -> next non-empty tile must re-latch
.s2b_erase_next:
  inc de                          ; Keep DE in sync with VDP column
  djnz .s2b_erase_col
  ; Advance DE to next row (+24 bytes = SCREEN_COLS - stage2_boss_WIDTH)
  ld a, e
  add a, SCREEN_COLS - stage2_boss_WIDTH
  ld e, a
  jr nc, .s2b_erase_nc
  inc d
.s2b_erase_nc:
  dec c
  jr nz, .s2b_erase_row
  ei                              ; Re-enable interrupts
  ret


; ==============================================================================
; Routine:      draw_stage2_boss_color
; Description:  Updates Stage 2 boss Color Tables during VBlank (hardware-safe
;               for MSX1 NTSC VBlank):
;                 - Flashing (stage2_boss_flash_timer > 0): writes all 48 tiles
;                   of stage2_boss_flash_color ($F1, WHITE on BLACK) in 1 VBlank
;                   (~1.35 ms) via 8x-unrolled OUT to Bank 1 ($2C00) & Bank 2 ($3430).
;                 - Restoring (stage2_boss_flash_timer == 0): splits the 48 normal
;                   palettes across 2 VBlanks (~1.60 ms each):
;                     dirty == 1: Bank 1 ($80..$85, 6 tiles) + Bank 2 ($86..$97, 18 tiles)
;                     dirty == 2: Bank 2 ($98..$AF, remaining 24 tiles)
; Outputs:      Updates/clears stage2_boss_flash_dirty; updates Bank 1 & 2 CT
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
draw_stage2_boss_color:
  ld a, (stage2_boss_flash_dirty) ; 1 = flash or restore half 1; 2 = restore half 2
  cp 2
  jr z, .s2b_color_restore_h2

  di                              ; Protect VDP address latches in VBlank
  ld a, (stage2_boss_flash_timer) ; Flashing (> 0) or restoring normal (0)?
  or a
  jr z, .s2b_color_restore_h1

  xor a
  ld (stage2_boss_flash_dirty), a ; Flash completes in 1 VBlank (~1.35 ms)
  ld de, STAGE2_BOSS_CT_BANK1     ; Flash row 15 tiles ($80..$85) in Bank 1 CT
  ld b, STAGE2_BOSS_BANK1_TILES
  call upload_stage2_boss_flash_range
  ld de, STAGE2_BOSS_CT_BANK2_BODY ; Flash rows 16..22 tiles ($86..$AF) in Bank 2 CT
  ld b, STAGE2_BOSS_BANK2_TILES
  call upload_stage2_boss_flash_range
  ei
  ret

.s2b_color_restore_h1:
  ld a, 2                         ; Schedule second half (24 tiles) on next VBlank
  ld (stage2_boss_flash_dirty), a
  ld de, STAGE2_BOSS_CT_BANK1     ; Restore row 15 palettes ($80..$85, 6 tiles)
  ld ix, stage2_boss_tiles
  ld b, STAGE2_BOSS_BANK1_TILES
  call upload_stage2_boss_palette_range
  ld de, STAGE2_BOSS_CT_BANK2_BODY ; Restore rows 16..18 palettes ($86..$97, 18 tiles)
  ld ix, stage2_boss_tiles + STAGE2_BOSS_BANK1_TILES * BOSS_TILE_DESC_SIZE
  ld b, STAGE2_BOSS_BANK2_HALF1
  call upload_stage2_boss_palette_range
  ei
  ret

.s2b_color_restore_h2:
  xor a
  ld (stage2_boss_flash_dirty), a ; Restore complete
  di                              ; Protect VDP address latch in VBlank
  ld de, STAGE2_BOSS_CT_BANK2_HALF2 ; Restore rows 19..22 palettes ($98..$AF, 24 tiles)
  ld ix, stage2_boss_tiles + (STAGE2_BOSS_BANK1_TILES + STAGE2_BOSS_BANK2_HALF1) * BOSS_TILE_DESC_SIZE
  ld b, STAGE2_BOSS_BANK2_HALF2
  call upload_stage2_boss_palette_range
  ei
  ret


; ==============================================================================
; Internal Helpers
; ==============================================================================

; Stamps all non-empty cells of stage2_boss_frame_0 (8x8) into collision_map at
; (24, 15) using each tile's collision flag from stage2_boss_tiles (16-bit safe
; for all 48 tiles: 47 * 6 = 282 > 255).
; Destroys: A, BC, DE, HL
stamp_stage2_boss_collision:
  ld hl, stage2_boss_frame_0      ; Source: 8x8 tile ID grid ($FF = empty)
  ld de, STAGE2_BOSS_COL_TOP      ; Destination: collision_map[15][24]
  ld c, stage2_boss_HEIGHT        ; 8 rows
.s2b_stamp_row:
  ld b, stage2_boss_WIDTH         ; 8 columns per row
.s2b_stamp_col:
  ld a, (hl)                      ; Read tile ID ($80..$AF or $FF)
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty cell ($FF)?
  jr z, .s2b_stamp_skip
  ; Look up collision flag at stage2_boss_tiles[(tile_id - TILE_BASE) * 6 + 1]
  sub stage2_boss_TILE_BASE       ; A = tile index (0..47)
  push hl
  push de
  ld l, a
  ld h, 0                         ; HL = idx
  ld e, l
  ld d, h                         ; DE = idx
  add hl, hl                      ; HL = idx * 2
  add hl, de                      ; HL = idx * 3
  add hl, hl                      ; HL = idx * 6 (0..282, 16-bit safe)
  ld de, stage2_boss_tiles + 1    ; +1 -> collision flag byte of descriptor 0
  add hl, de                      ; HL = &stage2_boss_tiles[idx].flag
  ld a, (hl)                      ; A = TILE_SOLID ($01) or TILE_WEAK ($03)
  pop de
  pop hl
  ld (de), a                      ; Write collision flag into collision_map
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

; Clears all non-empty cells of stage2_boss_frame_0 (8x8) in collision_map at
; (24, 15) back to TILE_PASSABLE ($00), leaving surrounding terrain intact.
; Destroys: A, BC, DE, HL
clear_stage2_boss_collision:
  ld hl, stage2_boss_frame_0      ; Source: 8x8 tile ID grid ($FF = empty)
  ld de, STAGE2_BOSS_COL_TOP      ; Destination: collision_map[15][24]
  ld c, stage2_boss_HEIGHT        ; 8 rows
.s2b_clear_row:
  ld b, stage2_boss_WIDTH         ; 8 columns per row
.s2b_clear_col:
  ld a, (hl)                      ; Read tile ID
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty cell ($FF)?
  jr z, .s2b_clear_skip
  xor a                           ; TILE_PASSABLE ($00)
  ld (de), a
.s2b_clear_skip:
  inc de
  djnz .s2b_clear_col
  ; Advance DE to next row (+24 bytes = SCREEN_COLS - stage2_boss_WIDTH)
  ld a, e
  add a, SCREEN_COLS - stage2_boss_WIDTH
  ld e, a
  jr nc, .s2b_clear_nc
  inc d
.s2b_clear_nc:
  dec c
  jr nz, .s2b_clear_row
  ret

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

; Streams all 48 x 8-byte normal color blocks to VRAM address DE (init only).
; Call under DI. Destroys: A, BC, DE, HL, IX
upload_stage2_boss_colors:
  ld ix, stage2_boss_tiles        ; Base of 6-byte tile descriptor table
  ld b, stage2_boss_TILE_COUNT    ; 48 tiles
  jp upload_stage2_boss_color_range

; Streams B x 8-byte color blocks starting at descriptor IX to VRAM address DE:
; uploads normal blue palettes while stage2_boss_hp > STAGE2_BOSS_PHASE2_HP (25),
; or remapped red palettes via stage2_boss_red_lut once stage2_boss_hp <= 25.
; Call under DI. Destroys: A, BC, DE, HL, IX
upload_stage2_boss_palette_range:
  ld a, (stage2_boss_hp)
  cp STAGE2_BOSS_PHASE2_HP + 1    ; HP <= 25 (25+ hits landed)?
  jp c, upload_stage2_boss_enraged_range ; Yes -> enraged red palette
  ; Fall through into normal blue color upload

; Streams B x 8-byte color blocks starting at descriptor IX to VRAM address DE.
; Call under DI. Destroys: A, BC, DE, HL, IX
upload_stage2_boss_color_range:
  call set_vram_write_address     ; Latch VRAM destination DE (preserves BC, DE, HL, IX)
  ld a, b                         ; A = remaining tiles
  ld de, BOSS_TILE_DESC_SIZE      ; +6 bytes per tile descriptor
  ld c, VDP_DATA_PORT
.s2b_cr_loop:
  ld l, (ix + 4)                  ; Color pointer low byte
  ld h, (ix + 5)                  ; Color pointer high byte
  ld b, 8                         ; 8 color rows per tile
  otir                            ; Stream 8 bytes to VDP
  add ix, de                      ; Next descriptor
  dec a
  jr nz, .s2b_cr_loop
  ret

; Streams B x 8-byte color blocks starting at descriptor IX to VRAM address DE,
; remapping each byte through stage2_boss_red_lut (256-byte page-aligned LUT:
; MSX Dark Blue 4 -> MSX Dark Red 6, MSX Light Blue 5 / 7 -> MSX Red 8).
; Unrolled 8 rows/tile (~2.20 ms for 24 tiles -> safe inside MSX1 NTSC VBlank).
; Call under DI. Destroys: A, BC, DE, HL, IX
upload_stage2_boss_enraged_range:
  call set_vram_write_address     ; Latch VRAM destination DE (preserves BC, DE, HL, IX)
  ld c, b                         ; C = remaining tiles (6, 18, or 24)
.s2b_er_loop:
  ld l, (ix + 4)                  ; Color pointer low byte
  ld h, (ix + 5)                  ; Color pointer high byte
  ld d, stage2_boss_red_lut >> 8  ; High byte of 256-byte aligned remap LUT
  ld e, (hl)                      ; Row 0
  ld a, (de)
  out (VDP_DATA_PORT), a
  inc hl
  ld e, (hl)                      ; Row 1
  ld a, (de)
  out (VDP_DATA_PORT), a
  inc hl
  ld e, (hl)                      ; Row 2
  ld a, (de)
  out (VDP_DATA_PORT), a
  inc hl
  ld e, (hl)                      ; Row 3
  ld a, (de)
  out (VDP_DATA_PORT), a
  inc hl
  ld e, (hl)                      ; Row 4
  ld a, (de)
  out (VDP_DATA_PORT), a
  inc hl
  ld e, (hl)                      ; Row 5
  ld a, (de)
  out (VDP_DATA_PORT), a
  inc hl
  ld e, (hl)                      ; Row 6
  ld a, (de)
  out (VDP_DATA_PORT), a
  inc hl
  ld e, (hl)                      ; Row 7
  ld a, (de)
  out (VDP_DATA_PORT), a
  ld de, BOSS_TILE_DESC_SIZE      ; +6 bytes to next tile descriptor
  add ix, de
  dec c
  jr nz, .s2b_er_loop
  ret

; Writes B x 8 copies of stage2_boss_flash_color[0] ($F1 = WHITE on BLACK) to
; VRAM DE using 8x-unrolled OUT (~101 T-states/tile -> ~1.35 ms for all 48 tiles).
; Call under DI during VBlank only. Destroys: A, B
upload_stage2_boss_flash_range:
  call set_vram_write_address     ; Latch VRAM destination DE (preserves BC, DE, HL)
  ld a, (stage2_boss_flash_color) ; Uniform flash byte ($F1: WHITE fg, BLACK bg)
.s2b_fr_loop:
  out (VDP_DATA_PORT), a          ; Row 0 (11 T-states: safe during TMS9918A VBlank)
  out (VDP_DATA_PORT), a          ; Row 1
  out (VDP_DATA_PORT), a          ; Row 2
  out (VDP_DATA_PORT), a          ; Row 3
  out (VDP_DATA_PORT), a          ; Row 4
  out (VDP_DATA_PORT), a          ; Row 5
  out (VDP_DATA_PORT), a          ; Row 6
  out (VDP_DATA_PORT), a          ; Row 7
  djnz .s2b_fr_loop
  ret

; Writes 8 bytes from (HL) to VDP_DATA_PORT. Preserves B and IX. Destroys: A, C, HL
write_8_vram_bytes:
  push bc                         ; Preserve outer tile loop counter B
  ld b, 8                         ; 8 bytes per 8x8 tile
  ld c, VDP_DATA_PORT
  otir                            ; Stream 8 bytes to VDP
  pop bc                          ; Restore outer tile loop counter B
  ret


; --- 256-Byte Page-Aligned Color Remap LUT for Stage 2 Boss Phase 2 (HP <= 25) ---
; Remaps both nibbles of any SCREEN 2 color byte in 1 lookup:
;   nibble 4 (DARK_BLUE / MSX Dark Blue)       -> 6 (RED / MSX Dark Red)
;   nibble 5 (CYAN / MSX Light Blue) & 7       -> 8 (DARK_RED / MSX Red)
;   all other colors                           -> unchanged
  ds (($ + $FF) AND $FF00) - $, 0
stage2_boss_red_lut:
  defb $00,$01,$02,$03,$06,$08,$06,$08,$08,$09,$0A,$0B,$0C,$0D,$0E,$0F ; FG 0
  defb $10,$11,$12,$13,$16,$18,$16,$18,$18,$19,$1A,$1B,$1C,$1D,$1E,$1F ; FG 1 (BLACK)
  defb $20,$21,$22,$23,$26,$28,$26,$28,$28,$29,$2A,$2B,$2C,$2D,$2E,$2F ; FG 2
  defb $30,$31,$32,$33,$36,$38,$36,$38,$38,$39,$3A,$3B,$3C,$3D,$3E,$3F ; FG 3
  defb $60,$61,$62,$63,$66,$68,$66,$68,$68,$69,$6A,$6B,$6C,$6D,$6E,$6F ; FG 4 -> 6 (MSX Dark Red)
  defb $80,$81,$82,$83,$86,$88,$86,$88,$88,$89,$8A,$8B,$8C,$8D,$8E,$8F ; FG 5 -> 8 (MSX Red)
  defb $60,$61,$62,$63,$66,$68,$66,$68,$68,$69,$6A,$6B,$6C,$6D,$6E,$6F ; FG 6
  defb $80,$81,$82,$83,$86,$88,$86,$88,$88,$89,$8A,$8B,$8C,$8D,$8E,$8F ; FG 7 -> 8 (MSX Red)
  defb $80,$81,$82,$83,$86,$88,$86,$88,$88,$89,$8A,$8B,$8C,$8D,$8E,$8F ; FG 8
  defb $90,$91,$92,$93,$96,$98,$96,$98,$98,$99,$9A,$9B,$9C,$9D,$9E,$9F ; FG 9
  defb $A0,$A1,$A2,$A3,$A6,$A8,$A6,$A8,$A8,$A9,$AA,$AB,$AC,$AD,$AE,$AF ; FG A (YELLOW)
  defb $B0,$B1,$B2,$B3,$B6,$B8,$B6,$B8,$B8,$B9,$BA,$BB,$BC,$BD,$BE,$BF ; FG B
  defb $C0,$C1,$C2,$C3,$C6,$C8,$C6,$C8,$C8,$C9,$CA,$CB,$CC,$CD,$CE,$CF ; FG C
  defb $D0,$D1,$D2,$D3,$D6,$D8,$D6,$D8,$D8,$D9,$DA,$DB,$DC,$DD,$DE,$DF ; FG D
  defb $E0,$E1,$E2,$E3,$E6,$E8,$E6,$E8,$E8,$E9,$EA,$EB,$EC,$ED,$EE,$EF ; FG E (GRAY)
  defb $F0,$F1,$F2,$F3,$F6,$F8,$F6,$F8,$F8,$F9,$FA,$FB,$FC,$FD,$FE,$FF ; FG F (WHITE)
