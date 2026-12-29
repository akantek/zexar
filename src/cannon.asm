; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Scroll-Aware Multi-Cannon Table Configuration (Bank 2: Rows 16..22) ---
CANNON_MAX:            equ 4        ; Max concurrent cannons in cannon_table
CANNON_REC_SIZE:       equ 6        ; Bytes per cannon record in cannon_table
CANNON_OFF_WORLD_COL:  equ 0        ; World tile column (0..255)
CANNON_OFF_ROW:        equ 1        ; Screen tile row in Bank 2 (16..22)
CANNON_OFF_DIR:        equ 2        ; 0..5 = aiming, 6 = exploding, 7 = dead
CANNON_OFF_HP:         equ 3        ; Remaining laser hits (3..0)
CANNON_OFF_TIMER:      equ 4        ; Flash stun (hp > 0) or explosion timer (hp == 0)
CANNON_OFF_DIRTY:      equ 5        ; 1 = needs 2x2 VRAM_PNT redraw in VBlank

CANNON_W:              equ 16       ; Width of 2x2 cannon in pixels
CANNON_H:              equ 16       ; Height of 2x2 cannon in pixels
BANK2_FIRST_ROW:       equ 16       ; First screen tile row owned by SCREEN 2 Bank 2
CANNON_DIR_RIGHT:      equ 0        ; cannon0_* (X >= cx, Y >= cy)
CANNON_DIR_LEFT:       equ 1        ; cannon1_* (X <  cx, Y >= cy)
CANNON_DIR_UP_RIGHT:   equ 2        ; cannon2_* (X >  cx+10, Y < cy)
CANNON_DIR_UP_LEFT:    equ 3        ; cannon3_* (X <  cx-10, Y < cy)
CANNON_DIR_VERT_RIGHT: equ 4        ; cannon4_* (cx <= X <= cx+10, Y < cy)
CANNON_DIR_VERT_LEFT:  equ 5        ; cannon5_* (cx-10 <= X < cx, Y < cy)
CANNON_DIR_EXPLODING:  equ 6        ; cannon_explosion_* ($1C..$1F)
CANNON_DIR_DEAD:       equ 7        ; empty tiles ($00) after explosion finishes
CANNON_DIR_LEFT_BIT:   equ 0        ; Bit 0: 0 = right, 1 = left
CANNON_DIR_UP_BIT:     equ 1        ; Bit 1: 0 = not 45 deg, 1 = 45 deg up
CANNON_DIR_VERT_BIT:   equ 2        ; Bit 2: 0 = not 90 deg, 1 = 90 deg up
CANNON_VERT_HALF_BAND: equ 10       ; Horizontal band: |player_x - cx| <= 10

; --- Cannon Projectile Spawn Configuration (Relative Offsets from Cannon (cx, cy)) ---
CANNON_SHOT_SLOT:         equ 0     ; Dedicated slot in enemy_shot_active (max 1 visible)
CANNON_DIAG_SHOT_DX_LEFT:  equ 3    ; cannon3_up_left barrel tip X offset
CANNON_DIAG_SHOT_DX_RIGHT: equ 11   ; cannon2_up_right barrel tip X offset
CANNON_DIAG_SHOT_DY:       equ 2    ; 45 deg barrel tip Y offset
CANNON_DIAG_AIM_TOL:       equ 12   ; |dx - dy| <= 12 px firing corridor
CANNON_SHOT_COLOR:         equ RED  ; Projectile color (RED)

; --- Shared Bank 2 Cannon Color Table & Combat Timing ---
CANNON_FIRST_TILE:     equ $04      ; First cannon tile ID in Bank 2 ($04..$1B)
CANNON_NUM_TILES:      equ 24       ; 6 orientations x 4 tiles each
CANNON_CT_VRAM:        equ VRAM_CT_BANK2 + CANNON_FIRST_TILE * 8 ; Bank 2 CT base ($3020)
CANNON_FLASH_FRAMES:   equ 10       ; Flash / stun duration (~0.17s at 60 Hz)
CANNON_START_HP:       equ 3        ; Laser hits required to destroy a cannon
CANNON_EXPLODE_FRAMES: equ 20       ; Frames to display cannon_explosion tiles


; ==============================================================================
; Routine:      reset_cannon_state
; Description:  Populates cannon_table from stage1_screen_cannons (auto-detected
;               in screenmaps.asm): every cannon starts facing left (cannon1),
;               HP = 3, timer = 0, dirty = 0, and shared flash flags cleared.
; Destroys:     A, B, DE, HL, IX
; ==============================================================================
reset_cannon_state:
  xor a
  ld (cannon_dirty), a            ; Screenmap already starts with cannon1 (left)
  ld (cannon_flash_active), a     ; Normal cannon palette active
  ld (cannon_flash_dirty), a      ; Normal palette already loaded by draw_screen_map

  ld a, stage1_screen_cannon_count
  ld (cannon_count), a            ; Store number of cannons in this stage
  or a
  ret z                           ; 0 cannons -> done

  ld b, a                         ; B = remaining cannons to initialize
  ld hl, stage1_screen_cannons    ; Source: (world_col, screen_row) pairs in ROM
  ld ix, cannon_table             ; Destination: 6-byte records in RAM
  ld de, CANNON_REC_SIZE
.reset_cannon_loop:
  ld a, (hl)                      ; World tile column
  inc hl
  ld (ix + CANNON_OFF_WORLD_COL), a
  ld a, (hl)                      ; Screen tile row (16..22)
  inc hl
  ld (ix + CANNON_OFF_ROW), a
  ld (ix + CANNON_OFF_DIR), CANNON_DIR_LEFT
  ld (ix + CANNON_OFF_HP), CANNON_START_HP
  ld (ix + CANNON_OFF_TIMER), 0
  ld (ix + CANNON_OFF_DIRTY), 0
  add ix, de                      ; Advance to next cannon record
  djnz .reset_cannon_loop
  ret


; ==============================================================================
; Routine:      hit_cannon
; Description:  Triggered when a player laser at (D=X, E=SAT_Y) hits a
;               TILE_LETHAL tile. Searches visible live cannons in cannon_table
;               for one whose 16x16 screen box overlaps the laser (ignoring
;               other lethal tiles such as boss_laser). On hits 1-2, stuns and
;               flashes for 10 frames; on hit 3 (hp == 0), clears its 2x2
;               collision_map cells, stamps cannon_explosion into shadow RAM
;               and VBlank queue for 20 frames, plays FX, and awards +10 pts.
; Inputs:       D = Laser X, E = Laser SAT Y
; Destroys:     A, HL (BC, DE, IX preserved)
; ==============================================================================
hit_cannon:
  push bc                         ; Preserve caller's BC (move_player_lasers loop)
  push de                         ; Preserve caller's DE (laser X/Y)
  push ix                         ; Preserve IX

  ld a, (cannon_count)
  or a
  jr z, .hit_cannon_done
  ld b, a                         ; B = remaining cannons
  ld ix, cannon_table

.hit_cannon_loop:
  ; Skip off-screen, destroyed (hp == 0), or currently flashed (timer > 0) cannons
  call .get_cannon_screen_col     ; A = screen_col (0..30), NC if visible
  jr c, .hit_cannon_next
  ld c, a                         ; Save screen_col (0..30) in C
  ld a, (ix + CANNON_OFF_HP)
  or a
  jr z, .hit_cannon_next          ; Already destroyed
  ld a, (ix + CANNON_OFF_TIMER)
  or a
  jr nz, .hit_cannon_next         ; Currently flashed / invulnerable

  ; --- Horizontal Overlap Test: laser [D..D+3] vs cannon [cx..cx+15] ---
  ld a, c                         ; cx = screen_col * 8 (0..240)
  add a, a
  add a, a
  add a, a
  ld h, a                         ; H = cx
  ld a, d                         ; A = laser X
  sub h                           ; A = laser_x - cx (C set if laser_x < cx)
  jr c, .hit_cannon_lx_left
  cp CANNON_W                     ; laser_x >= cx: hit iff (laser_x - cx) < 16
  jr nc, .hit_cannon_next
  jr .hit_cannon_check_y
.hit_cannon_lx_left:
  neg                             ; A = cx - laser_x
  cp LASER_HIT_W                  ; laser_x < cx: hit iff (cx - laser_x) < 4
  jr nc, .hit_cannon_next

.hit_cannon_check_y:
  ; --- Vertical Overlap Test: laser [E+1..E+2] vs cannon [cy..cy+15] ---
  ld a, (ix + CANNON_OFF_ROW)     ; cy = row * 8 (128..176)
  add a, a
  add a, a
  add a, a
  sub LASER_HIT_H - 1             ; cy - 1 (always >= 127, no underflow)
  ld h, a                         ; H = cy - 1
  ld a, e
  inc a                           ; Laser screen Y
  sub h                           ; Shift [cy-1 .. cy+15] to [0..16]
  cp CANNON_H + (LASER_HIT_H - 1) ; Within vertical cannon span?
  jr c, .hit_cannon_matched       ; Yes -> apply hit to this cannon!

.hit_cannon_next:
  push de
  ld de, CANNON_REC_SIZE
  add ix, de
  pop de
  djnz .hit_cannon_loop
  jr .hit_cannon_done

.hit_cannon_matched:
  dec (ix + CANNON_OFF_HP)        ; Decrement HP (3 -> 2 -> 1 -> 0)
  jr z, .hit_cannon_explode       ; 3rd hit -> explode cannon!

  ld (ix + CANNON_OFF_TIMER), CANNON_FLASH_FRAMES ; Stun/flash for 10 frames
  ld a, 1
  ld (cannon_flash_active), a     ; Enable white flash palette
  ld (cannon_flash_dirty), a      ; Queue Bank 2 Color Table upload in VBlank
  jr .hit_cannon_done

.hit_cannon_explode:
  ld a, c                         ; A = screen_col (0..30)
  call .clear_cannon_collision    ; Clear 2x2 collision_map cells to TILE_PASSABLE
  ld (ix + CANNON_OFF_TIMER), CANNON_EXPLODE_FRAMES ; Show explosion for 20 frames
  ld (ix + CANNON_OFF_DIR), CANNON_DIR_EXPLODING    ; Select explosion tiles ($1C..$1F)
  ld a, c                         ; A = screen_col (0..30)
  call .stamp_cannon_to_shadow    ; Write explosion tiles to scroll_bank2_pnt & queue VBlank
  call cannon_explosion_fx        ; Play non-blocking "Dry Thump" FX
  ld a, SCORE_ENEMY_POINTS        ; Award +10 points (packed BCD)
  call add_score                  ; Update score & hiscore

.hit_cannon_done:
  pop ix
  pop de
  pop bc
  ret


; ==============================================================================
; Routine:      update_cannon
; Description:  Updates every cannon in cannon_table each frame:
;                 - Off-screen cannons still finish any active flash countdown.
;                 - Destroyed visible cannons count down explosion (20 frames)
;                   and erase to empty ($00) in both shadow RAM and VRAM.
;                 - Alive visible cannons track the player (6 orientations),
;                   tick flash stun, or fire a RED cannon_shoot (slot 0).
;               Also reconciles shared cannon_flash_active / cannon_flash_dirty.
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
update_cannon:
  ld a, (cannon_count)
  or a
  ret z

  ld b, a                         ; B = remaining cannons
  ld c, 0                         ; C = 1 if any cannon remains flashing
  ld ix, cannon_table

.update_cannon_loop:
  push bc                         ; Save loop counter (B) and any_flashing (C)

  call .get_cannon_screen_col     ; A = screen_col (0..30), NC if fully visible
  jr nc, .update_cannon_visible

  ; Off-screen: only tick down any leftover flash timer so palette restores
  ld a, (ix + CANNON_OFF_HP)
  or a
  jp z, .update_cannon_next
  ld a, (ix + CANNON_OFF_TIMER)
  or a
  jp z, .update_cannon_next
  dec (ix + CANNON_OFF_TIMER)
  jp z, .update_cannon_next
  pop bc
  ld c, 1                         ; Still flashing
  push bc
  jp .update_cannon_next

.update_cannon_visible:
  ld d, a                         ; D = screen_col (0..30)
  ld a, (ix + CANNON_OFF_HP)      ; Has this cannon been destroyed?
  or a
  jr nz, .update_cannon_alive

  ; --- Destroyed: count down 20-frame explosion, then erase to empty ($00) ---
  ld a, (ix + CANNON_OFF_TIMER)
  or a
  jp z, .update_cannon_next       ; Already vanished
  dec (ix + CANNON_OFF_TIMER)
  jp nz, .update_cannon_next      ; Keep showing explosion tiles
  ld (ix + CANNON_OFF_DIR), CANNON_DIR_DEAD
  ld a, d                         ; A = screen_col
  call .stamp_cannon_to_shadow    ; Clear 2x2 tiles in shadow RAM & queue VBlank
  jp .update_cannon_next

.update_cannon_alive:
  push de                         ; Preserve D = screen_col
  ld a, d
  call update_cannon_facing       ; Track player & stamp new tiles if changed
  pop de                          ; Restore D = screen_col

  ; --- Check Flash Stun Countdown ---
  ld a, (ix + CANNON_OFF_TIMER)
  or a
  jr z, .update_cannon_try_fire   ; Not flashed -> check firing rules
  dec (ix + CANNON_OFF_TIMER)     ; Tick flash countdown (10 -> 0)
  jp z, .update_cannon_next       ; Just finished flashing -> restores palette below
  pop bc
  ld c, 1                         ; Still flashing -> keep flash palette active
  push bc
  jp .update_cannon_next

.update_cannon_try_fire:
  ld a, (player_alive)            ; Do not fire after player is dead
  or a
  jr z, .update_cannon_next
  ld a, (enemy_shot_active + CANNON_SHOT_SLOT) ; Max 1 cannon shot on screen
  or a
  jr nz, .update_cannon_next

  ; Compute cannon pixel origin (H = cx = screen_col * 8, L = cy = row * 8)
  ld a, d
  add a, a
  add a, a
  add a, a
  ld h, a                         ; H = cx (0..240)
  ld a, (ix + CANNON_OFF_ROW)
  add a, a
  add a, a
  add a, a
  ld l, a                         ; L = cy (128..176)

  ld a, (ix + CANNON_OFF_DIR)
  bit CANNON_DIR_VERT_BIT, a      ; 90 deg vertical (cannon4/5)?
  jr nz, .cannon_fire             ; Yes -> player already in band above -> fire!
  bit CANNON_DIR_UP_BIT, a        ; 45 deg elevated (cannon2/3)?
  jr nz, .cannon_check_diag
  push hl                         ; Save (H=cx, L=cy)
  ld a, l                         ; A = cy
  call is_cannon_horiz_aligned    ; Horizontal: player Y overlaps [cy..cy+15]?
  pop hl
  jr nz, .update_cannon_next
  jr .cannon_fire

.cannon_check_diag:
  push hl                         ; Save (H=cx, L=cy)
  call is_cannon_diag_aligned     ; 45 deg line-of-sight check (inputs: H=cx, L=cy)
  pop hl
  jr nz, .update_cannon_next

.cannon_fire:
  ; Look up (dir, signed dx, dy_sat) from cannon_shot_specs[dir] & add to (H=cx, L=cy)
  push hl                         ; Save (H=cx, L=cy)
  ld a, (ix + CANNON_OFF_DIR)     ; Index 0..5
  ld e, a
  add a, a                        ; * 2
  add a, e                        ; * 3
  ld e, a
  ld d, 0
  ld hl, cannon_shot_specs
  add hl, de
  ld b, (hl)                      ; B = ENEMY_SHOT_DIR_*
  inc hl
  ld d, (hl)                      ; D = signed dx offset (-2..+16)
  inc hl
  ld e, (hl)                      ; E = dy_sat offset (+1..+5)
  pop hl                          ; Restore H = cx, L = cy

  ; Spawn X = cx + dx (clamp negative left muzzle at screen_col == 0 to 0)
  ld a, d
  bit 7, a                        ; Negative dx (-2)?
  jr nz, .cannon_fire_neg_dx
  add a, h                        ; cx + dx (max 240 + 16 = 256 -> clamp to right edge)
  jr nc, .cannon_fire_x_ok
  ld a, SCREEN_WIDTH - 1          ; Clamp to rightmost screen pixel (255)
  jr .cannon_fire_x_ok
.cannon_fire_neg_dx:
  add a, h                        ; cx + (-2): C clear iff cx < 2 (underflow)
  jr c, .cannon_fire_x_ok
  xor a                           ; Clamp to X = 0
.cannon_fire_x_ok:
  ld d, a                         ; D = muzzle X
  ld a, l                         ; A = cy
  add a, e                        ; E = muzzle SAT Y (cy + dy - 1)
  ld e, a
  ld c, CANNON_SHOT_COLOR         ; RED
  ld a, CANNON_SHOT_SLOT          ; Dedicated cannon shot slot (0)
  call spawn_enemy_shot           ; Spawn projectile via enemy_shot.asm
  call cannon_shoot_fx            ; Trigger non-blocking cannon shoot FX

.update_cannon_next:
  pop bc                          ; Restore loop counter (B) and any_flashing (C)
  ld de, CANNON_REC_SIZE
  add ix, de                      ; Next cannon record
  dec b
  jp nz, .update_cannon_loop

  ; Reconcile shared Bank 2 flash palette state with any_flashing (C)
  ld a, (cannon_flash_active)
  cp c
  ret z                           ; Palette state unchanged
  ld a, c
  ld (cannon_flash_active), a
  ld a, 1
  ld (cannon_flash_dirty), a      ; Queue Bank 2 Color Table swap in VBlank
  ret


; ==============================================================================
; Routine:      update_cannon_facing
; Description:  Selects the 6-state cannon orientation (0..5) for cannon IX at
;               screen_col A based on player (sprite0_x, sprite0_y). When the
;               orientation changes, updates OFF_DIR, stamps the new 2x2 tiles
;               into scroll_bank2_pnt, and queues VBlank redraw.
; Inputs:       A = screen_col (0..30), IX = cannon record
; Destroys:     A, B, C, DE, HL
; ==============================================================================
update_cannon_facing:
  ld d, a                         ; Save screen_col in D
  add a, a                        ; cx = screen_col * 8 (0..240)
  add a, a
  add a, a
  ld e, a                         ; E = cx

  ld b, CANNON_DIR_RIGHT          ; Default: right (bit 0 = 0), horizontal
  ld a, (sprite0_x)               ; Load player screen X
  ld c, a                         ; Save player X in C
  cp e                            ; Player X < cx?
  jr nc, .cannon_facing_check_y   ; X >= cx -> keep right
  set CANNON_DIR_LEFT_BIT, b      ; X < cx -> left (bit 0 = 1)

.cannon_facing_check_y:
  ld a, (ix + CANNON_OFF_ROW)     ; cy = row * 8 (128..176)
  add a, a
  add a, a
  add a, a
  ld h, a                         ; H = cy
  ld a, (sprite0_y)               ; Load player SAT Y
  inc a                           ; Convert to screen Y (0..191)
  cp h                            ; Player Y < cy?
  jr nc, .cannon_facing_commit    ; Y >= cy -> keep horizontal (cannon0/1)

  ; Player is above cannon: cannon4/5 iff |player_x - cx| <= CANNON_VERT_HALF_BAND (10)
  ld a, c                         ; A = player X
  sub e                           ; A = player_x - cx
  jr nc, .cannon_facing_band_abs
  neg                             ; A = cx - player_x
.cannon_facing_band_abs:
  cp CANNON_VERT_HALF_BAND + 1    ; C set iff |player_x - cx| <= 10
  jr c, .cannon_facing_vert
  set CANNON_DIR_UP_BIT, b        ; Outside band -> 45 deg up (cannon2/3)
  jr .cannon_facing_commit
.cannon_facing_vert:
  set CANNON_DIR_VERT_BIT, b      ; Inside band -> 90 deg up (cannon4/5)

.cannon_facing_commit:
  ld a, (ix + CANNON_OFF_DIR)     ; Compare with current orientation
  cp b
  ret z                           ; Unchanged -> nothing to update
  ld (ix + CANNON_OFF_DIR), b     ; Store new orientation
  ld a, d                         ; A = screen_col (0..30)
  jp .stamp_cannon_to_shadow      ; Stamp into scroll_bank2_pnt & queue VBlank


; ==============================================================================
; Routine:      is_cannon_horiz_aligned
; Description:  Tests whether the player's vertical hitbox overlaps [A..A+15].
; Inputs:       A = Cannon top screen Y (cy)
; Outputs:      Z flag = Set (Z) if aligned, Clear (NZ) otherwise
; Destroys:     A, B, C, DE
; ==============================================================================
is_cannon_horiz_aligned:
  ld b, a                         ; Save cy in B
  call get_player_hitbox          ; D = px, E = hitbox top screen Y, C = height (16 or 7)
  ld a, e                         ; A = player hitbox top screen Y
  sub b                           ; A = py - cy (C set if py < cy)
  jr c, .horiz_player_above       ; Player above cannon -> test (cy - py) < player_h
  cp CANNON_H                     ; py >= cy: overlap iff (py - cy) < 16
  jr nc, .horiz_not_aligned
  xor a                           ; Aligned -> set Z
  ret

.horiz_player_above:
  neg                             ; A = cy - py
  cp c                            ; Overlap iff (cy - py) < player_h
  jr nc, .horiz_not_aligned
  xor a                           ; Aligned -> set Z
  ret

.horiz_not_aligned:
  or 1                            ; Force NZ
  ret


; ==============================================================================
; Routine:      is_cannon_diag_aligned
; Description:  Tests whether the player's hitbox center lies within
;               CANNON_DIAG_AIM_TOL (12 px) of the 45-degree upward ray leaving
;               cannon IX's elevated barrel at (H=cx, L=cy).
; Inputs:       H = Cannon screen X (cx), L = Cannon screen Y (cy), IX = cannon
; Outputs:      Z flag = Set (Z) if aligned, Clear (NZ) if outside corridor
; Destroys:     A, B, C, DE, HL
; ==============================================================================
is_cannon_diag_aligned:
  push hl                         ; Save (H=cx, L=cy)
  call get_player_hitbox          ; D = px, E = hitbox top screen Y, C = height
  pop hl                          ; Restore (H=cx, L=cy)

  ; Player hitbox center: player_cy = E + (C / 2)
  ld a, c
  srl a
  add a, e
  ld b, a                         ; B = player_cy

  ; dy = (cy + CANNON_DIAG_SHOT_DY) - player_cy (must be > 0)
  ld a, l
  add a, CANNON_DIAG_SHOT_DY      ; Barrel tip Y = cy + 2
  sub b                           ; A = dy
  jr c, .diag_not_aligned
  jr z, .diag_not_aligned
  ld b, a                         ; B = dy (> 0)

  ; player_cx = D + (PLAYER_HIT_W / 2)
  ld a, d
  add a, PLAYER_HIT_W / 2
  ld d, a                         ; D = player_cx

  ; dx on the barrel's side (left: (cx+3) - player_cx, right: player_cx - (cx+11))
  ld a, (ix + CANNON_OFF_DIR)
  bit CANNON_DIR_LEFT_BIT, a      ; cannon3 (up-left)?
  jr nz, .diag_dx_left
  ld a, h                         ; cannon2 (up-right): muzzle_x = cx + 11
  add a, CANNON_DIAG_SHOT_DX_RIGHT
  ld c, a                         ; C = muzzle_x
  ld a, d                         ; A = player_cx
  sub c                           ; dx = player_cx - muzzle_x
  jr c, .diag_not_aligned
  jr .diag_compare

.diag_dx_left:
  ld a, h                         ; cannon3 (up-left): muzzle_x = cx + 3
  add a, CANNON_DIAG_SHOT_DX_LEFT
  sub d                           ; dx = muzzle_x - player_cx
  jr c, .diag_not_aligned

.diag_compare:
  sub b                           ; A = dx - dy
  jr nc, .diag_check_tol
  neg                             ; A = |dx - dy|
.diag_check_tol:
  cp CANNON_DIAG_AIM_TOL + 1      ; C set iff |dx - dy| <= 12
  jr nc, .diag_not_aligned
  xor a                           ; Aligned -> set Z
  ret

.diag_not_aligned:
  or 1                            ; Not aligned -> force NZ
  ret


; ==============================================================================
; Routine:      draw_cannon
; Description:  Writes every dirty visible cannon's 2x2 tiles from
;               cannon_tile_tables to VRAM_PNT during VBlank.
;               Call during VBlank only.
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
draw_cannon:
  xor a
  ld (cannon_dirty), a            ; Clear global dirty flag

  ld a, (cannon_count)
  or a
  ret z

  ld b, a                         ; B = remaining cannons
  ld ix, cannon_table

.draw_cannon_loop:
  ld a, (ix + CANNON_OFF_DIRTY)
  or a
  jr z, .draw_cannon_next
  ld (ix + CANNON_OFF_DIRTY), 0   ; Clear per-cannon dirty flag

  call .get_cannon_screen_col     ; A = screen_col (0..30), NC if visible
  jr c, .draw_cannon_next         ; Scrolled off-screen -> skip VRAM write

  push bc                         ; Save loop counter B
  call .calc_cannon_bank2_off     ; A = Bank 2 offset (0..222)
  ld e, a
  ld d, VRAM_PNT_BANK2 >> 8       ; DE = VRAM_PNT address of top-left tile ($1A00 + off)

  ; Point HL to 4-byte 2x2 tile table for (ix + CANNON_OFF_DIR)
  ld a, (ix + CANNON_OFF_DIR)
  add a, a                        ; * 2
  add a, a                        ; * 4
  ld l, a
  ld h, 0
  ld bc, cannon_tile_tables
  add hl, bc

  di                              ; Protect VDP address latch during VBlank
  call set_vram_write_address     ; Latch top row (preserves DE, HL)
  ld c, VDP_DATA_PORT
  outi                            ; Write top-left tile
  outi                            ; Write top-right tile
  ld a, e
  add a, SCREEN_COLS              ; Bottom row offset (+32, never carries out of Bank 2)
  ld e, a
  call set_vram_write_address     ; Latch bottom row (preserves HL, C)
  outi                            ; Write bottom-left tile
  outi                            ; Write bottom-right tile
  ei                              ; Re-enable interrupts
  pop bc                          ; Restore loop counter B

.draw_cannon_next:
  ld de, CANNON_REC_SIZE
  add ix, de
  djnz .draw_cannon_loop
  ret


; ==============================================================================
; Routine:      draw_cannon_color
; Description:  Uploads either cannon_tile_color (when cannon_flash_active == 0)
;               or cannon_flash_tile_color (when cannon_flash_active == 1) to
;               all 24 cannon tiles ($04..$1B) in Bank 2's Color Table ($3020).
;               Call during VBlank only.
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_cannon_color:
  xor a
  ld (cannon_flash_dirty), a      ; Clear dirty flag

  ld a, (cannon_flash_active)     ; 0 = normal palette, 1 = flash palette
  or a
  ld hl, stage1_screen_cannon_tile_color
  jr z, .draw_cannon_color_vram   ; Normal -> restore normal colors
  ld hl, stage1_screen_cannon_flash_tile_color ; Flashed -> use flash palette

.draw_cannon_color_vram:
  ex de, hl                       ; Save 8-byte palette pointer in DE
  push de
  ld de, CANNON_CT_VRAM           ; Destination: Bank 2 CT for tiles $04..$1B
  di                              ; Protect VDP address latch during VBlank
  call set_vram_write_address     ; Latch VRAM write address
  pop de                          ; Restore 8-byte palette pointer in DE

  ld a, CANNON_NUM_TILES          ; 24 contiguous cannon tiles ($04..$1B)
  ld c, VDP_DATA_PORT             ; VDP data port for OTIR
.draw_cannon_color_tile:
  ld h, d                         ; HL = start of 8-byte palette
  ld l, e
  ld b, 8                         ; 8 color rows per tile
  otir                            ; Write 8 color bytes
  dec a                           ; Next tile
  jr nz, .draw_cannon_color_tile  ; Repeat for all 24 tiles
  ei                              ; Re-enable interrupts
  ret                             ; Return to caller


; ==============================================================================
; Internal Helpers
; ==============================================================================

; Computes current screen column = world_col - scroll_col for cannon IX.
; Outputs:  A = screen_col (0..30) and Carry CLEAR (NC) if fully on screen;
;           Carry SET (C) if off-screen (< 0 or >= 31).
; Destroys: A (preserves BC, DE, HL, IX)
.get_cannon_screen_col:
  ld a, (ix + CANNON_OFF_WORLD_COL)
  push hl
  ld hl, scroll_col
  sub (hl)                        ; A = world_col - scroll_col (C set if < 0)
  pop hl
  ret c                           ; Scrolled past left edge -> off-screen (C)
  cp SCREEN_COLS - 1              ; C set iff screen_col <= 30 (both cols visible)
  ccf                             ; NC = visible (0..30), C = off-screen (>= 31)
  ret

; Computes Bank 2 byte offset (0..222) for (screen_col = A, row = OFF_ROW).
; Works identically as low byte for scroll_bank2_pnt ($C800),
; COLLISION_MAP_BANK2 ($C400), and VRAM_PNT_BANK2 ($1A00).
; Inputs:   A = screen_col (0..30), IX = cannon
; Outputs:  A = ((row - 16) * 32) + screen_col
; Destroys: A, B (preserves C, DE, HL, IX)
.calc_cannon_bank2_off:
  ld b, a                         ; B = screen_col (0..30)
  ld a, (ix + CANNON_OFF_ROW)     ; A = screen row (16..22)
  sub BANK2_FIRST_ROW             ; Bank 2 local row (0..6)
  rrca                            ; * 32 (bits 0..2 rotated into bits 5..7)
  rrca
  rrca
  add a, b                        ; Add screen_col
  ret

; Writes cannon IX's 2x2 tiles (for OFF_DIR) into scroll_bank2_pnt ($C800) at
; screen_col A, and sets OFF_DIRTY = 1 and cannon_dirty = 1 for VBlank VRAM sync.
; Inputs:   A = screen_col (0..30), IX = cannon
; Destroys: A, B, DE, HL (preserves C, IX)
.stamp_cannon_to_shadow:
  call .calc_cannon_bank2_off     ; A = Bank 2 byte offset (0..222)
  ld e, a
  ld d, scroll_bank2_pnt >> 8     ; DE = &scroll_bank2_pnt[row][col] ($C800 + off)

  ld a, (ix + CANNON_OFF_DIR)
  add a, a                        ; * 2
  add a, a                        ; * 4
  ld hl, cannon_tile_tables
  add a, l
  ld l, a
  jr nc, .stamp_shadow_nc
  inc h
.stamp_shadow_nc:
  ld a, (hl)                      ; Top-left tile
  ld (de), a
  inc hl
  inc de
  ld a, (hl)                      ; Top-right tile
  ld (de), a
  inc hl
  ld a, e
  add a, SCREEN_COLS - 1          ; Advance DE to bottom-left (+31 from top-right)
  ld e, a
  ld a, (hl)                      ; Bottom-left tile
  ld (de), a
  inc hl
  inc de
  ld a, (hl)                      ; Bottom-right tile
  ld (de), a

  ld a, 1
  ld (ix + CANNON_OFF_DIRTY), a   ; Queue 2x2 VRAM_PNT write for this cannon
  ld (cannon_dirty), a            ; Signal stage1 VBlank to call draw_cannon
  ret

; Clears cannon IX's 2x2 collision_map cells in Bank 2 ($C400) to TILE_PASSABLE.
; Inputs:   A = screen_col (0..30), IX = cannon
; Destroys: A, B, HL (preserves C, DE, IX)
.clear_cannon_collision:
  call .calc_cannon_bank2_off     ; A = Bank 2 byte offset (0..222)
  ld l, a
  ld h, COLLISION_MAP_BANK2 >> 8  ; HL = &collision_map[row][col] ($C400 + off)
  xor a                           ; TILE_PASSABLE ($00)
  ld (hl), a                      ; Top-left
  inc l
  ld (hl), a                      ; Top-right
  ld a, l
  add a, SCREEN_COLS - 1          ; Bottom-left (+31 from top-right)
  ld l, a
  xor a
  ld (hl), a                      ; Bottom-left
  inc l
  ld (hl), a                      ; Bottom-right
  ret


; Projectile spawn specs indexed by cannon_dir (0..5): (direction, signed dx, dy_sat)
cannon_shot_specs:
  defb ENEMY_SHOT_DIR_RIGHT,    16, 6 - SPRITE_Y_BIAS ; 0: cannon0 (right)
  defb ENEMY_SHOT_DIR_LEFT,     -2, 6 - SPRITE_Y_BIAS ; 1: cannon1 (left)
  defb ENEMY_SHOT_DIR_UP_RIGHT, 11, 2 - SPRITE_Y_BIAS ; 2: cannon2 (45 deg up-right)
  defb ENEMY_SHOT_DIR_UP_LEFT,   3, 2 - SPRITE_Y_BIAS ; 3: cannon3 (45 deg up-left)
  defb ENEMY_SHOT_DIR_UP,       10, 2 - SPRITE_Y_BIAS ; 4: cannon4 (90 deg up-right)
  defb ENEMY_SHOT_DIR_UP,        4, 2 - SPRITE_Y_BIAS ; 5: cannon5 (90 deg up-left)

; Bank 2 2x2 tile-ID tables indexed by cannon_dir (0..7: UL, UR, DL, DR)
cannon_tile_tables:
  defb $04, $05, $06, $07         ; 0: cannon0 (right, horizontal)
  defb $08, $09, $0A, $0B         ; 1: cannon1 (left, horizontal)
  defb $0C, $0D, $0E, $0F         ; 2: cannon2 (up-right, 45 deg up)
  defb $10, $11, $12, $13         ; 3: cannon3 (up-left, 45 deg up)
  defb $14, $15, $16, $17         ; 4: cannon4 (vert-right, 90 deg up)
  defb $18, $19, $1A, $1B         ; 5: cannon5 (vert-left, 90 deg up)
  defb $1C, $1D, $1E, $1F         ; 6: cannon_explosion
  defb $00, $00, $00, $00         ; 7: cannon_dead (empty background tiles)
