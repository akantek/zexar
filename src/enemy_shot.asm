; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Shared Enemy Projectile Pool Configuration ---
ENEMY_SHOT_MAX:          equ 1       ; Max concurrent enemy shots (expandable for more cannons/enemies)
ENEMY_SHOT_SAT_BASE:     equ sprite16_y ; First enemy-shot SAT slot (Sprite 16..)
ENEMY_SHOT_INACTIVE:     equ 0       ; Slot is free (sprite hidden off-screen)
ENEMY_SHOT_DIR_RIGHT:    equ 1       ; Horizontal right (+ENEMY_SHOT_SPEED, 0)
ENEMY_SHOT_DIR_LEFT:     equ 2       ; Horizontal left  (-ENEMY_SHOT_SPEED, 0)
ENEMY_SHOT_DIR_UP_RIGHT: equ 3       ; Diagonal 45 deg up-right (+2, -2)
ENEMY_SHOT_DIR_UP_LEFT:  equ 4       ; Diagonal 45 deg up-left  (-2, -2)
ENEMY_SHOT_DIR_UP:       equ 5       ; Vertical 90 deg up       (0, -3)
ENEMY_SHOT_SPEED:        equ 3       ; Horizontal / vertical shot speed (3 px/frame)
ENEMY_SHOT_DIAG_SPEED:   equ 2       ; Diagonal shot speed per axis (2 px/frame ~ 2.83 px/f)
ENEMY_SHOT_HIT_W:        equ 2       ; 2x2 cannon_shoot width (px)
ENEMY_SHOT_HIT_H:        equ 2       ; 2x2 cannon_shoot height (px)


; ==============================================================================
; Routine:      reset_enemy_shots
; Description:  Marks all ENEMY_SHOT_MAX projectile slots inactive (0).
; Outputs:      enemy_shot_active[0..ENEMY_SHOT_MAX-1] = 0
; Destroys:     A, B, HL
; ==============================================================================
reset_enemy_shots:
  xor a                           ; A = ENEMY_SHOT_INACTIVE (0)
  ld hl, enemy_shot_active        ; Base of enemy shot state array
  ld b, ENEMY_SHOT_MAX            ; Number of projectile slots
.reset_enemy_shots_loop:
  ld (hl), a                      ; Mark slot free
  inc hl                          ; Next slot
  djnz .reset_enemy_shots_loop    ; Repeat for all slots
  ret                             ; Return to caller


; ==============================================================================
; Routine:      spawn_enemy_shot
; Description:  Spawns a cannon_shoot projectile into slot A if that slot is
;               currently inactive. No-op if the slot already has a visible
;               shot (enforcing one shot at a time per shooter).
; Inputs:
;   A = Projectile slot index (0..ENEMY_SHOT_MAX-1)
;   B = Direction (ENEMY_SHOT_DIR_RIGHT..ENEMY_SHOT_DIR_UP)
;   C = Sprite color (e.g. RED)
;   D = Initial X coordinate (0..255)
;   E = Initial SAT Y coordinate (screen_y - 1)
; Outputs:      Updates enemy_shot_active[A] and its shadow_sat entry if spawned
; Destroys:     A, HL (BC, DE preserved)
; ==============================================================================
spawn_enemy_shot:
  push de                         ; Save (D=spawn_x, E=spawn_sat_y)
  ld e, a                         ; DE = slot index
  ld d, 0
  ld hl, enemy_shot_active        ; Base of enemy_shot_active array
  add hl, de                      ; HL = &enemy_shot_active[slot]
  ld a, (hl)                      ; Check if slot is already active
  or a                            ; ENEMY_SHOT_INACTIVE (0)?
  jr nz, .spawn_enemy_shot_busy   ; Already visible -> do not spawn

  ld (hl), b                      ; Store active direction (1..5)

  ; Compute SAT entry address: ENEMY_SHOT_SAT_BASE + (slot * 4)
  ld a, e                         ; A = slot index
  add a, a                        ; * 2
  add a, a                        ; * 4 (SAT_ENTRY_SIZE)
  ld e, a                         ; DE = SAT byte offset
  ld hl, ENEMY_SHOT_SAT_BASE      ; Base of enemy shot SAT entries
  add hl, de                      ; HL = &spriteN_y

  pop de                          ; Restore (D=spawn_x, E=spawn_sat_y)
  ld (hl), e                      ; Byte 0: SAT Y
  inc hl
  ld (hl), d                      ; Byte 1: X
  inc hl
  ld (hl), SPRITE_CANNON_SHOOT    ; Byte 2: 2x2 cannon_shoot pattern
  inc hl
  ld (hl), c                      ; Byte 3: Color (e.g. RED)
  ret                             ; Return to caller

.spawn_enemy_shot_busy:
  pop de                          ; Restore stack balance
  ret                             ; Return without spawning


; ==============================================================================
; Routine:      move_enemy_shots
; Description:  Advances all active enemy projectile slots by looking up their
;               signed (dx, dy) velocity in enemy_shot_vel_table, hiding and
;               freeing any shot that exits SCREEN 2 or hits a TILE_SOLID tile.
;               Safe to call even while the player is dead.
; Inputs:       enemy_shot_active[0..ENEMY_SHOT_MAX-1], ENEMY_SHOT_SAT_BASE
; Outputs:      Updates enemy_shot_active and shadow_sat entries
; Destroys:     A, BC, DE, HL
; ==============================================================================
move_enemy_shots:
  ld hl, ENEMY_SHOT_SAT_BASE      ; First enemy shot SAT entry (sprite16_y)
  ld de, enemy_shot_active        ; First enemy shot state byte
  ld b, ENEMY_SHOT_MAX            ; Number of slots to update

.move_enemy_shots_loop:
  ld a, (de)                      ; Load slot state (0=idle, 1..5=direction)
  or a                            ; Active?
  jr z, .move_enemy_shots_next    ; Idle -> skip

  push bc                         ; Preserve loop counter B
  push de                         ; Preserve enemy_shot_active pointer
  push hl                         ; Preserve SAT entry base (&spriteN_y)

  ; Look up signed (dx, dy) from enemy_shot_vel_table[(dir - 1) * 2]
  dec a                           ; 0-based index (0..4)
  add a, a                        ; * 2 bytes per entry
  ld e, a
  ld d, 0
  ld hl, enemy_shot_vel_table
  add hl, de
  ld b, (hl)                      ; B = signed dx
  inc hl
  ld c, (hl)                      ; C = signed dy
  pop hl                          ; HL = &spriteN_y

  ; --- 1. Step Screen Y by Signed dy ---
  ld a, (hl)                      ; Load current shot SAT Y
  inc a                           ; Convert to screen Y (0..191)
  bit 7, c                        ; Moving up (dy < 0)?
  jr nz, .step_y_neg
  add a, c                        ; Moving level/down (dy >= 0)
  jr c, .despawn_shot             ; Overflow past 255 -> off-screen
  cp SCREEN_HEIGHT                ; Reached or passed Y = 192?
  jr nc, .despawn_shot            ; Yes -> off-screen
  jr .step_y_ok
.step_y_neg:
  add a, c                        ; Moving up: C clear if wrapped below 0
  jr nc, .despawn_shot            ; Exited top edge -> off-screen
.step_y_ok:
  ld e, a                         ; E = new screen Y (0..191)
  dec a                           ; Convert back to SAT Y (screen Y - 1)
  ld (hl), a                      ; Store updated shot SAT Y

  ; --- 2. Step Screen X by Signed dx ---
  inc hl                          ; HL = &spriteN_x
  bit 7, b                        ; Moving left (dx < 0)?
  ld a, (hl)                      ; Load current shot X (preserves Z flag)
  jr nz, .step_x_neg
  add a, b                        ; Moving level/right (dx >= 0)
  jr c, .despawn_shot_x           ; Exited right edge (> 255) -> off-screen
  jr .step_x_ok
.step_x_neg:
  add a, b                        ; Moving left: C clear if wrapped below 0
  jr nc, .despawn_shot_x          ; Exited left edge (< 0) -> off-screen
.step_x_ok:
  ld (hl), a                      ; Store updated shot X
  ld d, a                         ; D = new X (0..255), E = new screen Y (0..191)
  dec hl                          ; Restore HL = &spriteN_y

  ; --- 3. Test 2x2 Shot Box Against TILE_SOLID (Ignores TILE_LETHAL) ---
  push hl                         ; Save &spriteN_y across solid check
  call .check_shot_solid          ; Z = clear, NZ = hit TILE_SOLID
  pop hl                          ; Restore &spriteN_y (flags untouched)
  pop de                          ; Restore enemy_shot_active pointer (flags untouched)
  pop bc                          ; Restore loop counter B (flags untouched)
  jr z, .move_enemy_shots_next    ; Clear -> keep flying
  jr .hide_shot                   ; Hit wall -> hide & free slot

.despawn_shot_x:
  dec hl                          ; Restore HL = &spriteN_y
.despawn_shot:
  pop de                          ; Restore enemy_shot_active pointer
  pop bc                          ; Restore loop counter B
.hide_shot:
  ld (hl), SPRITE_OFFSCREEN_Y     ; Hide sprite off-screen without SAT $D0 stop
  xor a                           ; A = ENEMY_SHOT_INACTIVE (0)
  ld (de), a                      ; Mark shot slot free

.move_enemy_shots_next:
  inc hl                          ; Advance HL by SAT_ENTRY_SIZE (4 bytes)
  inc hl
  inc hl
  inc hl
  inc de                          ; Advance DE to next active flag
  djnz .move_enemy_shots_loop     ; Repeat for all ENEMY_SHOT_MAX slots
  ret                             ; Return to caller

; Internal helper: tests the 4 corners of the 2x2 projectile at (D=X, E=screenY)
; against TILE_SOLID ($01), safely skipping off-screen edge corners.
; Outputs: Z = clear, NZ = hit TILE_SOLID
; Destroys: A, DE, HL (preserves BC)
.check_shot_solid:
  push bc                         ; Preserve caller's BC
  ld b, d                         ; B = shot base X
  ld c, e                         ; C = shot base screen Y
  ld hl, enemy_shot_corners       ; (dx, dy) 4-corner table

.check_shot_solid_loop:
  ld a, (hl)                      ; Read dx (or $FF sentinel)
  cp $FF                          ; End of table?
  jr z, .check_shot_solid_clear   ; All 4 corners clear -> return Z
  inc hl
  add a, b                        ; Sample X = base_x + dx
  jr c, .check_shot_solid_skip    ; Wrapped past X = 255 -> skip
  ld d, a
  ld a, (hl)                      ; Read dy
  inc hl
  add a, c                        ; Sample Y = base_y + dy
  cp SCREEN_HEIGHT                ; Past bottom of screen?
  jr nc, .check_shot_solid_loop   ; Off-screen -> skip
  ld e, a

  push hl                         ; Save table pointer
  call is_pixel_solid             ; Read collision_map flag (preserves BC)
  pop hl
  cp TILE_SOLID                   ; Only solid tiles ($01) stop the projectile
  jr nz, .check_shot_solid_loop   ; Passable ($00) or lethal ($02) -> continue

  pop bc                          ; Solid tile hit -> restore BC
  or a                            ; A == TILE_SOLID ($01) -> set NZ
  ret

.check_shot_solid_skip:
  inc hl                          ; Skip dy for out-of-bounds corner
  jr .check_shot_solid_loop

.check_shot_solid_clear:
  pop bc                          ; Restore BC (Z flag still set from cp $FF)
  ret


; Signed (dx, dy) velocity table indexed by (ENEMY_SHOT_DIR_* - 1)
enemy_shot_vel_table:
  defb  ENEMY_SHOT_SPEED,      0                      ; 1: DIR_RIGHT    (+3,  0)
  defb -ENEMY_SHOT_SPEED,      0                      ; 2: DIR_LEFT     (-3,  0)
  defb  ENEMY_SHOT_DIAG_SPEED, -ENEMY_SHOT_DIAG_SPEED ; 3: DIR_UP_RIGHT (+2, -2)
  defb -ENEMY_SHOT_DIAG_SPEED, -ENEMY_SHOT_DIAG_SPEED ; 4: DIR_UP_LEFT  (-2, -2)
  defb  0,                     -ENEMY_SHOT_SPEED      ; 5: DIR_UP       ( 0, -3)

; 4-corner offsets (dx, dy) for the 2x2 cannon_shoot sprite
enemy_shot_corners:
  defb 0,                    0                    ; Top-left
  defb ENEMY_SHOT_HIT_W - 1, 0                    ; Top-right
  defb 0,                    ENEMY_SHOT_HIT_H - 1 ; Bottom-left
  defb ENEMY_SHOT_HIT_W - 1, ENEMY_SHOT_HIT_H - 1 ; Bottom-right
  defb $FF                                        ; End-of-table sentinel
