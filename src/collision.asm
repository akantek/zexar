; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- 16x16 Sprite Hitbox Offsets (Tunable Bounding Box Inside 16x16 Canvas) ---
SPRITE_HIT_LEFT:   equ 0                                      ; Left edge X offset (0..15)
SPRITE_HIT_RIGHT:  equ 15                                     ; Right edge X offset (0..15)
SPRITE_HIT_TOP:    equ 0                                      ; Top edge Y offset (0..15)
SPRITE_HIT_BOTTOM: equ 15                                     ; Bottom edge Y offset (0..15)
SPRITE_HIT_MID_X:  equ (SPRITE_HIT_LEFT + SPRITE_HIT_RIGHT) / 2 ; Horizontal midpoint (7)
SPRITE_HIT_MID_Y:  equ (SPRITE_HIT_TOP + SPRITE_HIT_BOTTOM) / 2 ; Vertical midpoint (7)

; --- 5x2 Laser Hitbox Offsets Inside 16x16 Sprite Canvas ---
LASER_HIT_LEFT:    equ 0                                      ; Left edge X offset
LASER_HIT_RIGHT:   equ 4                                      ; Right edge X offset (5 px wide)
LASER_HIT_TOP:     equ 0                                      ; Top edge Y offset
LASER_HIT_BOTTOM:  equ 1                                      ; Bottom edge Y offset (2 px tall)

; --- Sprite-vs-Sprite AABB Hitbox Dimensions ---
PLAYER_HIT_W:      equ 16                                     ; Player sprite width (px)
PLAYER_HIT_H:      equ 16                                     ; Robot / transforming height (px)
SHIP_HIT_Y_OFF:    equ 4                                      ; Spaceship top blank rows (0..3)
SHIP_HIT_H:        equ 7                                      ; Spaceship hull height (rows 4..10)
ENEMY_HIT_W:       equ 13                                     ; Enemy sprite width (px)
ENEMY_HIT_H:       equ 13                                     ; Enemy sprite height (px)
LASER_HIT_W:       equ 5                                      ; Laser sprite width (px)
LASER_HIT_H:       equ 2                                      ; Laser sprite height (px)


; ==============================================================================
; Routine:      is_pixel_solid
; Description:  Looks up a screen pixel (X, Y) in the 32x24 RAM collision_map
;               ($C200-$C4FF, 1 byte per 8x8 tile) and checks if the cell is
;               solid.
;
; Inputs:
;   D = Pixel X coordinate (0..255)
;   E = Pixel Y coordinate (0..191)
;
; Outputs:
;   A      = Tile collision flag ($00 = passable, $01 = solid)
;   Z flag = Set (Z) if passable, Clear (NZ) if solid
;
; Destroys:
;   A, HL (BC and DE are preserved)
; ==============================================================================
is_pixel_solid:
  ; --- 1. Compute (tile_row * 32) in HL from Pixel Y (E) ---
  ld a, e                         ; Load pixel Y coordinate (0..191)
  and $F8                         ; Clear low 3 bits -> A = tile_row * 8 (0..184)
  ld l, a                         ; Store (tile_row * 8) in L
  ld h, 0                         ; Zero-extend into HL ($0000..$00B8)
  add hl, hl                      ; HL = tile_row * 16 ($0000..$0170)
  add hl, hl                      ; HL = tile_row * 32 ($0000..$02E0)

  ; --- 2. Merge tile_col = (Pixel X >> 3) into L ---
  ld a, d                         ; Load pixel X coordinate (0..255)
  rrca                            ; Shift right 1
  rrca                            ; Shift right 2
  rrca                            ; Shift right 3
  and $1F                         ; Mask 5 bits -> A = tile_col (0..31)
  or l                            ; Combine into L (low 5 bits of L are 0)
  ld l, a                         ; HL = (tile_row * 32) + tile_col ($0000..$02FF)

  ; --- 3. Add collision_map Page Base ($C200) & Read Flag ---
  ld a, h                         ; High byte of offset ($00, $01, or $02)
  add a, collision_map >> 8       ; Add RAM page base ($C2 -> $C2, $C3, or $C4)
  ld h, a                         ; HL = &collision_map[tile_row][tile_col]
  ld a, (hl)                      ; Read tile collision flag ($00 or $01)
  or a                            ; Set Z if passable ($00), NZ if solid ($01+)
  ret                             ; Return (BC and DE preserved)


; ==============================================================================
; Routine:      check_sprite_collision
; Description:  Tests whether a 16x16 sprite placed at candidate (X, SAT_Y) stays
;               within the 256x192 screen boundaries and does not overlap any
;               solid 8x8 tile in collision_map. Samples 8 perimeter points so
;               a single 8x8 obstacle cannot slip between corners.
;
; Inputs:
;   D = Candidate sprite X coordinate
;   E = Candidate sprite SAT Y coordinate (actual_screen_y - 1)
;
; Outputs:
;   Z flag = Set (Z) if position is clear, Clear (NZ) if blocked
;
; Destroys:
;   A, DE, HL (BC is preserved)
; ==============================================================================
check_sprite_collision:
  ; --- 1. Check 256x192 Screen Boundaries ---
  ld a, d                         ; Load candidate sprite X
  cp 256 - SPRITE_HIT_RIGHT       ; Check if right edge exceeds X = 255 (or X wrapped < 0)
  jr nc, .check_sprite_collision_blocked ; Out of horizontal bounds -> blocked

  ld a, e                         ; Load candidate SAT Y (actual_y - 1)
  inc a                           ; Convert to actual screen Y (0..191; $FF -> 0)
  cp 192 - SPRITE_HIT_BOTTOM      ; Check if bottom edge exceeds Y = 191 (or Y wrapped < 0)
  jr nc, .check_sprite_collision_blocked ; Out of vertical bounds -> blocked

  ; --- 2. Test All 8 Perimeter Sample Points Against collision_map ---
  push bc                         ; Preserve caller's BC (e.g. keypad bitmask)
  ld b, d                         ; B = candidate base X
  ld c, a                         ; C = candidate actual screen Y
  ld hl, sprite_hitbox_offsets    ; Start of (dx, dy) perimeter offset table

.check_sprite_collision_loop:
  ld a, (hl)                      ; Read dx offset (or $FF end-of-table sentinel)
  cp $FF                          ; Reached end of sample table?
  jr z, .check_sprite_collision_clear ; All 8 points clear -> Z flag is set!
  add a, b                        ; Compute sample pixel X = base_x + dx
  ld d, a                         ; D = sample pixel X
  inc hl                          ; Advance to dy offset
  ld a, (hl)                      ; Read dy offset
  add a, c                        ; Compute sample pixel Y = base_y + dy
  ld e, a                         ; E = sample pixel Y
  inc hl                          ; Advance to next (dx, dy) pair

  push hl                         ; Save offset table pointer
  call is_pixel_solid             ; Test collision_map at (D, E) (preserves BC)
  pop hl                          ; Restore offset table pointer (flags untouched)
  jr z, .check_sprite_collision_loop ; Passable (Z) -> continue testing remaining points

  pop bc                          ; Solid tile hit (NZ already set); restore BC
  ret                             ; Return NZ (blocked)

.check_sprite_collision_clear:
  pop bc                          ; Restore caller's BC (Z flag still set from cp $FF)
  ret                             ; Return Z (clear)

.check_sprite_collision_blocked:
  or 1                            ; Force NZ flag to report blocked
  ret                             ; Return NZ (BC was untouched)


; --- 8 Perimeter Sample Offsets (dx, dy) Around the 16x16 Sprite ---
sprite_hitbox_offsets:
  defb SPRITE_HIT_LEFT,  SPRITE_HIT_TOP    ; Top-left corner
  defb SPRITE_HIT_MID_X, SPRITE_HIT_TOP    ; Top-center edge
  defb SPRITE_HIT_RIGHT, SPRITE_HIT_TOP    ; Top-right corner
  defb SPRITE_HIT_LEFT,  SPRITE_HIT_MID_Y  ; Middle-left edge
  defb SPRITE_HIT_RIGHT, SPRITE_HIT_MID_Y  ; Middle-right edge
  defb SPRITE_HIT_LEFT,  SPRITE_HIT_BOTTOM ; Bottom-left corner
  defb SPRITE_HIT_MID_X, SPRITE_HIT_BOTTOM ; Bottom-center edge
  defb SPRITE_HIT_RIGHT, SPRITE_HIT_BOTTOM ; Bottom-right corner
  defb $FF                                 ; End-of-table sentinel


; ==============================================================================
; Routine:      check_laser_collision
; Description:  Tests whether a 5x2 laser sprite at (X, SAT_Y) overlaps any
;               solid 8x8 tile in collision_map by sampling its 4 corners:
;               (0,0), (4,0), (0,1), (4,1). Any corner past X=255 or Y=191 is
;               skipped so edge positions never wrap into column 0.
;
; Inputs:
;   D = Laser sprite X coordinate (0..255)
;   E = Laser sprite SAT Y coordinate (actual_screen_y - 1)
;
; Outputs:
;   Z flag = Set (Z) if clear, Clear (NZ) if solid tile hit
;
; Destroys:
;   A, DE, HL (BC is preserved)
; ==============================================================================
check_laser_collision:
  push bc                         ; Preserve caller's BC
  ld b, d                         ; B = laser base X (0..255)
  ld a, e                         ; A = laser SAT Y
  inc a                           ; Convert to actual screen Y (0..191; $FF -> 0)
  ld c, a                         ; C = laser base screen Y
  ld hl, laser_hitbox_offsets     ; Start of (dx, dy) 4-corner table

.check_laser_collision_loop:
  ld a, (hl)                      ; Read dx offset (or $FF end-of-table sentinel)
  cp $FF                          ; Reached end of table?
  jr z, .check_laser_collision_clear ; All corners clear -> Z flag is set!
  inc hl                          ; Advance to dy offset
  add a, b                        ; Sample X = base_x + dx
  jr c, .check_laser_collision_skip ; Wrapped past X = 255 -> skip off-screen corner
  ld d, a                         ; D = sample pixel X
  ld a, (hl)                      ; Read dy offset
  inc hl                          ; Advance to next (dx, dy) pair
  add a, c                        ; Sample Y = base_y + dy
  cp 192                          ; Past bottom of screen (or wrapped)?
  jr nc, .check_laser_collision_loop ; Off-screen -> skip
  ld e, a                         ; E = sample pixel Y

  push hl                         ; Save offset table pointer
  call is_pixel_solid             ; Test collision_map at (D, E) (preserves BC)
  pop hl                          ; Restore offset table pointer (flags untouched)
  jr z, .check_laser_collision_loop ; Passable (Z) -> test remaining corners

  pop bc                          ; Solid tile hit (NZ already set); restore BC
  ret                             ; Return NZ (hit solid)

.check_laser_collision_skip:
  inc hl                          ; Skip dy byte of this out-of-bounds corner
  jr .check_laser_collision_loop  ; Continue with remaining corners

.check_laser_collision_clear:
  pop bc                          ; Restore caller's BC (Z flag still set from cp $FF)
  ret                             ; Return Z (clear)


; --- 4 Corner Sample Offsets (dx, dy) For 5x2 Laser Sprite ---
laser_hitbox_offsets:
  defb LASER_HIT_LEFT,  LASER_HIT_TOP     ; Top-left (0, 0)
  defb LASER_HIT_RIGHT, LASER_HIT_TOP     ; Top-right (4, 0)
  defb LASER_HIT_LEFT,  LASER_HIT_BOTTOM  ; Bottom-left (0, 1)
  defb LASER_HIT_RIGHT, LASER_HIT_BOTTOM  ; Bottom-right (4, 1)
  defb $FF                                ; End-of-table sentinel


; ==============================================================================
; Routine:      check_player_enemy_collision
; Description:  Tests AABB overlap between the player sprite (sprite0) and the
;               Stage 1 enemy sprite (sprite6, 13x13). Uses a full 16x16 hitbox
;               for robot/transforming states and a tighter 16x7 hitbox offset
;               by +4 rows for spaceship mode (matching its opaque hull rows
;               4..10). Returns clear if the enemy is not alive or off-screen.
;
; Inputs:       player_state, enemy_state, sprite0_x/y, sprite6_x/y
; Outputs:      Z flag = Set (Z) if no collision, Clear (NZ) if touching
; Destroys:     A, D, E
; ==============================================================================
check_player_enemy_collision:
  ld a, (enemy_state)             ; Only alive enemies can hurt the player
  cp ENEMY_STATE_ALIVE            ; Is enemy alive?
  jr nz, .player_enemy_no_hit     ; Exploding or dead -> no collision
  ld a, (sprite6_y)               ; Load enemy SAT Y
  cp SPRITE_OFFSCREEN_Y           ; Hidden off-screen (>= 192)?
  jr nc, .player_enemy_no_hit     ; Yes -> no collision
  ld e, a                         ; E = enemy SAT Y

  ; --- 1. Select Form-Specific Vertical Hitbox (Robot 16px vs Ship 7px @ +4) ---
  ld d, PLAYER_HIT_H              ; Default: robot / transforming height (16 px)
  ld a, (player_state)            ; Check current player form
  cp PLAYER_STATE_SPACESHIP       ; In spaceship form?
  ld a, (sprite0_y)               ; Load player SAT Y (preserves Z flag)
  jr nz, .player_enemy_check_y    ; Robot / transforming -> use full 16 px height
  add a, SHIP_HIT_Y_OFF           ; Spaceship hull starts at row 4
  ld d, SHIP_HIT_H                ; Spaceship hull height (7 px: rows 4..10)

  ; --- 2. Vertical Overlap Check (SAT Y difference == screen Y difference) ---
.player_enemy_check_y:
  sub e                           ; A = py - ey (C set if py < ey)
  jr c, .player_enemy_y_above     ; Player is above enemy -> test (ey - py) < D
  cp ENEMY_HIT_H                  ; py >= ey: overlap iff (py - ey) < ENEMY_HIT_H
  jr nc, .player_enemy_no_hit     ; Separated vertically -> no collision
  jr .player_enemy_check_x        ; Overlaps in Y -> check X

.player_enemy_y_above:
  neg                             ; A = ey - py
  cp d                            ; Overlap iff (ey - py) < active height (16 or 7)
  jr nc, .player_enemy_no_hit     ; Separated vertically -> no collision

  ; --- 3. Horizontal Overlap Check ---
.player_enemy_check_x:
  ld a, (sprite6_x)               ; Load enemy X
  ld d, a                         ; D = enemy X
  ld a, (sprite0_x)               ; A = player X
  sub d                           ; A = px - ex (C set if px < ex)
  jr c, .player_enemy_x_left      ; Player is left of enemy -> test (ex - px) < PLAYER_HIT_W
  cp ENEMY_HIT_W                  ; px >= ex: overlap iff (px - ex) < ENEMY_HIT_W
  jr nc, .player_enemy_no_hit     ; Separated horizontally -> no collision
  or 1                            ; Force NZ (collision!)
  ret                             ; Return NZ

.player_enemy_x_left:
  neg                             ; A = ex - px
  cp PLAYER_HIT_W                 ; Overlap iff (ex - px) < PLAYER_HIT_W
  jr nc, .player_enemy_no_hit     ; Separated horizontally -> no collision
  or 1                            ; Force NZ (collision!)
  ret                             ; Return NZ

.player_enemy_no_hit:
  xor a                           ; Set Z flag (no collision)
  ret                             ; Return Z


; ==============================================================================
; Routine:      check_laser_enemy_collision
; Description:  Tests AABB overlap between a 5x2 laser sprite at (D, E) and the
;               13x13 enemy sprite (sprite6). Returns clear if the enemy is not
;               alive (exploding or dead).
;
; Inputs:
;   D = Laser sprite X coordinate (0..255)
;   E = Laser sprite SAT Y coordinate (actual_screen_y - 1)
;
; Outputs:
;   Z flag = Set (Z) if no collision, Clear (NZ) if laser hit enemy
;
; Destroys:
;   A, L (BC, DE, H preserved)
; ==============================================================================
check_laser_enemy_collision:
  ld a, (enemy_state)             ; Only alive enemies can be hit
  cp ENEMY_STATE_ALIVE            ; Is enemy alive?
  jr nz, .laser_enemy_no_hit      ; Exploding or dead -> no collision

  ; --- 1. Vertical Overlap Check (SAT Y difference == screen Y difference) ---
  ld a, (sprite6_y)               ; Load enemy SAT Y
  ld l, a                         ; L = enemy SAT Y
  ld a, e                         ; A = laser SAT Y
  sub l                           ; A = ly - ey (C set if ly < ey)
  jr c, .laser_enemy_y_above      ; Laser is above enemy -> test (ey - ly) < LASER_HIT_H
  cp ENEMY_HIT_H                  ; ly >= ey: overlap iff (ly - ey) < ENEMY_HIT_H
  jr nc, .laser_enemy_no_hit      ; Separated vertically -> no collision
  jr .laser_enemy_check_x         ; Overlaps in Y -> check X

.laser_enemy_y_above:
  neg                             ; A = ey - ly
  cp LASER_HIT_H                  ; Overlap iff (ey - ly) < LASER_HIT_H
  jr nc, .laser_enemy_no_hit      ; Separated vertically -> no collision

  ; --- 2. Horizontal Overlap Check ---
.laser_enemy_check_x:
  ld a, (sprite6_x)               ; Load enemy X
  ld l, a                         ; L = enemy X
  ld a, d                         ; A = laser X
  sub l                           ; A = lx - ex (C set if lx < ex)
  jr c, .laser_enemy_x_left       ; Laser is left of enemy -> test (ex - lx) < LASER_HIT_W
  cp ENEMY_HIT_W                  ; lx >= ex: overlap iff (lx - ex) < ENEMY_HIT_W
  jr nc, .laser_enemy_no_hit      ; Separated horizontally -> no collision
  or 1                            ; Force NZ (hit!)
  ret                             ; Return NZ

.laser_enemy_x_left:
  neg                             ; A = ex - lx
  cp LASER_HIT_W                  ; Overlap iff (ex - lx) < LASER_HIT_W
  jr nc, .laser_enemy_no_hit      ; Separated horizontally -> no collision
  or 1                            ; Force NZ (hit!)
  ret                             ; Return NZ

.laser_enemy_no_hit:
  xor a                           ; Set Z flag (no collision)
  ret                             ; Return Z
