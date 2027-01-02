; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Player Laser Configuration ---
PLAYER_MAX_LASERS:       equ 4    ; Max concurrent player lasers (Sprites 2..5)
LASER_INACTIVE:          equ 0    ; Slot is free (sprite hidden off-screen)
LASER_DIR_RIGHT:         equ 1    ; Active laser flying right (+LASER_SPEED)
LASER_DIR_LEFT:          equ 2    ; Active laser flying left  (-LASER_SPEED)
LASER_OFFSET_X_RIGHT:    equ 12   ; Spawn X offset when firing right
LASER_OFFSET_X_LEFT:     equ 0    ; Spawn X offset when firing left (safe at X = 0)
LASER_OFFSET_Y:          equ 6    ; Spawn Y offset from player sprite Y
LASER_SPEED:             equ 4    ; Horizontal laser speed (4 px/frame)
LASER_FIRE_COOLDOWN:     equ 8    ; Min frames between shots while a laser is visible


; ==============================================================================
; Routine:      move_player_lasers
; Description:  Advances all 4 player laser sprite slots (Sprites 2..5 in
;               shadow_sat) by LASER_SPEED (4 px/frame) in their stored
;               direction (1 = right, 2 = left), hiding and freeing any bolt
;               that exits SCREEN 2, hits a solid tile, or hits a stage sprite
;               target (via laser_hit_handler). Also updates the 8-frame inter-shot
;               cooldown (cleared immediately when no bolts remain visible).
;               Safe to call even while the player is dead.
; Inputs:       player_laser_active[0..3], player_laser_cooldown,
;               laser_hit_handler, sprite2..5
; Outputs:      Updates player_laser_active[0..3], player_laser_cooldown, and
;               sprite2..sprite5 entries in shadow_sat
; Destroys:     A, BC, DE, HL
; ==============================================================================
move_player_lasers:
  ; --- 1. Advance All 4 Active Laser Slots & Track If Any Remain Visible ---
  ld hl, sprite2_y                ; First laser SAT entry (Sprites 2..5)
  ld de, player_laser_active      ; First laser state byte (0=idle, 1=right, 2=left)
  ld b, PLAYER_MAX_LASERS         ; 4 laser slots
  ld c, 0                         ; C = 1 if any laser stays visible

.update_laser_step_loop:
  ld a, (de)                      ; Load slot state (0=idle, 1=right, 2=left)
  or a                            ; Is this laser slot active?
  jr z, .update_laser_step_next   ; Idle -> skip

  inc hl                          ; HL = &spriteN_x
  cp LASER_DIR_LEFT               ; Flying left?
  ld a, (hl)                      ; Load current laser X (preserves Z flag)
  jr z, .update_laser_move_left   ; Yes -> step left by -LASER_SPEED

  add a, LASER_SPEED              ; Flying right -> +4 px (C = passed X=255)
  jr c, .update_laser_despawn     ; Exited SCREEN 2 right edge -> hide & free
  jr .update_laser_store_x        ; Store updated X

.update_laser_move_left:
  sub LASER_SPEED                 ; Flying left -> -4 px (C = passed X=0)
  jr c, .update_laser_despawn     ; Exited SCREEN 2 left edge -> hide & free

.update_laser_store_x:
  ld (hl), a                      ; Store updated laser X in shadow_sat
  dec hl                          ; Restore HL = &spriteN_y
  push hl                         ; Save SAT entry pointer
  push de                         ; Save player_laser_active pointer
  ld d, a                         ; D = updated laser X
  ld e, (hl)                      ; E = laser SAT Y
  push de                         ; Save (laser_x, laser_sat_y) for enemy check
  call check_laser_collision      ; Z = clear, NZ = tile hit (A = SOLID/LETHAL/WEAK)
  pop de                          ; Restore (D=laser_x, E=laser_sat_y) (flags & A intact)
  jr z, .update_laser_check_enemy ; Clear -> check enemy collision
  cp TILE_LETHAL                  ; Hit the lethal cannon tiles?
  jr nz, .update_laser_check_weak
  call hit_cannon                 ; Yes -> flash/explode cannon (preserves BC)
  jr .update_laser_pop_hit
.update_laser_check_weak:
  cp TILE_WEAK                    ; Hit a boss weak tile?
  jr nz, .update_laser_pop_hit    ; Solid or non-weak tile -> despawn laser
  ld a, BOSS_HOOK_HIT             ; Dispatch active stage's TILE_WEAK boss hit hook
  call call_boss_hook             ; Damage/flash/defeat active boss (preserves BC, DE)
  jr .update_laser_pop_hit        ; Despawn laser (solid, lethal & weak all stop bolts)

.update_laser_check_enemy:
  call call_laser_hit_handler     ; Test stage sprite targets (preserves BC; NZ = hit)
  jr z, .update_laser_clear       ; No hit -> keep laser flying
.update_laser_pop_hit:
  pop de                          ; Restore player_laser_active pointer
  pop hl                          ; Restore SAT entry pointer
  jr .update_laser_hit_solid      ; Hide laser & free slot
.update_laser_clear:
  pop de                          ; Restore player_laser_active pointer
  pop hl                          ; Restore SAT entry pointer
  ld c, 1                         ; At least one laser is still visible on screen
  jr .update_laser_step_next      ; Continue to next slot

.update_laser_despawn:
  dec hl                          ; Restore HL = &spriteN_y
.update_laser_hit_solid:
  ld (hl), SPRITE_OFFSCREEN_Y     ; Hide sprite off-screen without SAT $D0 stop
  xor a                           ; A = LASER_INACTIVE (0)
  ld (de), a                      ; Mark laser slot free for next shot

.update_laser_step_next:
  inc hl                          ; Advance HL by SAT_ENTRY_SIZE (4 bytes)
  inc hl
  inc hl
  inc hl
  inc de                          ; Advance DE to next active flag
  djnz .update_laser_step_loop    ; Repeat for all 4 laser slots

  ; --- 2. Update Cooldown (Only Applies While Any Laser Is Still Visible) ---
  ld a, c                         ; Was any laser still active after stepping?
  or a                            ; Test C (0 = none visible, 1 = at least one)
  jr nz, .update_laser_tick_cd    ; Visible -> decrement 8-frame cooldown

  xor a                           ; No lasers visible -> clear cooldown immediately
  ld (player_laser_cooldown), a   ; Player may fire again at any time
  ret                             ; Return to caller

.update_laser_tick_cd:
  ld hl, player_laser_cooldown    ; Point to inter-shot cooldown counter
  ld a, (hl)                      ; Load remaining cooldown frames
  or a                            ; Already at 0?
  ret z                           ; Yes -> firing allowed
  dec (hl)                        ; Decrement cooldown by 1 frame
  ret                             ; Return to caller


; ==============================================================================
; Routine:      call_laser_hit_handler
; Description:  Indirectly invokes the active stage's laser sprite-hit callback
;               stored in (laser_hit_handler). Returns Z (miss) immediately if
;               the pointer is 0.
; Inputs:       D = Laser X coordinate (0..255)
;               E = Laser SAT Y coordinate (actual_y - 1)
;               (laser_hit_handler) = Stage callback address (or 0 for none)
; Outputs:      Z flag = Set (Z) if no hit, Clear (NZ) if target hit & handled
; Destroys:     A, DE, HL, IX (BC preserved by contract)
; ==============================================================================
call_laser_hit_handler:
  ld hl, (laser_hit_handler)      ; Load per-stage sprite-hit callback
  ld a, h
  or l                            ; Pointer == 0?
  ret z                           ; None registered -> return Z (miss)
  jp (hl)                         ; Tail-call stage handler (D=X, E=SAT Y, BC preserved)


; ==============================================================================
; Routine:      call_boss_hook
; Description:  Dispatches hook offset A (BOSS_HOOK_HIT=0, BEFORE_SCROLL=2,
;               AFTER_SCROLL=4) through the active stage's ROM hook table at
;               (boss_hooks_ptr). No-ops cleanly if boss_hooks_ptr == 0 or if
;               the selected entry is $0000.
; Inputs:       A = byte offset in hook table (0, 2, or 4)
;               (boss_hooks_ptr) = pointer to 3-entry hook table (or 0)
; Destroys:     A, HL (BC, DE preserved by dispatcher; hook contract applies)
; ==============================================================================
call_boss_hook:
  ld hl, (boss_hooks_ptr)         ; Load active stage's boss hook table pointer
  push de                         ; Preserve caller's DE
  ld e, a                         ; Save hook table byte offset in E
  ld a, h
  or l                            ; Table pointer == 0?
  jr z, .call_boss_hook_none      ; None registered -> no-op
  ld d, 0
  add hl, de                      ; HL = &hook_table[offset]
  ld e, (hl)                      ; Read handler address low byte
  inc hl
  ld d, (hl)                      ; Read handler address high byte
  ld a, d
  or e                            ; Hook entry == 0?
  jr z, .call_boss_hook_none      ; No hook for this slot -> no-op
  ex de, hl                       ; HL = target handler address
  pop de                          ; Restore caller's DE
  jp (hl)                         ; Tail-call boss hook (BC, DE preserved)
.call_boss_hook_none:
  pop de                          ; Restore caller's DE
  ret


; ==============================================================================
; Routine:      fire_player_laser
; Description:  On a fresh SPACE press (and when player_laser_cooldown == 0),
;               spawns a LIGHT_BLUE laser into the first free slot (Sprites
;               2..5): spaceship always fires right from (X + 12, Y + 6);
;               robot and transforming states follow player_facing (right from
;               X + 12, left from X + 0).
; Inputs:       curr_keys, prev_keys, player_state, player_facing,
;               player_laser_cooldown
; Outputs:      Updates player_laser_active[0..3], player_laser_cooldown, and
;               the spawned spriteN entry in shadow_sat
; Destroys:     A, BC, DE, HL
; ==============================================================================
fire_player_laser:
  ; --- 1. Respect Inter-Shot Cooldown ---
  ld a, (player_laser_cooldown)   ; Load remaining cooldown frames
  or a                            ; Still cooling down?
  ret nz                          ; Yes -> wait before allowing next shot

  ; --- 2. Fire on Fresh SPACE Press (0 now, 1 last frame) ---
  ld a, (curr_keys)               ; Load current frame keypad state
  bit KEY_SPACE_BIT, a            ; Is SPACE pressed this frame (Z = pressed)?
  ret nz                          ; Not pressed -> done
  ld a, (prev_keys)               ; Load previous frame keypad state
  bit KEY_SPACE_BIT, a            ; Was SPACE already held last frame (Z = held)?
  ret z                           ; Still held -> wait for release before firing

  ; --- 3. Spawn Into First Free Laser Slot (Sprites 2..5) ---
  ld hl, sprite2_y                ; First laser SAT entry
  ld de, player_laser_active      ; First laser state byte
  ld b, PLAYER_MAX_LASERS         ; Search all 4 slots

.update_laser_find_free:
  ld a, (de)                      ; Is this slot free?
  or a                            ; Test active flag
  jr z, .spawn_laser_slot         ; Free -> spawn laser here & return
  inc hl                          ; Advance HL by SAT_ENTRY_SIZE (4 bytes)
  inc hl
  inc hl
  inc hl
  inc de                          ; Advance DE to next active flag
  djnz .update_laser_find_free    ; Keep searching remaining slots
  ret                             ; All 4 slots active -> ignore trigger

; Internal helper: spawns a LIGHT_BLUE laser into the given free SAT slot
; using the player's current form/direction and arms the 8-frame cooldown.
; Inputs:   HL = pointer to SAT entry (spriteN_y), DE = pointer to state byte
; Destroys: A, B, HL
.spawn_laser_slot:
  ld a, (sprite0_y)               ; Load current player SAT Y (screen Y - 1)
  add a, LASER_OFFSET_Y           ; Laser SAT Y = player SAT Y + 6 (screen Y + 6)
  ld (hl), a                      ; Store Sprite Y in shadow_sat
  inc hl                          ; HL = &spriteN_x

  ; Spaceship always fires right; robot and transforming respect player_facing
  ld a, (player_state)            ; Load current player state
  cp PLAYER_STATE_SPACESHIP       ; In spaceship form?
  jr z, .spawn_laser_right        ; Yes -> always fire right
  ld a, (player_facing)           ; Robot or transforming -> check facing direction
  cp PLAYER_FACING_LEFT           ; Facing left?
  jr z, .spawn_laser_left         ; Yes -> spawn moving left

.spawn_laser_right:
  ld a, (sprite0_x)               ; Load current player X (0..240)
  add a, LASER_OFFSET_X_RIGHT     ; Spawn X = player X + 12 (12..252)
  ld (hl), a                      ; Store Sprite X in shadow_sat
  ld a, LASER_DIR_RIGHT           ; Direction: flying right (1)
  jr .spawn_laser_finish          ; Store direction, pattern, color & cooldown

.spawn_laser_left:
  ld a, (sprite0_x)               ; Load current player X (0..240)
  add a, LASER_OFFSET_X_LEFT      ; Spawn X = player X + 0 (safe at X = 0)
  ld (hl), a                      ; Store Sprite X in shadow_sat
  ld a, LASER_DIR_LEFT            ; Direction: flying left (2)

.spawn_laser_finish:
  ; Cancel spawn if the laser starts inside a solid tile (e.g. flush against wall)
  ld b, a                         ; Preserve direction in B (check_laser_collision keeps BC)
  push de                         ; Save player_laser_active pointer
  push hl                         ; Save HL = &spriteN_x
  ld d, (hl)                      ; D = spawn X
  dec hl                          ; HL = &spriteN_y
  ld e, (hl)                      ; E = spawn SAT Y
  call check_laser_collision      ; Already inside a solid tile? (preserves BC)
  pop hl                          ; Restore HL = &spriteN_x (flags untouched)
  pop de                          ; Restore player_laser_active pointer (flags untouched)
  jr z, .spawn_laser_commit       ; Clear -> activate laser
  dec hl                          ; HL = &spriteN_y
  ld (hl), SPRITE_OFFSCREEN_Y     ; Hide sprite off-screen
  ret                             ; Do not activate slot

.spawn_laser_commit:
  ld a, b                         ; Restore direction (1=right, 2=left)
  ld (de), a                      ; Save active direction (1=right, 2=left) in RAM
  inc hl                          ; HL = &spriteN_pat
  ld (hl), SPRITE_LASER           ; Store 5x2 laser sprite pattern
  inc hl                          ; HL = &spriteN_color
  ld (hl), LIGHT_BLUE             ; Store LIGHT_BLUE color
  ld a, LASER_FIRE_COOLDOWN       ; Arm 8-frame wait while another laser is visible
  ld (player_laser_cooldown), a   ; Store cooldown timer in RAM
  ret                             ; Visible on next VBlank at spawn position
