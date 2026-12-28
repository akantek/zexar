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
CANNON_CMAP1:          equ collision_map + CANNON_ROW * SCREEN_COLS + CANNON_COL
CANNON_CMAP2:          equ CANNON_CMAP1 + SCREEN_COLS
CANNON_DIR_RIGHT:      equ 0        ; cannon0_* (X >= CANNON_X, Y >= CANNON_Y)
CANNON_DIR_LEFT:       equ 1        ; cannon1_* (X <  CANNON_X, Y >= CANNON_Y)
CANNON_DIR_UP_RIGHT:   equ 2        ; cannon2_* (X >  CANNON_X+10, Y < CANNON_Y)
CANNON_DIR_UP_LEFT:    equ 3        ; cannon3_* (X <  CANNON_X-10, Y < CANNON_Y)
CANNON_DIR_VERT_RIGHT: equ 4        ; cannon4_* (CANNON_X <= X <= CANNON_X+10, Y < CANNON_Y)
CANNON_DIR_VERT_LEFT:  equ 5        ; cannon5_* (CANNON_X-10 <= X < CANNON_X, Y < CANNON_Y)
CANNON_DIR_EXPLODING:  equ 6        ; cannon_explosion_* ($1C..$1F)
CANNON_DIR_DEAD:       equ 7        ; empty tiles ($00) after explosion finishes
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
CANNON_START_HP:          equ 3            ; Laser hits required to destroy cannon
CANNON_EXPLODE_FRAMES:    equ 20           ; Frames to display cannon_explosion tiles


; ==============================================================================
; Routine:      reset_cannon_state
; Description:  Initializes cannon tracking, HP, explosion, and flash state
;               for stage start (facing left, live/able to shoot, HP = 3).
; Outputs:      cannon_dir = CANNON_DIR_LEFT, cannon_live = 1,
;               cannon_hp = 3, cannon_explode_timer = 0,
;               cannon_dirty = 0, cannon_flash_timer = 0, cannon_flash_dirty = 0
; Destroys:     A
; ==============================================================================
reset_cannon_state:
  xor a                           ; A = 0
  ld (cannon_dirty), a            ; Screenmap already starts with cannon1 (left)
  ld (cannon_flash_timer), a      ; No flash active
  ld (cannon_flash_dirty), a      ; Normal palette already loaded by draw_screen_map
  ld (cannon_explode_timer), a    ; Not exploding
  ld a, CANNON_DIR_LEFT           ; Player starts at X=20 < 120 -> facing left
  ld (cannon_dir), a              ; Store initial cannon direction
  ld a, 1                         ; A = 1 (live)
  ld (cannon_live), a             ; Cannon starts live and able to shoot
  ld a, CANNON_START_HP           ; 3 hits to destroy cannon
  ld (cannon_hp), a
  ret                             ; Return to caller


; ==============================================================================
; Routine:      hit_cannon
; Description:  Triggered when a player laser hits a TILE_LETHAL cannon tile.
;               Ignores hits while cannon_live == 0 (flashed, exploding, or
;               dead). On hits 1-2, stuns and flashes for CANNON_FLASH_FRAMES
;               (10 frames). On hit 3 (cannon_hp == 0), clears the 2x2 cannon
;               cells in collision_map to TILE_PASSABLE so it is no longer
;               lethal or solid, switches to cannon_explosion for 20 frames,
;               and awards +10 points to the player.
; Outputs:      Updates cannon_hp, cannon_live, cannon_flash_timer /
;               cannon_explode_timer, cannon_dir, collision_map, score/hiscore
; Destroys:     A, HL (BC, DE preserved)
; ==============================================================================
hit_cannon:
  ; Verify laser (D=X, E=SAT_Y) actually hit the cannon's 16x16 area (not another TILE_LETHAL such as boss_laser)
  ld a, d
  sub CANNON_X - (LASER_HIT_W - 1) ; Shift [116..135] to [0..19]
  cp 16 + (LASER_HIT_W - 1)        ; Within horizontal cannon span?
  ret nc                           ; No -> other lethal tile (ignore)
  ld a, e
  inc a                            ; Convert laser SAT Y to screen Y
  sub CANNON_Y - (LASER_HIT_H - 1) ; Shift [135..151] to [0..16]
  cp CANNON_H + (LASER_HIT_H - 1)  ; Within vertical cannon span?
  ret nc                           ; No -> other lethal tile (ignore)

  ld a, (cannon_live)             ; Already flashed, exploding, or dead?
  or a
  ret z                           ; Yes -> ignore hit

  ld hl, cannon_hp                ; Decrement remaining hits (3 -> 2 -> 1 -> 0)
  dec (hl)
  jr z, .hit_cannon_explode       ; 3rd hit -> explode cannon & award +10 pts

  xor a                           ; A = 0 (flashed / cannot shoot)
  ld (cannon_live), a
  ld a, CANNON_FLASH_FRAMES       ; 10 frames flash duration
  ld (cannon_flash_timer), a
  ld a, 1
  ld (cannon_flash_dirty), a      ; Queue flash palette upload on next VBlank
  ret                             ; Return (BC, DE preserved)

.hit_cannon_explode:
  xor a                           ; A = 0 (TILE_PASSABLE / inactive)
  ld (cannon_live), a             ; Cannon is dead (cannot shoot or take more hits)
  ld (cannon_flash_timer), a      ; Cancel any flash countdown
  ld (cannon_flash_dirty), a      ; No flash palette needed for explosion tiles
  ld (CANNON_CMAP1), a            ; Clear top-left collision_map cell
  ld (CANNON_CMAP1 + 1), a        ; Clear top-right collision_map cell
  ld (CANNON_CMAP2), a            ; Clear bottom-left collision_map cell
  ld (CANNON_CMAP2 + 1), a        ; Clear bottom-right collision_map cell
  ld a, CANNON_EXPLODE_FRAMES     ; Display cannon_explosion for 20 frames
  ld (cannon_explode_timer), a
  ld a, CANNON_DIR_EXPLODING      ; Select 2x2 cannon_explosion tiles ($1C..$1F)
  ld (cannon_dir), a
  ld a, 1
  ld (cannon_dirty), a            ; Queue draw_cannon on next VBlank
  call cannon_explosion_fx        ; Play non-blocking "Dry Thump" FX (preserves BC, DE)
  ld a, SCORE_ENEMY_POINTS        ; Award +10 points (packed BCD)
  jp add_score                    ; Update score/hiscore & return (BC, DE preserved)


; ==============================================================================
; Routine:      update_cannon
; Description:  Advances cannon state each frame:
;                 - When cannon_hp == 0: counts down cannon_explode_timer (20
;                   frames) then switches cannon tiles to empty ($00).
;                 - When alive: updates facing via update_cannon_facing, then
;                   either ticks flash stun or fires a RED cannon_shoot (slot 0).
; Destroys:     A, BC, DE, HL
; ==============================================================================
update_cannon:
  ld a, (cannon_hp)               ; Has the cannon already been destroyed?
  or a
  jr nz, .update_cannon_alive     ; Still alive -> track player & fire

  ld hl, cannon_explode_timer     ; Showing cannon_explosion?
  ld a, (hl)
  or a
  ret z                           ; Timer already 0 -> cannon has vanished
  dec (hl)                        ; Tick explosion frame (20 -> 0)
  ret nz                          ; Keep showing explosion tiles
  ld a, CANNON_DIR_DEAD           ; Switch 2x2 cannon area to empty tiles ($00)
  ld (cannon_dir), a
  ld a, 1
  ld (cannon_dirty), a            ; Queue draw_cannon on next VBlank
  ret

.update_cannon_alive:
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
  call spawn_enemy_shot           ; Spawn projectile via enemy_shot.asm
  jp cannon_shoot_fx              ; Trigger non-blocking cannon shoot FX & return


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
; Description:  Swaps the 2x2 cannon tiles in VRAM_PNT (rows 17-18, cols 15-16).
;               Call during VBlank only.
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_cannon:
  xor a                           ; A = 0
  ld (cannon_dirty), a            ; Clear dirty flag

  ld a, (cannon_dir)              ; Index 0..5 = cannon0..5, 6 = explosion, 7 = empty
  add a, a                        ; A = index * 2
  add a, a                        ; A = index * 4 (4 bytes per 2x2 entry)
  ld e, a
  ld d, 0
  ld hl, cannon_tile_tables       ; Contiguous 4-byte 2x2 tile tables
  add hl, de

  di                              ; Protect VDP address latch during VBlank
  ld de, CANNON_VRAM1             ; Top row of 2x2 cannon (row 17, col 15)
  call set_vram_write_address     ; Latch VRAM write address (preserves HL)
  ld c, VDP_DATA_PORT             ; Data port for OUTI
  outi                            ; Write top-left tile
  outi                            ; Write top-right tile
  ld de, CANNON_VRAM2             ; Bottom row of 2x2 cannon (row 18, col 15)
  call set_vram_write_address     ; Latch VRAM write address (preserves HL, C)
  outi                            ; Write bottom-left tile
  outi                            ; Write bottom-right tile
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
