; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Non-Mobile Ground Cannon Configuration (Bank 2: Rows 17-18, Cols 15-16) ---
CANNON_ROW:            equ 17       ; Top tile row of 2x2 cannon (Bank 2 row 1)
CANNON_COL:            equ 15       ; Left tile column of 2x2 cannon
CANNON_X:              equ CANNON_COL * 8 ; Screen X of cannon (120)
CANNON_Y:              equ CANNON_ROW * 8 ; Top screen Y of 2x2 cannon (136)
CANNON_H:              equ 16       ; Height of 2x2 cannon (136..151)
CANNON_VRAM1:          equ VRAM_PNT + CANNON_ROW * SCREEN_COLS + CANNON_COL
CANNON_VRAM2:          equ CANNON_VRAM1 + SCREEN_COLS
CANNON_DIR_RIGHT:      equ 0        ; cannon0_* (X >= CANNON_X, Y >= CANNON_Y)
CANNON_DIR_LEFT:       equ 1        ; cannon1_* (X <  CANNON_X, Y >= CANNON_Y)
CANNON_DIR_UP_RIGHT:   equ 2        ; cannon2_* (X >  CANNON_X+10, Y < CANNON_Y)
CANNON_DIR_UP_LEFT:    equ 3        ; cannon3_* (X <  CANNON_X-10, Y < CANNON_Y)
CANNON_DIR_VERT_RIGHT: equ 4        ; cannon4_* (CANNON_X <= X <= CANNON_X+10, Y < CANNON_Y)
CANNON_DIR_VERT_LEFT:  equ 5        ; cannon5_* (CANNON_X-10 <= X < CANNON_X, Y < CANNON_Y)
CANNON_DIR_LEFT_BIT:   equ 0        ; Bit 0: 0 = right, 1 = left
CANNON_DIR_UP_BIT:     equ 1        ; Bit 1: 0 = not 45 deg, 1 = 45 deg up
CANNON_DIR_VERT_BIT:   equ 2        ; Bit 2: 0 = not 90 deg, 1 = 90 deg up
CANNON_VERT_HALF_BAND: equ 10       ; Horizontal band: CANNON_X - 10 .. CANNON_X + 10

; --- Cannon Projectile Spawn Configuration (Uses enemy_shot.asm Slot 0) ---
CANNON_SHOT_SLOT:         equ 0            ; Dedicated slot in enemy_shot_active (max 1 visible)
CANNON_SHOT_Y:            equ CANNON_Y + 6 ; Level barrel Y (142..143)
CANNON_SHOT_X_LEFT:       equ CANNON_X - 2 ; Left level muzzle spawn X (118)
CANNON_SHOT_X_RIGHT:      equ CANNON_X + 16 ; Right level muzzle spawn X (136)
CANNON_DIAG_SHOT_Y:       equ CANNON_Y + 2 ; 45 deg barrel tip Y (138)
CANNON_DIAG_SHOT_X_LEFT:  equ CANNON_X + 3 ; cannon3_up_left barrel tip X (123)
CANNON_DIAG_SHOT_X_RIGHT: equ CANNON_X + 11 ; cannon2_up_right barrel tip X (131)
CANNON_VERT_SHOT_Y:       equ CANNON_Y + 2 ; 90 deg barrel tip Y (138)
CANNON_VERT_SHOT_X_LEFT:  equ CANNON_X + 4 ; cannon5_up_left barrel tip X (124)
CANNON_VERT_SHOT_X_RIGHT: equ CANNON_X + 10 ; cannon4_up_right barrel tip X (130)
CANNON_DIAG_AIM_TOL:      equ 12           ; |dx - dy| <= 12 px firing corridor
CANNON_SHOT_COLOR:        equ RED          ; Projectile color (RED)
CANNON_FIRST_TILE:        equ $04          ; First cannon tile ID in Bank 2 ($04..$1B)
CANNON_NUM_TILES:         equ 24           ; 6 orientations x 4 tiles each
CANNON_CT_VRAM:           equ VRAM_CT_BANK2 + CANNON_FIRST_TILE * 8 ; Bank 2 CT base ($3020)
CANNON_FLASH_FRAMES:      equ 10           ; Flash / stun duration (~0.17s at 60 Hz)


; ==============================================================================
; Routine:      reset_cannon_state
; Description:  Initializes cannon tracking and flash state for stage start
;               (facing left, live/able to shoot, no VBlank redraw pending).
; Outputs:      cannon_dir = CANNON_DIR_LEFT, cannon_live = 1,
;               cannon_dirty = 0, cannon_flash_timer = 0, cannon_flash_dirty = 0
; Destroys:     A
; ==============================================================================
reset_cannon_state:
  xor a                           ; A = 0
  ld (cannon_dirty), a            ; Screenmap already starts with cannon1 (left)
  ld (cannon_flash_timer), a      ; No flash active
  ld (cannon_flash_dirty), a      ; Normal palette already loaded by draw_screen_map
  ld a, CANNON_DIR_LEFT           ; Player starts at X=20 < 120 -> facing left
  ld (cannon_dir), a              ; Store initial cannon direction
  ld a, 1                         ; A = 1 (live)
  ld (cannon_live), a             ; Cannon starts live and able to shoot
  ret                             ; Return to caller


; ==============================================================================
; Routine:      hit_cannon
; Description:  Triggered when a player laser hits a TILE_LETHAL cannon tile.
;               If the cannon is currently live, switches cannon_live = 0 for
;               CANNON_FLASH_FRAMES (10 frames) so it cannot shoot and queues
;               cannon_flash_tile_color on the next VBlank. No-op while already
;               flashed.
; Outputs:      cannon_live = 0, cannon_flash_timer = 10, cannon_flash_dirty = 1
; Destroys:     A (BC, DE, HL preserved)
; ==============================================================================
hit_cannon:
  ld a, (cannon_live)             ; Already flashed / stunned?
  or a
  ret z                           ; Yes -> keep current 10-frame countdown
  xor a                           ; A = 0 (flashed / cannot shoot)
  ld (cannon_live), a
  ld a, CANNON_FLASH_FRAMES       ; 10 frames flash duration
  ld (cannon_flash_timer), a
  ld a, 1
  ld (cannon_flash_dirty), a      ; Queue flash palette upload on next VBlank
  ret                             ; Return (BC, DE, HL preserved)


; ==============================================================================
; Routine:      update_cannon
; Description:  Updates the ground cannon's facing/elevation via
;               update_cannon_facing, then fires a RED cannon_shoot (slot 0)
;               when the player is alive, no shot is visible, and the current
;               orientation's aim check passes:
;                 - cannon0/1 (horizontal): is_cannon_horiz_aligned
;                 - cannon2/3 (45 deg up):  is_cannon_diag_aligned
;                 - cannon4/5 (90 deg up):  already inside vertical band above
; Destroys:     A, BC, DE, HL
; ==============================================================================
update_cannon:
  call update_cannon_facing       ; Update cannon_dir (0..5) and dirty flag

  ld a, (cannon_live)             ; Is cannon live (normal colors)?
  or a
  jr nz, .update_cannon_check_fire ; Yes -> check firing triggers

  ; Flashed/stunned: count down 10 frames, then restore normal colors & shooting
  ld hl, cannon_flash_timer
  dec (hl)                        ; Decrement flash countdown (10 -> 0)
  ret nz                          ; Still flashed -> cannot shoot yet
  ld a, 1
  ld (cannon_live), a             ; Restore live state (can shoot next frame)
  ld (cannon_flash_dirty), a      ; Queue normal-palette upload on next VBlank
  ret

.update_cannon_check_fire:
  ld a, (player_alive)            ; Do not fire after player is dead
  or a
  ret z
  ld a, (enemy_shot_active + CANNON_SHOT_SLOT) ; Is a cannon shot already visible?
  or a
  ret nz                          ; Yes -> wait until it disappears

  ; Verify aim rule for the active orientation (0..5)
  ld a, (cannon_dir)
  bit CANNON_DIR_VERT_BIT, a      ; 90 deg vertical (cannon4/5)?
  jr nz, .cannon_fire             ; Yes -> player already in band above -> fire up!
  bit CANNON_DIR_UP_BIT, a        ; 45 deg elevated (cannon2/3)?
  jr nz, .cannon_check_diag
  call is_cannon_horiz_aligned    ; Horizontal (cannon0/1): Y overlaps 136..151?
  ret nz                          ; No -> wait
  jr .cannon_fire

.cannon_check_diag:
  call is_cannon_diag_aligned     ; 45 deg line-of-sight check
  ret nz                          ; Outside corridor -> wait

.cannon_fire:
  ; Look up (dir, spawn_x, spawn_sat_y) from cannon_shot_specs[cannon_dir]
  ld a, (cannon_dir)              ; Index 0..5
  ld e, a
  add a, a                        ; * 2
  add a, e                        ; * 3 (bytes per spec entry)
  ld e, a
  ld d, 0
  ld hl, cannon_shot_specs
  add hl, de
  ld b, (hl)                      ; B = ENEMY_SHOT_DIR_*
  inc hl
  ld d, (hl)                      ; D = muzzle X
  inc hl
  ld e, (hl)                      ; E = muzzle SAT Y
  ld c, CANNON_SHOT_COLOR         ; RED
  ld a, CANNON_SHOT_SLOT          ; Dedicated cannon shot slot (0)
  jp spawn_enemy_shot             ; Spawn projectile via enemy_shot.asm & return


; ==============================================================================
; Routine:      update_cannon_facing
; Description:  Selects the 6-state cannon orientation in cannon_dir (0..5) from
;               player (sprite0_x, sprite0_y) and sets cannon_dirty = 1 when
;               it changes.
; Destroys:     A, B, C
; ==============================================================================
update_cannon_facing:
  ld b, CANNON_DIR_RIGHT          ; Default: right (bit 0 = 0), horizontal
  ld a, (sprite0_x)               ; Load player screen X coordinate
  ld c, a                         ; Save player X in C for vertical band test
  cp CANNON_X                     ; Is player X < cannon X (120)?
  jr nc, .cannon_facing_check_y   ; X >= 120 -> keep right
  set CANNON_DIR_LEFT_BIT, b      ; X < 120 -> left (bit 0 = 1)
.cannon_facing_check_y:
  ld a, (sprite0_y)               ; Load player SAT Y
  inc a                           ; Convert to screen Y (0..191)
  cp CANNON_Y                     ; Is player Y < cannon Y (136)?
  jr nc, .cannon_facing_commit    ; Y >= 136 -> keep horizontal (cannon0/1)

  ; Player is above cannon: cannon4/5 if (CANNON_X - 10) <= X <= (CANNON_X + 10)
  ld a, c                         ; Restore player X
  sub CANNON_X - CANNON_VERT_HALF_BAND ; Shift [110..130] to [0..20]
  cp (CANNON_VERT_HALF_BAND * 2) + 1   ; C set iff 110 <= X <= 130
  jr c, .cannon_facing_vert
  set CANNON_DIR_UP_BIT, b        ; Outside vertical band -> 45 deg up (cannon2/3)
  jr .cannon_facing_commit
.cannon_facing_vert:
  set CANNON_DIR_VERT_BIT, b      ; Inside vertical band -> 90 deg up (cannon4/5)
.cannon_facing_commit:
  ld a, (cannon_dir)              ; Compare with current cannon direction
  cp b                            ; Unchanged?
  ret z                           ; Yes -> no redraw needed
  ld a, b
  ld (cannon_dir), a              ; Save active cannon direction
  ld a, 1
  ld (cannon_dirty), a            ; Queue draw_cannon for next VBlank
  ret


; ==============================================================================
; Routine:      is_cannon_horiz_aligned
; Description:  Tests whether the player's form-specific vertical hitbox
;               overlaps the horizontal cannon body (CANNON_Y..CANNON_Y+15 =
;               136..151).
; Outputs:      Z flag = Set (Z) if aligned, Clear (NZ) otherwise
; Destroys:     A, C, DE
; ==============================================================================
is_cannon_horiz_aligned:
  call get_player_hitbox          ; D = px, E = hitbox top screen Y, C = height (16 or 7)
  ld a, e                         ; A = player hitbox top screen Y
  sub CANNON_Y                    ; A = py - CANNON_Y (C set if py < 136)
  jr c, .horiz_player_above       ; Player above cannon -> test (136 - py) < player_h
  cp CANNON_H                     ; py >= 136: overlap iff (py - 136) < 16
  jr nc, .horiz_not_aligned       ; Below cannon -> not aligned
  xor a                           ; Aligned -> set Z flag
  ret

.horiz_player_above:
  neg                             ; A = CANNON_Y - py
  cp c                            ; Overlap iff (136 - py) < player_h (16 or 7)
  jr nc, .horiz_not_aligned       ; Above cannon -> not aligned
  xor a                           ; Aligned -> set Z flag
  ret

.horiz_not_aligned:
  or 1                            ; Force NZ flag
  ret


; ==============================================================================
; Routine:      is_cannon_diag_aligned
; Description:  Tests whether the player's hitbox center lies within
;               CANNON_DIAG_AIM_TOL (12 px) of the 45-degree upward ray leaving
;               the active elevated cannon barrel (cannon2 right or cannon3
;               left):  |dx - dy| <= 12, with dy > 0 and dx on the barrel side.
;               See doc/cannon_diagonal_aim.md.
; Inputs:       cannon_dir (CANNON_DIR_UP_RIGHT or CANNON_DIR_UP_LEFT),
;               player_state, sprite0_x, sprite0_y
; Outputs:      Z flag = Set (Z) if aligned, Clear (NZ) if outside corridor
; Destroys:     A, B, C, DE
; ==============================================================================
is_cannon_diag_aligned:
  call get_player_hitbox          ; D = px, E = hitbox top screen Y, C = height (16 or 7)

  ; Player hitbox center: player_cy = E + (C / 2), player_cx = D + (PLAYER_HIT_W / 2)
  ld a, c                         ; A = hitbox height (16 or 7)
  srl a                           ; A = height / 2 (8 or 3)
  add a, e                        ; A = player_cy
  ld b, a                         ; B = player_cy

  ; dy = CANNON_DIAG_SHOT_Y - player_cy (must be > 0, player above barrel)
  ld a, CANNON_DIAG_SHOT_Y        ; A = 138
  sub b                           ; A = dy (C set if player_cy > 138)
  jr c, .diag_not_aligned         ; Below barrel -> not aligned
  jr z, .diag_not_aligned         ; Level with barrel (dy == 0) -> not aligned
  ld b, a                         ; B = dy (> 0)

  ; player_cx = D + 8 (always 8..248, no overflow)
  ld a, d                         ; A = player X
  add a, PLAYER_HIT_W / 2         ; A = player_cx
  ld d, a                         ; D = player_cx

  ; dx on the barrel's side (left: muzzle_x - cx, right: cx - muzzle_x)
  ld a, (cannon_dir)
  bit CANNON_DIR_LEFT_BIT, a      ; cannon3 (up-left)?
  jr nz, .diag_dx_left
  ld a, d                         ; cannon2 (up-right): dx = player_cx - 131
  sub CANNON_DIAG_SHOT_X_RIGHT    ; C set if player_cx < 131 (wrong side)
  jr c, .diag_not_aligned
  jr .diag_compare

.diag_dx_left:
  ld a, CANNON_DIAG_SHOT_X_LEFT   ; cannon3 (up-left): dx = 123 - player_cx
  sub d                           ; C set if player_cx > 123 (wrong side)
  jr c, .diag_not_aligned

.diag_compare:
  ; diff = |dx - dy|; aligned iff diff <= CANNON_DIAG_AIM_TOL (12)
  sub b                           ; A = dx - dy
  jr nc, .diag_check_tol          ; dx >= dy -> A is already |dx - dy|
  neg                             ; dx < dy -> A = dy - dx
.diag_check_tol:
  cp CANNON_DIAG_AIM_TOL + 1      ; C set if diff <= 12 (aligned)
  jr nc, .diag_not_aligned        ; diff > 12 -> outside corridor
  xor a                           ; Aligned -> set Z flag
  ret                             ; Return Z

.diag_not_aligned:
  or 1                            ; Not aligned -> force NZ flag
  ret                             ; Return NZ


; ==============================================================================
; Routine:      draw_cannon
; Description:  Swaps the 2x2 cannon tiles in VRAM_PNT (rows 17-18, cols 15-16)
;               using print_text from text.asm. Call during VBlank only.
; Destroys:     A, DE, HL
; ==============================================================================
draw_cannon:
  xor a                           ; A = 0
  ld (cannon_dirty), a            ; Clear dirty flag

  ld a, (cannon_dir)              ; Active orientation index (0..5 = cannon0..5)
  add a, a                        ; A = index * 2 (word table offset)
  ld e, a
  ld d, 0
  ld hl, cannon_tile_tables       ; Lookup table of 2x2 tile-ID pointers
  add hl, de
  ld e, (hl)                      ; Read low byte of tile table pointer
  inc hl
  ld d, (hl)                      ; Read high byte of tile table pointer
  ex de, hl                       ; HL = selected cannonN_tiles

  di                              ; Protect VDP address latch during VBlank
  ld de, CANNON_VRAM1             ; Top row of 2x2 cannon (row 17, col 15)
  call print_text                 ; Write 2 top tiles (HL now points at 0)
  inc hl                          ; Advance HL to bottom-row 2-tile string
  ld de, CANNON_VRAM2             ; Bottom row of 2x2 cannon (row 18, col 15)
  call print_text                 ; Write 2 bottom tiles
  ei                              ; Re-enable interrupts
  ret                             ; Return to caller


; ==============================================================================
; Routine:      draw_cannon_color
; Description:  Uploads either cannon_tile_color (when cannon_live == 1) or
;               cannon_flash_tile_color (when cannon_live == 0) to all 24
;               cannon tiles ($04..$1B) in Bank 2's Color Table ($3020).
;               Call during VBlank only.
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_cannon_color:
  xor a                           ; A = 0
  ld (cannon_flash_dirty), a      ; Clear dirty flag

  ld a, (cannon_live)             ; 1 = normal palette, 0 = flash palette
  or a
  ld hl, stage1_screen_cannon_tile_color
  jr nz, .draw_cannon_color_vram  ; Live -> restore normal colors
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


; Projectile spawn specs indexed by cannon_dir (0..5): (direction, X, SAT_Y)
cannon_shot_specs:
  defb ENEMY_SHOT_DIR_RIGHT,    CANNON_SHOT_X_RIGHT,      CANNON_SHOT_Y      - SPRITE_Y_BIAS ; 0: cannon0
  defb ENEMY_SHOT_DIR_LEFT,     CANNON_SHOT_X_LEFT,       CANNON_SHOT_Y      - SPRITE_Y_BIAS ; 1: cannon1
  defb ENEMY_SHOT_DIR_UP_RIGHT, CANNON_DIAG_SHOT_X_RIGHT, CANNON_DIAG_SHOT_Y - SPRITE_Y_BIAS ; 2: cannon2
  defb ENEMY_SHOT_DIR_UP_LEFT,  CANNON_DIAG_SHOT_X_LEFT,  CANNON_DIAG_SHOT_Y - SPRITE_Y_BIAS ; 3: cannon3
  defb ENEMY_SHOT_DIR_UP,       CANNON_VERT_SHOT_X_RIGHT, CANNON_VERT_SHOT_Y - SPRITE_Y_BIAS ; 4: cannon4
  defb ENEMY_SHOT_DIR_UP,       CANNON_VERT_SHOT_X_LEFT,  CANNON_VERT_SHOT_Y - SPRITE_Y_BIAS ; 5: cannon5

; Tile-ID table pointers indexed by cannon_dir (0..5)
cannon_tile_tables:
  defw cannon0_tiles              ; 0: right      (horizontal)
  defw cannon1_tiles              ; 1: left       (horizontal)
  defw cannon2_tiles              ; 2: up-right   (45 deg up)
  defw cannon3_tiles              ; 3: up-left    (45 deg up)
  defw cannon4_tiles              ; 4: vert-right (90 deg up)
  defw cannon5_tiles              ; 5: vert-left  (90 deg up)

; Zero-terminated Bank 2 tile-ID pairs for print_text (pinned in screenmaps.txt)
cannon0_tiles:
  defb $04, $05, 0                ; cannon0_up_left, cannon0_up_right
  defb $06, $07, 0                ; cannon0_down_left, cannon0_down_right

cannon1_tiles:
  defb $08, $09, 0                ; cannon1_up_left, cannon1_up_right
  defb $0A, $0B, 0                ; cannon1_down_left, cannon1_down_right

cannon2_tiles:
  defb $0C, $0D, 0                ; cannon2_up_left, cannon2_up_right
  defb $0E, $0F, 0                ; cannon2_down_left, cannon2_down_right

cannon3_tiles:
  defb $10, $11, 0                ; cannon3_up_left, cannon3_up_right
  defb $12, $13, 0                ; cannon3_down_left, cannon3_down_right

cannon4_tiles:
  defb $14, $15, 0                ; cannon4_up_left, cannon4_up_right
  defb $16, $17, 0                ; cannon4_down_left, cannon4_down_right

cannon5_tiles:
  defb $18, $19, 0                ; cannon5_up_left, cannon5_up_right
  defb $1A, $1B, 0                ; cannon5_down_left, cannon5_down_right
