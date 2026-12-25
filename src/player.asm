; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Player States & Transformation Durations (Frames at 60 Hz) ---
PLAYER_STATE_ROBOT:      equ 0    ; Walking robot form
PLAYER_STATE_TO_SHIP:    equ 1    ; Transforming robot -> spaceship
PLAYER_STATE_SPACESHIP:  equ 2    ; Flying spaceship form (no horizontal mirroring)
PLAYER_STATE_TO_ROBOT:   equ 3    ; Transforming spaceship -> robot

TRANSFORM_TO_SHIP_STEP:  equ 8    ; Frames on transformer1 (then 8 on transformer2)
TRANSFORM_TO_SHIP_DONE:  equ 16   ; Total frames to reach spaceship
TRANSFORM_TO_ROBOT_STEP: equ 4    ; Frames on transformer2 (then 4 on transformer1)
TRANSFORM_TO_ROBOT_DONE: equ 8    ; Total frames to return to robot

; --- Movement Speeds (Pixels per Frame) ---
PLAYER_SPEED_ROBOT:      equ 1    ; Robot / transforming speed (1 px/frame)
PLAYER_SPEED_SPACESHIP:  equ 2    ; Spaceship speed (2 px/frame = 2x faster)

; --- Robot Walk Animation Timing ---
PLAYER_ANIM_DELAY:       equ 8    ; Frames to wait before advancing pattern
PLAYER_ANIM_FRAMES:      equ 6    ; Ping-pong walk cycle: ZEXAR1->2->3->4->3->2
PLAYER_ANIM_CYCLE_LEN:   equ PLAYER_ANIM_FRAMES * PLAYER_ANIM_DELAY

; --- Player Facing Directions ---
PLAYER_FACING_RIGHT:     equ 0    ; Facing right (default; spaceship always fires right)
PLAYER_FACING_LEFT:      equ 1    ; Facing left (robot / transforming from left)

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

; --- Player Gravity Configuration ---
PLAYER_GRAVITY_SPEED:    equ 8    ; Robot falls up to 8 px/frame until hitting solid ground


; ==============================================================================
; Routine:      move_player
; Description:  Reads curr_keys/prev_keys (updated by poll_keypad), handles
;               SHIFT-triggered robot <-> spaceship transformations, and updates
;               both stacked player sprites (Sprite 0 and Sprite 1) in
;               shadow_sat for 8-way movement, collision checks, and robot walk
;               animation (ZEXAR1->2->3->4->3->2). Spaceship mode moves 2x
;               faster (2 px/frame) and keeps its right-facing pattern when
;               moving left. Opposing inputs on the same axis cancel out.
; Inputs:       curr_keys, prev_keys updated by poll_keypad this frame
; Outputs:      Updates player_state/timers and sprite0/sprite1 in shadow_sat
; Destroys:     A, BC, DE, HL
; ==============================================================================
move_player:
  ld a, (curr_keys)               ; Load current frame keypad state (0 = pressed)
  ld b, a                         ; Save current key state in B (preserved)
  ld a, (prev_keys)               ; Load previous frame keypad state
  ld c, a                         ; C = previous frame key state for edge detect

  ; --- 1. Handle SHIFT Transformation State Machine (Preserves B) ---
  call .move_player_transform     ; Advance active transform or start on SHIFT edge

  ; --- 2. Vertical Axis (Ignore if Both UP and DOWN are Pressed) ---
  bit KEY_UP_BIT, b               ; Test Up Arrow bit (Z = pressed)
  jr nz, .move_player_check_down  ; Up not pressed -> check if only Down is pressed
  bit KEY_DOWN_BIT, b             ; Up is pressed -> check if Down is also pressed
  jr z, .move_player_horizontal   ; Both Up + Down pressed -> ignore vertical input
  ld a, -1                        ; Delta = -1 pixel per step (move up)
  call .move_player_step_y        ; Move 1 px (robot) or 2 px (spaceship)
  jr .move_player_horizontal      ; Up handled; proceed to horizontal axis

.move_player_check_down:
  bit KEY_DOWN_BIT, b             ; Up not pressed; test Down Arrow bit (Z = pressed)
  jr nz, .move_player_horizontal  ; Neither Up nor Down pressed -> check horizontal
  ld a, 1                         ; Delta = +1 pixel per step (move down)
  call .move_player_step_y        ; Move 1 px (robot) or 2 px (spaceship)

.move_player_horizontal:
  ; --- 3. Horizontal Axis (Ignore if Both LEFT and RIGHT are Pressed) ---
  bit KEY_LEFT_BIT, b             ; Test Left Arrow bit (Z = pressed)
  jr nz, .move_player_check_right ; Left not pressed -> check if only Right is pressed
  bit KEY_RIGHT_BIT, b            ; Left is pressed -> check if Right is also pressed
  ret z                           ; Both Left + Right pressed -> ignore horizontal

  ld a, (player_state)            ; Load current player state
  or a                            ; Is player in PLAYER_STATE_ROBOT (0)?
  jr nz, .move_player_left_move   ; Spaceship/transforming -> do not mirror/animate
  ld a, PLAYER_FACING_LEFT        ; Record left facing for laser firing
  ld (player_facing), a           ; Store facing direction in RAM
  ld hl, player_left_anim_table   ; Point to left-facing 6-step ping-pong table
  call step_player_walk_anim      ; Advance 8-frame counter & update patterns

.move_player_left_move:
  ld a, -1                        ; Delta = -1 pixel per step (move left)
  jp .move_player_step_x          ; Move 1 px (robot) or 2 px (spaceship) & return

.move_player_check_right:
  bit KEY_RIGHT_BIT, b            ; Left not pressed; test Right Arrow (Z = pressed)
  ret nz                          ; Neither Left nor Right pressed -> return

  ld a, (player_state)            ; Load current player state
  or a                            ; Is player in PLAYER_STATE_ROBOT (0)?
  jr nz, .move_player_right_move  ; Spaceship/transforming -> keep current pattern
  xor a                           ; A = PLAYER_FACING_RIGHT (0)
  ld (player_facing), a           ; Store facing direction in RAM
  ld hl, player_right_anim_table  ; Point to right-facing 6-step ping-pong table
  call step_player_walk_anim      ; Advance 8-frame counter & update patterns

.move_player_right_move:
  ld a, 1                         ; Delta = +1 pixel per step (move right)
  jp .move_player_step_x          ; Move 1 px (robot) or 2 px (spaceship) & return

; ==============================================================================
; Routine:      get_player_speed
; Description:  Returns movement step count in B (2 px/frame in spaceship mode,
;               1 px/frame in robot or transforming states).
; Outputs:      B = pixels per frame (1 or 2)
; Destroys:     A, B (preserves C, DE, HL)
; ==============================================================================
get_player_speed:
  ld b, PLAYER_SPEED_ROBOT        ; Default speed: 1 pixel per frame
  ld a, (player_state)            ; Load current player form/state
  cp PLAYER_STATE_SPACESHIP       ; In spaceship mode?
  ret nz                          ; Robot or transforming -> keep 1 px/frame
  ld b, PLAYER_SPEED_SPACESHIP    ; Spaceship mode -> 2 pixels per frame
  ret                             ; Return with B = step count

; Internal helper: steps player vertically by A (-1 or +1), repeating per speed
; so spaceship stops flush against walls and screen edges without tunneling.
; Inputs:   A = per-step Y delta (-1 = up, +1 = down), B = keypad bitmask
; Destroys: A, C, DE, HL (preserves B)
.move_player_step_y:
  push bc                         ; Preserve caller's keypad bitmask in B
  ld c, a                         ; C = per-step Y delta (-1 or +1)
  call get_player_speed           ; B = step count (1 = robot, 2 = spaceship)
.move_player_step_y_loop:
  ld a, (sprite0_x)               ; Load current X coordinate
  ld d, a                         ; D = candidate X (unchanged)
  ld a, (sprite0_y)               ; Load current SAT Y coordinate
  add a, c                        ; Candidate SAT Y = Y + delta
  ld e, a                         ; E = candidate SAT Y for collision check
  inc a                           ; Convert to candidate screen Y (0..191; $FF -> 0)
  ld hl, player_min_y             ; Point to active stage's top playfield boundary
  cp (hl)                         ; Is candidate screen Y < player_min_y?
  jr c, .move_player_step_y_done  ; Above top boundary -> stop flush at player_min_y
  call check_sprite_collision     ; Check screen bounds & solid tiles (preserves BC)
  jr nz, .move_player_step_y_done ; Blocked (NZ) -> stop flush at previous Y
  ld a, (sprite0_y)               ; Reload current SAT Y (DE destroyed by collision)
  add a, c                        ; A = accepted candidate SAT Y
  ld (sprite0_y), a               ; Update Sprite 0 (armor layer) Y in shadow_sat
  ld (sprite1_y), a               ; Update Sprite 1 (trim layer) Y in shadow_sat
  djnz .move_player_step_y_loop   ; Repeat for remaining pixels this frame
.move_player_step_y_done:
  pop bc                          ; Restore caller's keypad bitmask in B
  ret                             ; Return to move_player

; Internal helper: steps player horizontally by A (-1 or +1), repeating per speed
; so spaceship stops flush against walls and screen edges without tunneling.
; Inputs:   A = per-step X delta (-1 = left, +1 = right)
; Destroys: A, BC, DE, HL
.move_player_step_x:
  ld c, a                         ; C = per-step X delta (-1 or +1)
  call get_player_speed           ; B = step count (1 = robot, 2 = spaceship)
.move_player_step_x_loop:
  ld a, (sprite0_y)               ; Load current (or newly updated) SAT Y
  ld e, a                         ; E = candidate SAT Y (unchanged)
  ld a, (sprite0_x)               ; Load current X coordinate
  add a, c                        ; Candidate X = X + delta
  ld d, a                         ; D = candidate X for collision check
  call check_sprite_collision     ; Check screen bounds & solid tiles (preserves BC)
  ret nz                          ; Blocked (NZ) -> stop flush at previous X
  ld a, (sprite0_x)               ; Reload current X (DE destroyed by collision)
  add a, c                        ; A = accepted candidate X
  ld (sprite0_x), a               ; Update Sprite 0 (armor layer) X in shadow_sat
  ld (sprite1_x), a               ; Update Sprite 1 (trim layer) X in shadow_sat
  djnz .move_player_step_x_loop   ; Repeat for remaining pixels this frame
  ret                             ; Return to caller

; Internal helper: handles SHIFT edge triggers and transformation timers.
; Inputs:   B = current key state, C = previous key state
; Destroys: A (preserves B)
.move_player_transform:
  ld a, (player_state)            ; Load current player state (0..3)
  cp PLAYER_STATE_ROBOT           ; In robot mode?
  jr z, .move_player_tx_robot     ; Yes -> check SHIFT to start robot->ship
  cp PLAYER_STATE_SPACESHIP       ; In spaceship mode?
  jr z, .move_player_tx_ship      ; Yes -> check SHIFT to start ship->robot
  jp tick_player_transform        ; Mid-transform -> advance active timer

.move_player_tx_robot:
  ; Start robot -> spaceship transform on fresh SHIFT press (0 now, 1 before)
  bit KEY_SHIFT_BIT, b            ; Is SHIFT pressed this frame (Z = pressed)?
  ret nz                          ; Not pressed -> stay in robot mode
  bit KEY_SHIFT_BIT, c            ; Was SHIFT already held last frame (Z = held)?
  ret z                           ; Still held -> ignore until released & pressed again
  jp start_player_to_ship         ; Begin 8+8 frame robot->spaceship transform

.move_player_tx_ship:
  ; Start spaceship -> robot transform on fresh SHIFT press (0 now, 1 before)
  bit KEY_SHIFT_BIT, b            ; Is SHIFT pressed this frame (Z = pressed)?
  ret nz                          ; Not pressed -> stay in spaceship mode
  bit KEY_SHIFT_BIT, c            ; Was SHIFT already held last frame (Z = held)?
  ret z                           ; Still held -> ignore until released & pressed again
  jp start_player_to_robot        ; Begin 4+4 frame spaceship->robot transform


; ==============================================================================
; Routine:      start_player_to_ship
; Description:  Enters PLAYER_STATE_TO_SHIP, resets player_transform_timer, and
;               switches shadow_sat to transformer1 right-facing patterns.
; Destroys:     A (preserves BC, DE, HL)
; ==============================================================================
start_player_to_ship:
  ld a, PLAYER_STATE_TO_SHIP      ; Enter transforming-to-spaceship state
  ld (player_state), a            ; Save new state in RAM
  xor a                           ; A = 0
  ld (player_transform_timer), a  ; Reset transformation timer to 0
.set_player_transformer1:
  ld a, SPRITE_ZEX_TRANSFORMER1_RIGHT_ARMOR ; Select transformer1 armor pattern
  ld (sprite0_pat), a             ; Update Sprite 0 pattern in shadow_sat
  ld a, SPRITE_ZEX_TRANSFORMER1_RIGHT_TRIM  ; Select transformer1 trim pattern
  ld (sprite1_pat), a             ; Update Sprite 1 pattern in shadow_sat
  ret                             ; Return to caller


; ==============================================================================
; Routine:      start_player_to_robot
; Description:  Enters PLAYER_STATE_TO_ROBOT, resets player_transform_timer, and
;               switches shadow_sat to transformer2 right-facing patterns.
; Destroys:     A (preserves BC, DE, HL)
; ==============================================================================
start_player_to_robot:
  ld a, PLAYER_STATE_TO_ROBOT     ; Enter transforming-to-robot state
  ld (player_state), a            ; Save new state in RAM
  xor a                           ; A = 0
  ld (player_transform_timer), a  ; Reset transformation timer to 0
.set_player_transformer2:
  ld a, SPRITE_ZEX_TRANSFORMER2_RIGHT_ARMOR ; Select transformer2 armor pattern
  ld (sprite0_pat), a             ; Update Sprite 0 pattern in shadow_sat
  ld a, SPRITE_ZEX_TRANSFORMER2_RIGHT_TRIM  ; Select transformer2 trim pattern
  ld (sprite1_pat), a             ; Update Sprite 1 pattern in shadow_sat
  ret                             ; Return to caller


; ==============================================================================
; Routine:      tick_player_transform
; Description:  Advances an active transformation timer (PLAYER_STATE_TO_SHIP or
;               PLAYER_STATE_TO_ROBOT) by 1 frame and transitions sprite
;               patterns and player_state at each threshold.
; Destroys:     A (preserves BC, DE, HL)
; ==============================================================================
tick_player_transform:
  ld a, (player_state)            ; Load current player state
  cp PLAYER_STATE_TO_SHIP         ; Currently transforming robot->ship?
  jr z, .tick_player_to_ship      ; Yes -> tick 8+8 frame timer
  cp PLAYER_STATE_TO_ROBOT        ; Currently transforming ship->robot?
  ret nz                          ; Neither transforming state -> nothing to do

  ; --- State: PLAYER_STATE_TO_ROBOT (t2 for 4 frames, t1 for 4 frames, then ZEXAR1) ---
  ld a, (player_transform_timer)  ; Load transformation frame timer
  inc a                           ; Advance timer by 1 frame
  ld (player_transform_timer), a  ; Store updated timer
  cp TRANSFORM_TO_ROBOT_STEP      ; Reached 4 frames (end of transformer2)?
  jr z, .set_player_transformer1  ; Yes -> switch to transformer1 for 4 frames
  cp TRANSFORM_TO_ROBOT_DONE      ; Reached 8 frames (end of transformer1)?
  ret nz                          ; Not done yet -> keep current transform pattern

  xor a                           ; A = 0 (PLAYER_STATE_ROBOT / PLAYER_FACING_RIGHT)
  ld (player_state), a            ; Return to robot state
  ld (player_anim_frame), a       ; Reset walk cycle to ZEXAR1
  ld (player_facing), a           ; ZEXAR1 returns facing right
  ld a, SPRITE_ZEXAR1_RIGHT_ARMOR ; Select ZEXAR1 right-facing armor pattern
  ld (sprite0_pat), a             ; Update Sprite 0 pattern in shadow_sat
  ld a, SPRITE_ZEXAR1_RIGHT_TRIM  ; Select ZEXAR1 right-facing trim pattern
  ld (sprite1_pat), a             ; Update Sprite 1 pattern in shadow_sat
  ret                             ; Return to caller

.tick_player_to_ship:
  ; --- State: PLAYER_STATE_TO_SHIP (t1 for 8 frames, t2 for 8 frames, then spaceship) ---
  ld a, (player_transform_timer)  ; Load transformation frame timer
  inc a                           ; Advance timer by 1 frame
  ld (player_transform_timer), a  ; Store updated timer
  cp TRANSFORM_TO_SHIP_STEP       ; Reached 8 frames (end of transformer1)?
  jr z, .set_player_transformer2  ; Yes -> switch to transformer2 for 8 frames
  cp TRANSFORM_TO_SHIP_DONE       ; Reached 16 frames (end of transformer2)?
  ret nz                          ; Not done yet -> keep current transform pattern

  xor a                           ; A = PLAYER_FACING_RIGHT (0)
  ld (player_facing), a           ; Spaceship always faces right
  ld a, PLAYER_STATE_SPACESHIP    ; Switch to spaceship state
  ld (player_state), a            ; Save new state in RAM
  ld a, SPRITE_ZEX_SPACESHIP_RIGHT_ARMOR ; Select spaceship armor pattern
  ld (sprite0_pat), a             ; Update Sprite 0 pattern in shadow_sat
  ld a, SPRITE_ZEX_SPACESHIP_RIGHT_TRIM  ; Select spaceship trim pattern
  ld (sprite1_pat), a             ; Update Sprite 1 pattern in shadow_sat
  ret                             ; Return to caller

; ==============================================================================
; Routine:      step_player_walk_anim
; Description:  Advances player_anim_frame (0..47, 8 frames per pattern) and
;               writes the active (armor, trim) pair from HL into shadow_sat.
; Inputs:       HL = pointer to 6-step (armor, trim) walk pattern table
; Outputs:      Updates player_anim_frame, sprite0_pat, and sprite1_pat
; Destroys:     A, DE, HL (preserves BC)
; ==============================================================================
step_player_walk_anim:
  ld a, (player_anim_frame)       ; Load walk frame counter (0..47)
  inc a                           ; Advance counter by 1 frame
  cp PLAYER_ANIM_CYCLE_LEN        ; Reached end of 6-step cycle (48)?
  jr c, .step_player_walk_no_wrap ; Still in 0..47 -> keep value
  xor a                           ; Wrap counter back to 0
.step_player_walk_no_wrap:
  ld (player_anim_frame), a       ; Store updated counter in RAM
  srl a                           ; A = counter / 2
  srl a                           ; A = counter / 4
  srl a                           ; A = counter / 8 (step index 0..5)
  add a, a                        ; A = step index * 2 (table offset: 0..10)
  ld e, a                         ; DE = byte offset into pattern table
  ld d, 0                         ; Zero-extend offset into DE
  add hl, de                      ; HL = &anim_table[step]
  ld a, (hl)                      ; Read armor sprite pattern index
  ld (sprite0_pat), a             ; Update Sprite 0 pattern in shadow_sat
  inc hl                          ; Advance to trim pattern byte
  ld a, (hl)                      ; Read trim sprite pattern index
  ld (sprite1_pat), a             ; Update Sprite 1 pattern in shadow_sat
  ret                             ; Return to caller


; ==============================================================================
; Routine:      apply_player_gravity
; Description:  Pulls the player downward by up to PLAYER_GRAVITY_SPEED (8 px
;               per frame) while in robot form (PLAYER_STATE_ROBOT), stepping
;               1 pixel at a time via check_sprite_collision so the robot stops
;               flush against solid floor tiles and the bottom screen edge
;               without tunneling. Spaceship and transforming states have no
;               gravity, and gravity pauses while actively moving upward.
; Inputs:       player_state, curr_keys, sprite0_x, sprite0_y
; Outputs:      Updates sprite0_y and sprite1_y in shadow_sat
; Destroys:     A, B, DE, HL
; ==============================================================================
apply_player_gravity:
  ld a, (player_state)            ; Load current player form/state
  or a                            ; Is player in PLAYER_STATE_ROBOT (0)?
  ret nz                          ; Spaceship or transforming -> no gravity

  ; Pause gravity while actively moving upward (Up pressed, Down released)
  ld a, (curr_keys)               ; Load current frame keypad state
  bit KEY_UP_BIT, a               ; Is Up Arrow pressed (Z = pressed)?
  jr nz, .gravity_fall            ; Up not pressed -> apply gravity
  bit KEY_DOWN_BIT, a             ; Up is pressed -> is Down also pressed?
  ret nz                          ; Only Up pressed -> pause gravity while climbing

.gravity_fall:
  ld b, PLAYER_GRAVITY_SPEED      ; Step up to 8 pixels down this frame
.gravity_fall_loop:
  ld a, (sprite0_x)               ; Load current player X coordinate
  ld d, a                         ; D = candidate X (unchanged)
  ld a, (sprite0_y)               ; Load current player SAT Y coordinate
  inc a                           ; Candidate SAT Y = Y + 1 (1 pixel down)
  ld e, a                         ; E = candidate SAT Y for collision check
  call check_sprite_collision     ; Check screen bounds & solid tiles (preserves BC)
  ret nz                          ; Blocked (floor or screen bottom) -> stop flush

  ld a, (sprite0_y)               ; Reload current SAT Y (DE destroyed by collision)
  inc a                           ; A = accepted candidate SAT Y
  ld (sprite0_y), a               ; Update Sprite 0 (armor layer) Y in shadow_sat
  ld (sprite1_y), a               ; Update Sprite 1 (trim layer) Y in shadow_sat
  djnz .gravity_fall_loop         ; Repeat for remaining pixels this frame
  ret                             ; Return to caller


; ==============================================================================
; Routine:      update_player_laser
; Description:  Updates the player's 4 laser sprite slots (Sprites 2..5 in
;               shadow_sat). Each active laser moves by LASER_SPEED (4 px/frame)
;               in its stored direction (1 = right, 2 = left) and hides
;               off-screen once it exits SCREEN 2 (< 0 or > 255). On a fresh
;               SPACE press, spawns a LIGHT_BLUE laser into the first free slot:
;               spaceship always fires right from (X + 12, Y + 6); robot and
;               transforming states follow player_facing (right from X + 12,
;               left from X + 0). An 8-frame cooldown applies only while another
;               laser is visible.
; Inputs:       curr_keys, prev_keys, player_state, player_facing
; Outputs:      Updates player_laser_active[0..3], player_laser_cooldown, and
;               sprite2..sprite5 entries in shadow_sat
; Destroys:     A, BC, DE, HL
; ==============================================================================
update_player_laser:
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
  ld c, 1                         ; At least one laser is still visible on screen
  jr .update_laser_step_next      ; Continue to next slot

.update_laser_despawn:
  dec hl                          ; Restore HL = &spriteN_y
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
  jr nz, .update_laser_tick_cd    ; Visible -> enforce/decrement 8-frame cooldown

  xor a                           ; No lasers visible -> clear cooldown immediately
  ld (player_laser_cooldown), a   ; Player may fire again at any time
  jr .update_laser_check_fire     ; Check SPACE trigger

.update_laser_tick_cd:
  ld hl, player_laser_cooldown    ; Point to inter-shot cooldown counter
  ld a, (hl)                      ; Load remaining cooldown frames
  or a                            ; Already at 0?
  jr z, .update_laser_check_fire  ; Yes -> firing allowed
  dec (hl)                        ; Decrement cooldown by 1 frame
  ret nz                          ; Still > 0 -> wait before allowing next shot

.update_laser_check_fire:
  ; --- 3. Fire on Fresh SPACE Press (0 now, 1 last frame) ---
  ld a, (curr_keys)               ; Load current frame keypad state
  bit KEY_SPACE_BIT, a            ; Is SPACE pressed this frame (Z = pressed)?
  ret nz                          ; Not pressed -> done
  ld a, (prev_keys)               ; Load previous frame keypad state
  bit KEY_SPACE_BIT, a            ; Was SPACE already held last frame (Z = held)?
  ret z                           ; Still held -> wait for release before firing

  ; --- 4. Spawn Into First Free Laser Slot (Sprites 2..5) ---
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
; Destroys: A, HL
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
  ld (de), a                      ; Save active direction (1=right, 2=left) in RAM
  inc hl                          ; HL = &spriteN_pat
  ld (hl), SPRITE_LASER           ; Store 5x2 laser sprite pattern
  inc hl                          ; HL = &spriteN_color
  ld (hl), LIGHT_BLUE             ; Store LIGHT_BLUE color
  ld a, LASER_FIRE_COOLDOWN       ; Arm 8-frame wait while another laser is visible
  ld (player_laser_cooldown), a   ; Store cooldown timer in RAM
  ret                             ; Visible on next VBlank at spawn position


; --- Robot Ping-Pong Walk Pattern Tables (Armor, Trim) ---
player_left_anim_table:
  defb SPRITE_ZEXAR1_LEFT_ARMOR,  SPRITE_ZEXAR1_LEFT_TRIM   ; Step 0 (counter 0..7)
  defb SPRITE_ZEXAR2_LEFT_ARMOR,  SPRITE_ZEXAR2_LEFT_TRIM   ; Step 1 (counter 8..15)
  defb SPRITE_ZEXAR3_LEFT_ARMOR,  SPRITE_ZEXAR3_LEFT_TRIM   ; Step 2 (counter 16..23)
  defb SPRITE_ZEXAR4_LEFT_ARMOR,  SPRITE_ZEXAR4_LEFT_TRIM   ; Step 3 (counter 24..31)
  defb SPRITE_ZEXAR3_LEFT_ARMOR,  SPRITE_ZEXAR3_LEFT_TRIM   ; Step 4 (counter 32..39)
  defb SPRITE_ZEXAR2_LEFT_ARMOR,  SPRITE_ZEXAR2_LEFT_TRIM   ; Step 5 (counter 40..47)

player_right_anim_table:
  defb SPRITE_ZEXAR1_RIGHT_ARMOR, SPRITE_ZEXAR1_RIGHT_TRIM  ; Step 0 (counter 0..7)
  defb SPRITE_ZEXAR2_RIGHT_ARMOR, SPRITE_ZEXAR2_RIGHT_TRIM  ; Step 1 (counter 8..15)
  defb SPRITE_ZEXAR3_RIGHT_ARMOR, SPRITE_ZEXAR3_RIGHT_TRIM  ; Step 2 (counter 16..23)
  defb SPRITE_ZEXAR4_RIGHT_ARMOR, SPRITE_ZEXAR4_RIGHT_TRIM  ; Step 3 (counter 24..31)
  defb SPRITE_ZEXAR3_RIGHT_ARMOR, SPRITE_ZEXAR3_RIGHT_TRIM  ; Step 4 (counter 32..39)
  defb SPRITE_ZEXAR2_RIGHT_ARMOR, SPRITE_ZEXAR2_RIGHT_TRIM  ; Step 5 (counter 40..47)
