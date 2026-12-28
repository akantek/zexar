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
  cp SCREEN_WIDTH - SPRITE_HIT_RIGHT  ; Check if right edge exceeds X = 255 (or X wrapped < 0)
  jr nc, .check_sprite_collision_blocked ; Out of horizontal bounds -> blocked

  ld a, e                         ; Load candidate SAT Y (actual_y - 1)
  inc a                           ; Convert to actual screen Y (0..191; $FF -> 0)
  cp SCREEN_HEIGHT - SPRITE_HIT_BOTTOM ; Check if bottom edge exceeds Y = 191 (or Y wrapped < 0)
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
  call is_pixel_solid             ; Read collision_map flag into A (preserves BC)
  pop hl                          ; Restore offset table pointer (flags untouched)
  cp TILE_SOLID                   ; Only solid tiles ($01) block movement
  jr nz, .check_sprite_collision_loop ; Passable ($00) or lethal ($02) -> keep checking

  pop bc                          ; Solid tile hit (A == TILE_SOLID == 1); restore BC
  or a                            ; Set NZ flag (blocked)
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
; Routine:      check_player_lethal_collision
; Description:  Tests whether the player's form-specific hitbox overlaps any
;               TILE_LETHAL ($02) cell in collision_map. Uses the 8-point
;               16x16 perimeter for robot/transforming states and a tighter
;               6-point 16x7 hull perimeter (rows 4..10) for spaceship mode.
;
; Inputs:       player_state, sprite0_x, sprite0_y
; Outputs:      Z flag = Set (Z) if safe, Clear (NZ) if touching a lethal tile
; Destroys:     A, BC, DE, HL
; ==============================================================================
check_player_lethal_collision:
  ld a, (sprite0_x)               ; B = player base X (0..240)
  ld b, a
  ld a, (sprite0_y)               ; Load player SAT Y
  inc a                           ; C = player base screen Y (0..176)
  ld c, a

  ld hl, sprite_hitbox_offsets    ; Default: 16x16 robot/transforming perimeter
  ld a, (player_state)            ; Check current player form
  cp PLAYER_STATE_SPACESHIP       ; In spaceship mode?
  jr nz, .player_lethal_loop      ; No -> use 16x16 perimeter table
  ld hl, ship_lethal_hitbox_offsets ; Spaceship -> use 16x7 hull table (rows 4..10)

.player_lethal_loop:
  ld a, (hl)                      ; Read dx offset (or $FF end-of-table sentinel)
  cp $FF                          ; Reached end of sample table?
  ret z                           ; All points safe -> return Z
  add a, b                        ; Sample X = base_x + dx
  ld d, a                         ; D = sample pixel X
  inc hl                          ; Advance to dy offset
  ld a, (hl)                      ; Read dy offset
  add a, c                        ; Sample Y = base_y + dy
  ld e, a                         ; E = sample pixel Y
  inc hl                          ; Advance to next (dx, dy) pair

  push hl                         ; Save offset table pointer
  call is_pixel_solid             ; Read collision_map flag into A (preserves BC)
  pop hl                          ; Restore offset table pointer
  cp TILE_LETHAL                  ; Is this tile lethal ($02)?
  jr nz, .player_lethal_loop      ; Not lethal -> test remaining points

  or a                            ; A == TILE_LETHAL ($02) != 0 -> set NZ
  ret                             ; Return NZ (touched lethal tile!)


; --- 6 Perimeter Sample Offsets (dx, dy) For 16x7 Spaceship Hull (Rows 4..10) ---
ship_lethal_hitbox_offsets:
  defb SPRITE_HIT_LEFT,  SHIP_HIT_Y_OFF                  ; Top-left (0, 4)
  defb SPRITE_HIT_MID_X, SHIP_HIT_Y_OFF                  ; Top-center (7, 4)
  defb SPRITE_HIT_RIGHT, SHIP_HIT_Y_OFF                  ; Top-right (15, 4)
  defb SPRITE_HIT_LEFT,  SHIP_HIT_Y_OFF + SHIP_HIT_H - 1 ; Bottom-left (0, 10)
  defb SPRITE_HIT_MID_X, SHIP_HIT_Y_OFF + SHIP_HIT_H - 1 ; Bottom-center (7, 10)
  defb SPRITE_HIT_RIGHT, SHIP_HIT_Y_OFF + SHIP_HIT_H - 1 ; Bottom-right (15, 10)
  defb $FF                                               ; End-of-table sentinel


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
  cp SCREEN_HEIGHT                ; Past bottom of screen (or wrapped)?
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
; Routine:      get_player_hitbox
; Description:  Computes the player's form-specific screen-space hitbox:
;               16x16 at (sprite0_x, sprite0_y + 1) in robot/transforming
;               states, or 16x7 at (sprite0_x, sprite0_y + 1 + 4) in spaceship
;               mode (matching its opaque hull rows 4..10).
;
; Inputs:       player_state, sprite0_x, sprite0_y
; Outputs:      D = Player hitbox X (0..240)
;               E = Player hitbox top screen Y (0..180)
;               C = Player hitbox height (16 for robot/transform, 7 for ship)
; Destroys:     A, C, DE (B, HL, IX preserved)
; ==============================================================================
get_player_hitbox:
  ld c, PLAYER_HIT_H              ; Default: robot / transforming height (16 px)
  ld a, (sprite0_y)               ; Load player SAT Y
  inc a                           ; Convert to screen Y (0..191; $FF -> 0)
  ld e, a                         ; E = player screen Y
  ld a, (player_state)            ; Check current player form
  cp PLAYER_STATE_SPACESHIP       ; In spaceship form?
  jr nz, .get_player_hitbox_x     ; Robot / transforming -> keep full 16 px hitbox
  ld a, e                         ; Spaceship hull starts at row 4
  add a, SHIP_HIT_Y_OFF           ; E = player screen Y + 4
  ld e, a
  ld c, SHIP_HIT_H                ; C = spaceship hull height (7 px: rows 4..10)
.get_player_hitbox_x:
  ld a, (sprite0_x)               ; Load player X
  ld d, a                         ; D = player X
  ret                             ; Return (D=X, E=Y, C=H)


; ==============================================================================
; Routine:      check_player_enemy_collision
; Description:  Tests AABB overlap between the player sprite (sprite0) and all
;               ENEMY_COUNT alive enemies (13x13, starting at ENEMY_SAT_BASE).
;               Uses a full 16x16 hitbox for robot/transforming states and a
;               tighter 16x7 hitbox offset by +4 rows for spaceship mode
;               (matching its opaque hull rows 4..10).
;
; Inputs:       player_state, enemy_state[0..ENEMY_COUNT-1], sprite0_x/y,
;               enemy SAT entries in shadow_sat
; Outputs:      Z flag = Set (Z) if no collision, Clear (NZ) if touching any
;               A      = Collided enemy index (0..ENEMY_COUNT-1) when NZ; 0 when Z
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
check_player_enemy_collision:
  ; --- 1. Precompute Player Hitbox (D = X, E = screen Y, C = height) ---
  call get_player_hitbox          ; D = px, E = py, C = height (16 or 7)

  ; --- 2. Test Player Against All Enemies ---
  ld ix, ENEMY_SAT_BASE           ; IX = &sprite6_y (+8 bytes per enemy)
  ld hl, enemy_state              ; HL = &enemy_state[0]
  ld b, ENEMY_COUNT               ; Number of enemies to test

.player_enemy_loop:
  ld a, (hl)                      ; Only alive enemies can hurt the player
  cp ENEMY_STATE_ALIVE            ; Is enemy[i] alive?
  jr nz, .player_enemy_next       ; Exploding or dead -> skip
  ld a, (ix + SAT_OFF_Y)          ; Load enemy SAT Y
  inc a                           ; Convert to screen Y (0..191; $FF -> 0)
  cp SPRITE_OFFSCREEN_Y           ; Hidden off-screen (screen Y >= 192)?
  jr nc, .player_enemy_next       ; Yes -> skip

  ; Vertical Overlap Check: compare A (ey) vs E (py)
  sub e                           ; A = ey - py (C set if ey < py, player below)
  jr c, .player_enemy_below       ; Player below enemy -> test (py - ey) < ENEMY_HIT_H
  cp c                            ; ey >= py: overlap iff (ey - py) < player height C
  jr nc, .player_enemy_next       ; Separated vertically -> next enemy
  jr .player_enemy_check_x        ; Overlaps in Y -> check X

.player_enemy_below:
  neg                             ; A = py - ey
  cp ENEMY_HIT_H                  ; Overlap iff (py - ey) < ENEMY_HIT_H (13)
  jr nc, .player_enemy_next       ; Separated vertically -> next enemy

  ; Horizontal Overlap Check: compare (ix + SAT_OFF_X) (ex) vs D (px)
.player_enemy_check_x:
  ld a, (ix + SAT_OFF_X)          ; Load enemy X (ex)
  sub d                           ; A = ex - px (C set if ex < px, player right)
  jr c, .player_enemy_right       ; Player right of enemy -> test (px - ex) < ENEMY_HIT_W
  cp PLAYER_HIT_W                 ; ex >= px: overlap iff (ex - px) < PLAYER_HIT_W (16)
  jr nc, .player_enemy_next       ; Separated horizontally -> next enemy
  jr .player_enemy_hit            ; Collision!

.player_enemy_right:
  neg                             ; A = px - ex
  cp ENEMY_HIT_W                  ; Overlap iff (px - ex) < ENEMY_HIT_W (13)
  jr nc, .player_enemy_next       ; Separated horizontally -> next enemy

.player_enemy_hit:
  ld a, ENEMY_COUNT               ; Compute collided enemy index (0..ENEMY_COUNT-1)
  sub b                           ; A = ENEMY_COUNT - remaining loop counter B
  ld e, a                         ; Save index across flag-setting OR
  or 1                            ; Force NZ (collision!)
  ld a, e                         ; Restore A = collided enemy index (NZ preserved)
  ret                             ; Return NZ with A = enemy index

.player_enemy_next:
  push de                         ; Preserve player (D=px, E=py)
  ld de, ENEMY_SAT_STRIDE         ; 8 bytes (2 sprite layers per enemy)
  add ix, de                      ; Advance IX to next enemy's SAT pair
  pop de                          ; Restore player (D=px, E=py)
  inc hl                          ; Advance HL to next enemy_state[i]
  djnz .player_enemy_loop         ; Test remaining enemies

  xor a                           ; No collision -> set Z flag
  ret                             ; Return Z


; ==============================================================================
; Routine:      check_laser_enemy_collision
; Description:  Tests AABB overlap between a 5x2 laser sprite at (D, E) and all
;               ENEMY_COUNT alive enemies (13x13, starting at ENEMY_SAT_BASE).
;
; Inputs:
;   D = Laser sprite X coordinate (0..255)
;   E = Laser sprite SAT Y coordinate (actual_screen_y - 1)
;
; Outputs:
;   Z flag = Set (Z) if no collision, Clear (NZ) if laser hit an enemy
;   A      = Hit enemy index (0..ENEMY_COUNT-1) when NZ; 0 when Z
;
; Destroys:
;   A, E, HL, IX (BC and D preserved)
; ==============================================================================
check_laser_enemy_collision:
  push bc                         ; Preserve caller's BC (laser loop counters)
  inc e                           ; Convert laser SAT Y to screen Y (0..191; $FF -> 0)
  ld ix, ENEMY_SAT_BASE           ; IX = &sprite6_y (+8 bytes per enemy)
  ld hl, enemy_state              ; HL = &enemy_state[0]
  ld b, ENEMY_COUNT               ; Remaining enemies to test
  ld c, 0                         ; C = current enemy index (0..ENEMY_COUNT-1)

.laser_enemy_loop:
  ld a, (hl)                      ; Only alive enemies can be hit
  cp ENEMY_STATE_ALIVE            ; Is enemy[i] alive?
  jr nz, .laser_enemy_next        ; Exploding or dead -> skip

  ; --- 1. Vertical Overlap Check (compare enemy screen Y vs laser screen Y) ---
  ld a, (ix + SAT_OFF_Y)          ; Load enemy SAT Y
  inc a                           ; Convert to screen Y (0..191; $FF -> 0)
  cp SPRITE_OFFSCREEN_Y           ; Hidden off-screen (screen Y >= 192)?
  jr nc, .laser_enemy_next        ; Yes -> skip
  sub e                           ; A = ey - ly (C set if ey < ly, laser below)
  jr c, .laser_enemy_below        ; Laser below enemy -> test (ly - ey) < ENEMY_HIT_H
  cp LASER_HIT_H                  ; ey >= ly: overlap iff (ey - ly) < LASER_HIT_H (2)
  jr nc, .laser_enemy_next        ; Separated vertically -> next enemy
  jr .laser_enemy_check_x         ; Overlaps in Y -> check X

.laser_enemy_below:
  neg                             ; A = ly - ey
  cp ENEMY_HIT_H                  ; Overlap iff (ly - ey) < ENEMY_HIT_H (13)
  jr nc, .laser_enemy_next        ; Separated vertically -> next enemy

  ; --- 2. Horizontal Overlap Check (compare enemy X vs laser X) ---
.laser_enemy_check_x:
  ld a, (ix + SAT_OFF_X)          ; Load enemy X (ex)
  sub d                           ; A = ex - lx (C set if ex < lx, laser right)
  jr c, .laser_enemy_right        ; Laser right of enemy -> test (lx - ex) < ENEMY_HIT_W
  cp LASER_HIT_W                  ; ex >= lx: overlap iff (ex - lx) < LASER_HIT_W (5)
  jr nc, .laser_enemy_next        ; Separated horizontally -> next enemy
  jr .laser_enemy_hit             ; Hit!

.laser_enemy_right:
  neg                             ; A = lx - ex
  cp ENEMY_HIT_W                  ; Overlap iff (lx - ex) < ENEMY_HIT_W (13)
  jr nc, .laser_enemy_next        ; Separated horizontally -> next enemy

.laser_enemy_hit:
  or 1                            ; Force NZ flag (hit!)
  ld a, c                         ; A = hit enemy index (preserves NZ flag!)
  pop bc                          ; Restore caller's BC (preserves NZ flag!)
  ret                             ; Return NZ with A = enemy index

.laser_enemy_next:
  push de                         ; Preserve laser (D=lx, E=ly)
  ld de, ENEMY_SAT_STRIDE         ; 8 bytes (2 sprite layers per enemy)
  add ix, de                      ; Advance IX to next enemy's SAT pair
  pop de                          ; Restore laser (D=lx, E=ly)
  inc hl                          ; Advance HL to next enemy_state[i]
  inc c                           ; Next enemy index
  djnz .laser_enemy_loop          ; Test remaining enemies

  pop bc                          ; Restore caller's BC
  xor a                           ; Set Z flag (no collision)
  ret                             ; Return Z


; ==============================================================================
; Routine:      check_player_enemy_shot_collision
; Description:  Tests AABB overlap between the player's form-specific hitbox
;               (16x16 robot / 16x7 spaceship hull at +4 Y) and all active
;               ENEMY_SHOT_MAX enemy projectiles (2x2). On impact, hides the
;               hitting projectile and marks its slot inactive.
;
; Inputs:       player_state, sprite0_x/y, enemy_shot_active[0..N-1],
;               ENEMY_SHOT_SAT_BASE
; Outputs:      Z flag = Set (Z) if safe, Clear (NZ) if hit by an enemy shot
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
check_player_enemy_shot_collision:
  ; --- 1. Precompute Player Hitbox (D = X, E = screen Y, C = height) ---
  call get_player_hitbox          ; D = px, E = py, C = height (16 or 7)

  ; --- 2. Test Player Against All Active Enemy Shots ---
  ld ix, ENEMY_SHOT_SAT_BASE      ; IX = &sprite16_y (+4 bytes per shot)
  ld hl, enemy_shot_active        ; HL = &enemy_shot_active[0]
  ld b, ENEMY_SHOT_MAX            ; Number of enemy shot slots

.player_eshot_loop:
  ld a, (hl)                      ; Is shot slot active?
  or a                            ; ENEMY_SHOT_INACTIVE (0)?
  jr z, .player_eshot_next        ; Idle -> skip

  ; Vertical Overlap Check: compare A (shot screen Y) vs E (player screen Y)
  ld a, (ix + SAT_OFF_Y)          ; Load shot SAT Y
  inc a                           ; Convert to screen Y (0..191)
  sub e                           ; A = sy - py (C set if sy < py, shot above)
  jr c, .player_eshot_below       ; Shot above player -> test (py - sy) < ENEMY_SHOT_HIT_H
  cp c                            ; sy >= py: overlap iff (sy - py) < player height C
  jr nc, .player_eshot_next       ; Separated vertically -> next shot
  jr .player_eshot_check_x        ; Overlaps in Y -> check X

.player_eshot_below:
  neg                             ; A = py - sy
  cp ENEMY_SHOT_HIT_H             ; Overlap iff (py - sy) < 2
  jr nc, .player_eshot_next       ; Separated vertically -> next shot

  ; Horizontal Overlap Check: compare (ix + SAT_OFF_X) (shot X) vs D (player X)
.player_eshot_check_x:
  ld a, (ix + SAT_OFF_X)          ; Load shot X (sx)
  sub d                           ; A = sx - px (C set if sx < px, shot left)
  jr c, .player_eshot_right       ; Shot left of player -> test (px - sx) < ENEMY_SHOT_HIT_W
  cp PLAYER_HIT_W                 ; sx >= px: overlap iff (sx - px) < 16
  jr nc, .player_eshot_next       ; Separated horizontally -> next shot
  jr .player_eshot_hit            ; Hit!

.player_eshot_right:
  neg                             ; A = px - sx
  cp ENEMY_SHOT_HIT_W             ; Overlap iff (px - sx) < 2
  jr nc, .player_eshot_next       ; Separated horizontally -> next shot

.player_eshot_hit:
  ld (ix + SAT_OFF_Y), SPRITE_OFFSCREEN_Y ; Hide hitting projectile off-screen
  ld (hl), ENEMY_SHOT_INACTIVE    ; Free projectile slot
  or 1                            ; Force NZ (player hit!)
  ret                             ; Return NZ

.player_eshot_next:
  push de                         ; Preserve player (D=px, E=py)
  ld de, SAT_ENTRY_SIZE           ; 4 bytes per single-layer shot sprite
  add ix, de                      ; Advance IX to next shot SAT entry
  pop de                          ; Restore player (D=px, E=py)
  inc hl                          ; Advance HL to next enemy_shot_active[i]
  djnz .player_eshot_loop         ; Test remaining shot slots

  xor a                           ; No hit -> set Z flag
  ret                             ; Return Z
