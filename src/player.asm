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

; --- Player Gravity & Jump Configuration ---
PLAYER_GRAVITY_SPEED:    equ 8    ; Robot falls up to 8 px/frame when not jumping
PLAYER_JUMP_VX:          equ 1    ; Horizontal speed during UP+LEFT / UP+RIGHT jump
JUMP_ARC_FALL_IDX:       equ 13   ; First descending entry (+1) on ceiling bonk
JUMP_ARC_END:            equ $80  ; End-of-table sentinel in player_jump_arc_table


; ==============================================================================
; Routine:      move_player
; Description:  Reads curr_keys/prev_keys (updated by poll_keypad), handles
;               SHIFT-triggered robot <-> spaceship transformations, and updates
;               both stacked player sprites (Sprite 0 and Sprite 1) in
;               shadow_sat. In robot form, UP triggers a 16px lookup-table jump
;               when grounded (straight up, or diagonal with LEFT/RIGHT); while
;               airborne in a jump, LEFT/RIGHT turn the robot's facing without
;               animating the walk cycle or altering jump movement. In spaceship
;               and transforming states, UP/DOWN/LEFT/RIGHT move freely in 8
;               directions (2 px/frame as spaceship).
; Inputs:       curr_keys, prev_keys updated by poll_keypad this frame
; Outputs:      Updates player_state/jump/timers and sprite0/sprite1 in shadow_sat
; Destroys:     A, BC, DE, HL
; ==============================================================================
move_player:
  ld a, (curr_keys)               ; Load current frame keypad state (0 = pressed)
  ld b, a                         ; Save current key state in B (preserved)
  ld a, (prev_keys)               ; Load previous frame keypad state
  ld c, a                         ; C = previous frame key state for edge detect

  ; --- 1. Handle SHIFT Transformation State Machine (Preserves B) ---
  call .move_player_transform     ; Advance active transform or start on SHIFT edge

  ; --- 2. Dispatch Robot (Jump + Ground Walk) vs Spaceship/Transform (8-Way) ---
  ld a, (player_state)            ; Load current player form/state
  or a                            ; Is player in PLAYER_STATE_ROBOT (0)?
  jr z, .move_player_robot        ; Yes -> jump & walk controls

  ; --- 3a. Spaceship / Transforming: 8-Way Vertical Movement ---
  bit KEY_UP_BIT, b               ; Test Up Arrow bit (Z = pressed)
  jr nz, .move_player_check_down  ; Up not pressed -> check if only Down is pressed
  bit KEY_DOWN_BIT, b             ; Up is pressed -> check if Down is also pressed
  jr z, .move_player_horizontal   ; Both Up + Down pressed -> ignore vertical input
  ld a, -1                        ; Delta = -1 pixel per step (move up)
  call .move_player_step_y        ; Move 1 px (transforming) or 2 px (spaceship)
  jr .move_player_horizontal      ; Up handled; proceed to horizontal axis

.move_player_check_down:
  bit KEY_DOWN_BIT, b             ; Up not pressed; test Down Arrow bit (Z = pressed)
  jr nz, .move_player_horizontal  ; Neither Up nor Down pressed -> check horizontal
  ld a, 1                         ; Delta = +1 pixel per step (move down)
  call .move_player_step_y        ; Move 1 px (transforming) or 2 px (spaceship)
  jr .move_player_horizontal      ; Proceed to horizontal axis

  ; --- 3b. Robot Mode: Jump Arc & Grounded Jump Trigger ---
.move_player_robot:
  ld a, (player_jump_idx)         ; Is robot currently mid-jump?
  or a                            ; Test jump arc index (0 = not jumping)
  jp nz, .update_robot_jump       ; Mid-jump -> run arc + facing-only turns

  ; Start a jump on fresh UP press (0 now, 1 last frame) while grounded
  bit KEY_UP_BIT, b               ; Is UP pressed this frame (Z = pressed)?
  jr nz, .move_player_horizontal  ; Not pressed -> normal ground horizontal walk
  bit KEY_UP_BIT, c               ; Was UP already held last frame (Z = held)?
  jr z, .move_player_horizontal   ; Still held -> ignore until released
  call .is_player_grounded        ; Is 1 px below feet solid (NZ = grounded)?
  jr z, .move_player_horizontal   ; Airborne -> cannot jump in mid-air

  ; Commit takeoff jump velocity from LEFT/RIGHT (0 = straight up)
  ld a, 1                         ; Start at jump arc table index 1
  ld (player_jump_idx), a         ; Enter jumping state
  xor a                           ; Default horizontal velocity = 0 (straight up)
  ld (player_jump_vx), a          ; Store default jump VX
  bit KEY_LEFT_BIT, b             ; Is LEFT held at takeoff (Z = pressed)?
  jr nz, .jump_start_check_right  ; No -> check RIGHT
  bit KEY_RIGHT_BIT, b            ; Both LEFT + RIGHT held?
  jr z, .jump_start_set_pose      ; Yes -> cancel out, keep straight-up VX = 0
  ld a, -PLAYER_JUMP_VX           ; Commit leftward jump velocity (-1 px/frame)
  ld (player_jump_vx), a          ; Store committed jump VX
  ld a, PLAYER_FACING_LEFT        ; Face left on takeoff
  ld (player_facing), a           ; Store facing direction
  jr .jump_start_set_pose         ; Set static pose & run first jump frame

.jump_start_check_right:
  bit KEY_RIGHT_BIT, b            ; Is RIGHT held at takeoff (Z = pressed)?
  jr nz, .jump_start_set_pose     ; Neither held -> straight up (VX = 0)
  ld a, PLAYER_JUMP_VX            ; Commit rightward jump velocity (+1 px/frame)
  ld (player_jump_vx), a          ; Store committed jump VX
  xor a                           ; A = PLAYER_FACING_RIGHT (0)
  ld (player_facing), a           ; Store facing direction

.jump_start_set_pose:
  call .set_robot_facing_pose     ; Freeze on static ZEXAR1 pose matching facing
  jp .update_robot_jump           ; Execute first takeoff frame immediately

.move_player_horizontal:
  ; --- 4. Horizontal Axis (Ignore if Both LEFT and RIGHT are Pressed) ---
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

; Internal helper: updates an active robot jump using player_jump_arc_table.
; Allows turning left/right mid-air (static pose, no walk animation) without
; modifying committed player_jump_vx, and checks collisions on every 1px step.
; Inputs:   B = current keypad bitmask
; Destroys: A, BC, DE, HL
.update_robot_jump:
  ; --- 1. Mid-Air Turning (Updates Facing & Static Pose Only, Not Jump VX) ---
  bit KEY_LEFT_BIT, b             ; Is LEFT pressed (Z = pressed)?
  jr nz, .jump_turn_check_right   ; No -> check RIGHT
  bit KEY_RIGHT_BIT, b            ; Both LEFT + RIGHT pressed?
  jr z, .jump_step_arc            ; Yes -> keep current facing
  ld a, PLAYER_FACING_LEFT        ; Turn left mid-air
  ld (player_facing), a           ; Update facing for directional lasers
  call .set_robot_facing_pose     ; Show static left-facing pose (no walk anim)
  jr .jump_step_arc               ; Proceed to jump trajectory

.jump_turn_check_right:
  bit KEY_RIGHT_BIT, b            ; Is RIGHT pressed (Z = pressed)?
  jr nz, .jump_step_arc           ; Neither pressed -> keep current facing
  xor a                           ; A = PLAYER_FACING_RIGHT (0)
  ld (player_facing), a           ; Update facing for directional lasers
  call .set_robot_facing_pose     ; Show static right-facing pose (no walk anim)

.jump_step_arc:
  ; --- 2. Read Next Signed Y Delta From Lookup Table ---
  ld a, (player_jump_idx)         ; Load 1-based arc index (1..23)
  dec a                           ; Convert to 0-based table offset (0..22)
  ld e, a                         ; DE = table offset
  ld d, 0                         ; Zero-extend
  ld hl, player_jump_arc_table    ; Base address of jump velocity table
  add hl, de                      ; HL = &player_jump_arc_table[offset]
  ld a, (hl)                      ; Read signed Y delta (or JUMP_ARC_END)
  cp JUMP_ARC_END                 ; Reached end of jump arc ($80)?
  jr z, .jump_end                 ; Yes -> finish jump (normal gravity takes over)

  push af                         ; Save signed Y delta on stack
  ld hl, player_jump_idx          ; Advance index for next frame
  inc (hl)                        ; player_jump_idx++

  ; --- 3. Apply Committed Horizontal Jump Velocity (If Non-Zero) ---
  ld a, (player_jump_vx)          ; Load committed jump VX (-1, 0, or +1)
  or a                            ; Straight-up jump (VX == 0)?
  jr z, .jump_apply_y             ; Yes -> skip horizontal step
  ld c, a                         ; C = X delta (-1 or +1)
  ld a, (sprite0_y)               ; Load current SAT Y
  ld e, a                         ; E = candidate SAT Y (unchanged)
  ld a, (sprite0_x)               ; Load current X
  add a, c                        ; Candidate X = X + VX
  ld d, a                         ; D = candidate X
  call check_sprite_collision     ; Check screen edges & solid walls (preserves BC)
  jr nz, .jump_apply_y            ; Blocked by wall -> keep X, continue Y arc
  ld a, (sprite0_x)               ; Reload current X
  add a, c                        ; Apply accepted X step
  ld (sprite0_x), a               ; Update Sprite 0 X in shadow_sat
  ld (sprite1_x), a               ; Update Sprite 1 X in shadow_sat

.jump_apply_y:
  ; --- 4. Apply Signed Vertical Delta (1 px Collision Steps) ---
  pop af                          ; Restore signed Y delta
  or a                            ; Test sign & zero (sets Z and S flags)
  ret z                           ; Delta == 0 (apex hang) -> done this frame
  jp p, .jump_step_down           ; Positive delta -> descending half of arc

  ; Ascending (delta < 0): step up (-delta) pixels, bonk ceiling -> start fall
  neg                             ; A = number of upward 1px steps (1..2)
  ld b, a                         ; B = step counter
.jump_up_loop:
  ld a, (sprite0_x)               ; Current X
  ld d, a                         ; D = candidate X
  ld a, (sprite0_y)               ; Current SAT Y
  dec a                           ; Candidate SAT Y = Y - 1 (1 px up)
  ld e, a                         ; E = candidate SAT Y
  inc a                           ; Convert to candidate screen Y (0..191)
  ld hl, player_min_y             ; Stage top boundary (below scoreboard)
  cp (hl)                         ; Candidate screen Y < player_min_y?
  jr c, .jump_bonk_ceiling        ; Hit top ceiling -> switch to descent
  call check_sprite_collision     ; Check solid overhead tiles (preserves BC)
  jr nz, .jump_bonk_ceiling       ; Hit solid tile -> switch to descent
  ld a, (sprite0_y)               ; Reload SAT Y
  dec a                           ; Apply accepted -1 step
  ld (sprite0_y), a               ; Update Sprite 0 Y
  ld (sprite1_y), a               ; Update Sprite 1 Y
  djnz .jump_up_loop              ; Repeat for remaining upward steps
  ret                             ; Return to caller

.jump_bonk_ceiling:
  ld a, JUMP_ARC_FALL_IDX         ; Cancel remaining ascent -> begin smooth descent
  ld (player_jump_idx), a         ; Store descent start index
  ret                             ; Return to caller

.jump_step_down:
  ; Descending (delta > 0): step down delta pixels, solid ground -> end jump
  ld b, a                         ; B = downward 1px steps (1..2)
.jump_down_loop:
  ld a, (sprite0_x)               ; Current X
  ld d, a                         ; D = candidate X
  ld a, (sprite0_y)               ; Current SAT Y
  inc a                           ; Candidate SAT Y = Y + 1 (1 px down)
  ld e, a                         ; E = candidate SAT Y
  call check_sprite_collision     ; Check solid floor & screen bottom (preserves BC)
  jr nz, .jump_end                ; Landed on solid surface -> finish jump flush
  ld a, (sprite0_y)               ; Reload SAT Y
  inc a                           ; Apply accepted +1 step
  ld (sprite0_y), a               ; Update Sprite 0 Y
  ld (sprite1_y), a               ; Update Sprite 1 Y
  djnz .jump_down_loop            ; Repeat for remaining downward steps
  ret                             ; Return to caller

.jump_end:
  xor a                           ; A = 0
  ld (player_jump_idx), a         ; Exit jumping state
  ld (player_jump_vx), a          ; Clear committed horizontal velocity
  ret                             ; Return to caller

; Internal helper: tests whether the player is standing on solid ground
; (solid tile or bottom screen edge 1 px below feet).
; Outputs:  NZ = grounded (blocked below), Z = airborne (clear below)
; Destroys: A, DE, HL (preserves BC)
.is_player_grounded:
  ld a, (sprite0_x)               ; Current X coordinate
  ld d, a                         ; D = X
  ld a, (sprite0_y)               ; Current SAT Y coordinate
  inc a                           ; Candidate SAT Y = Y + 1 (1 px below feet)
  ld e, a                         ; E = Y + 1
  jp check_sprite_collision       ; Return NZ if grounded, Z if airborne

; Internal helper: sets static ZEXAR1 pose (no walk animation) matching
; player_facing (0 = right, 1 = left).
; Destroys: A (preserves BC, DE, HL)
.set_robot_facing_pose:
  ld a, (player_facing)           ; Load facing direction (0=right, 1=left)
  or a                            ; Facing right?
  jr nz, .set_robot_pose_left     ; No -> load left-facing static pose
  ld a, SPRITE_ZEXAR1_RIGHT_ARMOR ; Static right-facing armor
  ld (sprite0_pat), a             ; Update Sprite 0 pattern
  ld a, SPRITE_ZEXAR1_RIGHT_TRIM  ; Static right-facing trim
  ld (sprite1_pat), a             ; Update Sprite 1 pattern
  ret                             ; Return to caller

.set_robot_pose_left:
  ld a, SPRITE_ZEXAR1_LEFT_ARMOR  ; Static left-facing armor
  ld (sprite0_pat), a             ; Update Sprite 0 pattern
  ld a, SPRITE_ZEXAR1_LEFT_TRIM   ; Static left-facing trim
  ld (sprite1_pat), a             ; Update Sprite 1 pattern
  ret                             ; Return to caller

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
  ld (player_jump_idx), a         ; Cancel any active robot jump on transform
  ld (player_jump_vx), a          ; Clear committed jump horizontal velocity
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
;               per frame) while in robot form (PLAYER_STATE_ROBOT) and not
;               executing a jump arc (player_jump_idx == 0), stepping 1 pixel
;               at a time via check_sprite_collision so the robot stops flush
;               against solid floor tiles and the bottom screen edge.
; Inputs:       player_state, player_jump_idx, sprite0_x, sprite0_y
; Outputs:      Updates sprite0_y and sprite1_y in shadow_sat
; Destroys:     A, B, DE, HL
; ==============================================================================
apply_player_gravity:
  ld a, (player_state)            ; Load current player form/state
  or a                            ; Is player in PLAYER_STATE_ROBOT (0)?
  ret nz                          ; Spaceship or transforming -> no gravity
  ld a, (player_jump_idx)         ; Is robot executing a jump arc?
  or a                            ; Non-zero -> jump arc controls Y velocity
  ret nz                          ; Do not apply gravity while jumping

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
; Routine:      move_player_lasers
; Description:  Advances all 4 player laser sprite slots (Sprites 2..5 in
;               shadow_sat) by LASER_SPEED (4 px/frame) in their stored
;               direction (1 = right, 2 = left), hiding and freeing any bolt
;               that exits SCREEN 2, hits a solid tile, or hits the enemy
;               (triggering explode_enemy). Also updates the 8-frame inter-shot
;               cooldown (cleared immediately when no bolts remain visible).
;               Safe to call even while the player is dead.
; Inputs:       player_laser_active[0..3], player_laser_cooldown, sprite2..5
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
  call check_laser_collision      ; Hit a solid tile? (preserves BC)
  pop de                          ; Restore (D=laser_x, E=laser_sat_y) (flags intact)
  jr nz, .update_laser_pop_hit    ; Solid tile hit -> despawn laser
  call check_laser_enemy_collision ; Hit any enemy? (preserves BC; A = enemy idx if NZ)
  jr z, .update_laser_clear       ; No hit -> keep laser flying
  call explode_enemy              ; Enemy A hit -> switch it to explosion (preserves BC)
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


; --- Robot Parabolic Jump Velocity Table (Signed Y Deltas, Max Height = 16 px) ---
; Ascent:  -2 -2 -2 -2 -2 -2 -1 -1 -1 -1    = -16 px (10 frames, gentle launch)
; Apex:     0  0                            =   0 px (2 frames hang-time)
; Descent: +1 +1 +1 +1 +2 +2 +2 +2 +2 +2    = +16 px (10 frames, symmetric landing)
player_jump_arc_table:
  defb -2, -2, -2, -2, -2, -2, -1, -1, -1, -1 ; Indices 1..10:  ascent (-16 px total)
  defb  0,  0                                 ; Indices 11..12: apex hang
  defb  1,  1,  1,  1,  2,  2,  2,  2,  2,  2 ; Indices 13..22: smooth descent (+16 px)
  defb JUMP_ARC_END                           ; Index 23:       end of jump arc ($80)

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
