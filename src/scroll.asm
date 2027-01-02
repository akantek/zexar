; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Bank 2 Horizontal Scroll Configuration ---
SCROLL_STEP_FRAMES:   equ 30                      ; Scroll 1 tile every 30 frames (0.5s at 60 Hz)
VRAM_PNT_BANK2:       equ VRAM_PNT + $0200        ; Bank 2 Name Table ($1A00..$1AFF, rows 16..23)
COLLISION_MAP_BANK2:  equ collision_map + $0200   ; Bank 2 collision_map page ($C400..$C4FF)
BANK2_FLAG_LUT_HI:    equ (bank_flag_lut >> 8) + 2 ; High byte of Bank 2 flag LUT ($C7)
SCROLL_BANK_ROWS:     equ 8                       ; 8 tile rows per SCREEN 2 bank
SCROLL_BANK_BYTES:    equ SCREEN_COLS * SCROLL_BANK_ROWS ; 256 bytes per SCREEN 2 bank


; ==============================================================================
; Routine:      reset_scroll_state
; Description:  Initializes Bank 2 scrolling to column 0 for the active stage:
;               stores scroll_max_col and scroll_src_ptr, clears scroll_col and
;               scroll_dirty, arms scroll_timer (30 frames), and copies the
;               initial 256-byte Bank 2 Name Table into scroll_bank2_pnt.
; Inputs:       HL = initial 256-byte Bank 2 Name Table (<stage>_scroll2_init)
;               DE = incoming column-major tile table (<stage>_scroll2_cols)
;               A  = max scroll column (<stage>_scroll2_max_col)
; Outputs:      Resets scroll_* RAM variables and populates scroll_bank2_pnt
; Destroys:     A, BC, DE, HL
; ==============================================================================
reset_scroll_state:
  ld (scroll_max_col), a          ; Store active stage's max scroll column
  ld (scroll_src_ptr), de         ; Store pointer to first incoming column (col 32)

  xor a                           ; A = 0
  ld (scroll_col), a              ; Start at leftmost column (0)
  ld (scroll_dirty), a            ; Initial Bank 2 already drawn by draw_screen_map
  ld a, SCROLL_STEP_FRAMES        ; 30 frames (0.5 s) before first 1-tile shift
  ld (scroll_timer), a

  ; Copy initial Bank 2 (cols 0..31) from HL into 256-byte shadow PNT buffer ($C800)
  ld de, scroll_bank2_pnt
  ld bc, SCROLL_BANK_BYTES        ; 256 bytes
  ldir
  ret


; ==============================================================================
; Routine:      update_scroll
; Description:  Advances Bank 2 horizontal scroll while the player is alive and
;               in PLAYER_STATE_SPACESHIP, stopping once scroll_col reaches
;               scroll_max_col. Every 30 frames, shifts all 8 rows of
;               scroll_bank2_pnt and Bank 2's collision_map left by 1 tile,
;               fills column 31 with the next 8-byte column from ROM, and sets
;               scroll_dirty = 1 for VBlank upload.
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
update_scroll:
  ; --- 1. Only Scroll While Player Is Alive & in Spaceship Form ---
  ld a, (player_alive)
  or a
  ret z                           ; Player dead -> no scroll
  ld a, (player_state)
  cp PLAYER_STATE_SPACESHIP
  ret nz                          ; Robot or transforming -> no scroll

  ; --- 2. Stop Once End of [scroll 2] Map Is Reached ---
  ld hl, scroll_max_col
  ld a, (scroll_col)
  cp (hl)
  ret nc                          ; Already at end of Bank 2 scroll map

  ; --- 3. Tick 30-Frame Scroll Cadence ---
  ld hl, scroll_timer
  dec (hl)
  ret nz                          ; Wait until 30 frames elapse
  ld (hl), SCROLL_STEP_FRAMES     ; Reload 30-frame timer

  ; --- 4. Advance scroll_col & Shift Shadow PNT + Collision Map Left 1 Tile ---
  ld hl, scroll_col
  inc (hl)

  ld a, BOSS_HOOK_BEFORE_SCROLL
  call call_boss_hook             ; Remove active boss collision so it won't smear left

  ld ix, (scroll_src_ptr)         ; IX = pointer to next 8-byte incoming column
  push ix                         ; Save pointer for collision_map pass
  call scroll_shift_bank2_pnt     ; Shift scroll_bank2_pnt & fill col 31 (IX += 8)
  ld (scroll_src_ptr), ix         ; Save pointer to following column
  pop ix                          ; Restore same 8-byte column for collision lookup
  call scroll_shift_bank2_col     ; Shift collision_map Bank 2 & fill col 31

  ld a, 1
  ld (scroll_dirty), a            ; Queue VBlank upload of scroll_bank2_pnt

  ld a, BOSS_HOOK_AFTER_SCROLL
  call call_boss_hook             ; Re-stamp active boss collision & queue redraw
  jp scroll_push_player           ; Keep spaceship from getting trapped inside scrolled tile


; ==============================================================================
; Routine:      draw_scroll_bank2
; Description:  Streams the 256-byte Bank 2 shadow Name Table (scroll_bank2_pnt)
;               to VRAM_PNT_BANK2 ($1A00) via one flat OTIR (~1.64 ms).
;               Call during VBlank only.
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_scroll_bank2:
  xor a
  ld (scroll_dirty), a            ; Clear dirty flag

  ld de, VRAM_PNT_BANK2           ; Destination: Bank 2 Name Table ($1A00)
  ld hl, scroll_bank2_pnt         ; Source: 256-byte shadow buffer ($C800)
  ld b, 0                         ; 0 = 256 bytes for OTIR
  ld c, VDP_DATA_PORT             ; VDP data port ($98)

  di                              ; Protect VDP address latch & OTIR burst
  call set_vram_write_address     ; Latch $1A00 in VRAM_PNT (preserves BC, DE, HL)
  otir                            ; Upload all 256 Bank 2 tiles
  ei                              ; Re-enable interrupts
  ret


; ==============================================================================
; Internal Helpers
; ==============================================================================

; If a newly scrolled Bank 2 solid tile now overlaps the spaceship, push the
; player left by 1 tile (8 px) in sync with the scroll. If pushed off the left
; screen edge (X < 8) or crushed against another solid tile, kill the player.
; Destroys: A, DE, HL
scroll_push_player:
  ld a, (sprite0_x)
  ld d, a                         ; D = current player X
  ld a, (sprite0_y)
  ld e, a                         ; E = current player SAT Y
  push de                         ; Preserve (D=X, E=SAT_Y) across check_sprite_collision
  call check_sprite_collision     ; Still clear after Bank 2 shifted left?
  pop de                          ; Restore (D=X, E=SAT_Y) (flags untouched)
  ret z                           ; Yes -> no overlap, nothing to do

  ; Push player left by 1 tile (8 px) along with the scrolling tile
  ld a, d
  cp 8                            ; Pushed off the left edge of the screen (X < 8)?
  jp c, kill_player               ; Crushed off-screen left -> player dies!
  sub 8                           ; Candidate X = X - 8
  ld d, a
  push de                         ; Preserve candidate (X - 8, Y)
  call check_sprite_collision     ; Is (X - 8, Y) clear?
  pop de                          ; Restore candidate (X - 8, Y) (flags untouched)
  jp nz, kill_player              ; Crushed against another solid tile -> player dies!
  ld a, d                         ; Commit X - 8 to both player sprite layers
  ld (sprite0_x), a
  ld (sprite1_x), a
  ret


; Shifts all 8 rows of scroll_bank2_pnt ($C800) left by 1 byte and writes the
; 8 incoming tile IDs from (IX..IX+7) into column 31. Advances IX by +8.
; Destroys: A, BC, DE, HL, IX
scroll_shift_bank2_pnt:
  ld de, scroll_bank2_pnt         ; Start at Bank 2 Row 0, Col 0 ($C800)
  ld a, SCROLL_BANK_ROWS          ; 8 rows
.scroll_pnt_row:
  push af                         ; Save remaining row count (IRQ-safe)
  ld h, d                         ; HL = DE + 1 (Col 1 of current row)
  ld l, e
  inc hl
  ld bc, SCREEN_COLS - 1          ; 31 bytes (Cols 1..31 -> Cols 0..30)
  ldir                            ; Leaves DE pointing at Col 31 of current row
  ld a, (ix + 0)                  ; Read incoming tile ID for this row
  inc ix                          ; Advance to next row's incoming tile ID
  ld (de), a                      ; Write incoming tile into Col 31
  inc de                          ; Advance DE to Col 0 of next row
  pop af                          ; Restore remaining row count
  dec a
  jr nz, .scroll_pnt_row
  ret

; Shifts all 8 rows of collision_map Bank 2 ($C400) left by 1 byte and fills
; column 31 by translating each incoming tile ID (IX..IX+7) via bank_flag_lut
; Bank 2 ($C700). Advances IX by +8.
; Destroys: A, BC, DE, HL, IX
scroll_shift_bank2_col:
  ld de, COLLISION_MAP_BANK2      ; Start at Bank 2 Row 0, Col 0 ($C400)
  ld a, SCROLL_BANK_ROWS          ; 8 rows
.scroll_col_row:
  push af                         ; Save remaining row count (IRQ-safe)
  ld h, d                         ; HL = DE + 1 (Col 1 of current row)
  ld l, e
  inc hl
  ld bc, SCREEN_COLS - 1          ; 31 bytes (Cols 1..31 -> Cols 0..30)
  ldir                            ; Leaves DE pointing at Col 31 of current row
  ld l, (ix + 0)                  ; L = incoming tile ID ($00..$FF)
  inc ix                          ; Advance to next row's incoming tile ID
  ld h, BANK2_FLAG_LUT_HI         ; HL = &bank_flag_lut[2][tile_id] ($C700 + tid)
  ld a, (hl)                      ; A = TILE_PASSABLE / TILE_SOLID / TILE_LETHAL
  ld (de), a                      ; Write collision flag into Col 31
  inc de                          ; Advance DE to Col 0 of next row
  pop af                          ; Restore remaining row count
  dec a
  jr nz, .scroll_col_row
  ret
