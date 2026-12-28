; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Shared Enemy Projectile Pool Configuration ---
ENEMY_SHOT_MAX:       equ 1       ; Max concurrent enemy shots (expandable for more cannons/enemies)
ENEMY_SHOT_SAT_BASE:  equ sprite16_y ; First enemy-shot SAT slot (Sprite 16..)
ENEMY_SHOT_INACTIVE:  equ 0       ; Slot is free (sprite hidden off-screen)
ENEMY_SHOT_DIR_RIGHT: equ 1       ; Active shot flying right (+ENEMY_SHOT_SPEED)
ENEMY_SHOT_DIR_LEFT:  equ 2       ; Active shot flying left  (-ENEMY_SHOT_SPEED)
ENEMY_SHOT_SPEED:     equ 3       ; Horizontal shot speed (3 px/frame)
ENEMY_SHOT_HIT_W:     equ 2       ; 2x2 cannon_shoot width (px)
ENEMY_SHOT_HIT_H:     equ 2       ; 2x2 cannon_shoot height (px)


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
;   B = Direction (ENEMY_SHOT_DIR_RIGHT = 1, ENEMY_SHOT_DIR_LEFT = 2)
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

  ld (hl), b                      ; Store active direction (1=right, 2=left)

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
; Description:  Advances all active enemy projectile slots by ENEMY_SHOT_SPEED
;               (3 px/frame) in their stored direction, hiding and freeing any
;               shot that exits SCREEN 2 (< 0 or > 255) or hits a TILE_SOLID
;               tile. Safe to call even while the player is dead.
; Inputs:       enemy_shot_active[0..ENEMY_SHOT_MAX-1], ENEMY_SHOT_SAT_BASE
; Outputs:      Updates enemy_shot_active and shadow_sat entries
; Destroys:     A, BC, DE, HL
; ==============================================================================
move_enemy_shots:
  ld hl, ENEMY_SHOT_SAT_BASE      ; First enemy shot SAT entry (sprite16_y)
  ld de, enemy_shot_active        ; First enemy shot state byte
  ld b, ENEMY_SHOT_MAX            ; Number of slots to update

.move_enemy_shots_loop:
  ld a, (de)                      ; Load slot state (0=idle, 1=right, 2=left)
  or a                            ; Active?
  jr z, .move_enemy_shots_next    ; Idle -> skip

  inc hl                          ; HL = &spriteN_x
  cp ENEMY_SHOT_DIR_LEFT          ; Flying left?
  ld a, (hl)                      ; Load current shot X (preserves Z flag)
  jr z, .move_enemy_shots_left    ; Yes -> step left

  add a, ENEMY_SHOT_SPEED         ; Flying right -> +3 px (C = exited X=255)
  jr c, .move_enemy_shots_despawn ; Exited right edge -> hide & free
  ld c, 1                         ; Leading edge X offset = +1 (right pixel of 2x2)
  jr .move_enemy_shots_check_wall ; Store X and test solid tile

.move_enemy_shots_left:
  sub ENEMY_SHOT_SPEED            ; Flying left -> -3 px (C = exited X=0)
  jr c, .move_enemy_shots_despawn ; Exited left edge -> hide & free
  ld c, 0                         ; Leading edge X offset = 0 (left pixel of 2x2)

.move_enemy_shots_check_wall:
  ld (hl), a                      ; Store updated shot X in shadow_sat
  dec hl                          ; Restore HL = &spriteN_y
  push hl                         ; Save SAT entry pointer
  push de                         ; Save enemy_shot_active pointer

  ; Test leading edge against TILE_SOLID (ignore TILE_LETHAL so cannon doesn't block own shot)
  add a, c                        ; Sample X = shot_x + (1 if right else 0)
  jr c, .move_enemy_shots_clear   ; Right pixel off-screen (X=255) -> safe until next step
  ld d, a                         ; D = sample pixel X
  ld a, (hl)                      ; Load shot SAT Y
  inc a                           ; Convert to screen Y (0..191)
  ld e, a                         ; E = top pixel Y
  call is_pixel_solid             ; Read collision_map flag (preserves BC, DE)
  cp TILE_SOLID                   ; Hit a solid tile ($01)?
  jr z, .move_enemy_shots_hit_wall ; Yes -> despawn

  ; Check bottom pixel (Y + 1) only if it crosses into the next 8px tile row
  ld a, e                         ; A = top pixel Y
  and $07                         ; Bottom row of an 8x8 tile (row 7)?
  cp 7
  jr nz, .move_enemy_shots_clear  ; Same tile row -> already checked
  inc e                           ; E = bottom pixel Y (Y + 1)
  ld a, e
  cp SCREEN_HEIGHT                ; Below screen?
  jr nc, .move_enemy_shots_clear
  call is_pixel_solid             ; Read collision_map flag at (D, Y+1)
  cp TILE_SOLID                   ; Hit a solid tile?
  jr z, .move_enemy_shots_hit_wall ; Yes -> despawn

.move_enemy_shots_clear:
  pop de                          ; Restore enemy_shot_active pointer
  pop hl                          ; Restore SAT entry pointer
  jr .move_enemy_shots_next       ; Keep flying

.move_enemy_shots_hit_wall:
  pop de                          ; Restore enemy_shot_active pointer
  pop hl                          ; Restore SAT entry pointer
  jr .move_enemy_shots_hide       ; Hide & free slot

.move_enemy_shots_despawn:
  dec hl                          ; Restore HL = &spriteN_y
.move_enemy_shots_hide:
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
