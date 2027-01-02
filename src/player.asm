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

; --- Player Gravity & Jump Configuration ---
PLAYER_GRAVITY_SPEED:    equ 8    ; Robot falls up to 8 px/frame when not jumping
PLAYER_JUMP_VX:          equ 1    ; Horizontal speed during UP+LEFT / UP+RIGHT jump
JUMP_ARC_FALL_IDX:       equ 13   ; First descending entry (+1) on ceiling bonk
JUMP_ARC_END:            equ $80  ; End-of-table sentinel in player_jump_arc_table
PLAYER_DEATH_FRAMES:      equ 120  ; Post-death freeze before Game Over (2s at 60 Hz)
PLAYER_EXPLODE_STAGE2_AT: equ PLAYER_DEATH_FRAMES - 30 ; 90 left -> explosion_2 (frames 31..90)
PLAYER_EXPLODE_STAGE3_AT: equ 30                       ; 30 left -> explosion (frames 91..120)


; ==============================================================================
; Routine:      reset_player_state
; Description:  Resets all player form, animation, jump, laser, and life RAM
;               variables to their starting defaults (alive robot facing right,
;               no jump/transform/death timer, no active lasers, ready to fire).
; Outputs:      Resets player_* RAM variables
; Destroys:     A, B, HL
; ==============================================================================
reset_player_state:
  xor a                           ; A = 0
  ld (player_anim_frame), a       ; Start robot walk cycle on frame 0 (ZEXAR1)
  ld (player_state), a            ; Start in PLAYER_STATE_ROBOT (0)
  ld (player_facing), a           ; Start facing right (PLAYER_FACING_RIGHT = 0)
  ld (player_jump_idx), a         ; Not jumping
  ld (player_jump_vx), a          ; Zero jump horizontal velocity
  ld (player_transform_timer), a  ; Clear transformation frame timer
  ld (player_death_timer), a      ; Clear post-death countdown
  ld (player_laser_cooldown), a   ; Ready to fire immediately
  ld hl, 0                        ; Clear per-stage laser & boss callbacks
  ld (laser_hit_handler), hl      ; Stages register their own handlers after reset
  ld (boss_hooks_ptr), hl

  ld hl, player_laser_active      ; Clear all PLAYER_MAX_LASERS active slots
  ld b, PLAYER_MAX_LASERS         ; 4 laser slots
.reset_player_lasers_loop:
  ld (hl), a                      ; Mark laser slot inactive (0)
  inc hl                          ; Next laser slot
  djnz .reset_player_lasers_loop  ; Repeat for all laser slots

  ld a, 1                         ; A = 1 (alive)
  ld (player_alive), a            ; Player starts alive
  ret                             ; Return to caller


; ==============================================================================
; Routine:      kill_player
; Description:  Marks the player dead, starts the PLAYER_DEATH_FRAMES (120)
;               countdown, switches sprite0/sprite1 to the red/yellow explosion
;               patterns and colors, and triggers the non-blocking explosion FX.
; Outputs:      player_alive = 0, player_death_timer = PLAYER_DEATH_FRAMES,
;               updates sprite0/sprite1 pat/color, queues player_explosion_fx
; Destroys:     A, HL
; ==============================================================================
kill_player:
  xor a                           ; A = 0 (dead)
  ld (player_alive), a            ; Mark player dead
  ld a, PLAYER_DEATH_FRAMES       ; 120 frames (2 seconds at 60 Hz)
  ld (player_death_timer), a      ; Start post-death delay before Game Over
  ld a, SPRITE_PLAYER_EXPLOSION_RED    ; Switch Sprite 0 to explosion red layer
  ld (sprite0_pat), a
  ld a, RED                       ; Set Sprite 0 color to RED
  ld (sprite0_color), a
  ld a, SPRITE_PLAYER_EXPLOSION_YELLOW ; Switch Sprite 1 to explosion yellow layer
  ld (sprite1_pat), a
  ld a, YELLOW                    ; Set Sprite 1 color to YELLOW
  ld (sprite1_color), a
  jp player_explosion_fx          ; Trigger non-blocking explosion SFX & return


; ==============================================================================
; Routine:      update_player_death
; Description:  Ticks player_death_timer down from 120 to 0:
;                 Frames  1..30:  player_explosion   (initial flash)
;                 Frames 31..90:  player_explosion_2 (expanded fireball)
;                 Frames 91..120: player_explosion   (shrinking flash)
; Outputs:      Z flag = Set (Z) when countdown reaches 0, Clear (NZ) otherwise
; Destroys:     A, HL
; ==============================================================================
update_player_death:
  ld hl, player_death_timer       ; Point to post-death frame counter
  dec (hl)                        ; Decrement remaining frames (120 -> 0)
  ret z                           ; Reached 0 -> return Z (transition to Game Over)
  ld a, (hl)                      ; Load remaining frame count
  cp PLAYER_EXPLODE_STAGE2_AT     ; Elapsed 30 frames (90 remaining)?
  jr z, .update_player_death_s2   ; Yes -> expand to player_explosion_2
  cp PLAYER_EXPLODE_STAGE3_AT     ; Elapsed 90 frames (30 remaining)?
  jr nz, .update_player_death_wait ; No -> keep current explosion sprite

  ld a, SPRITE_PLAYER_EXPLOSION_RED    ; Frames 91..120: back to player_explosion red
  ld (sprite0_pat), a
  ld a, SPRITE_PLAYER_EXPLOSION_YELLOW ; Frames 91..120: back to player_explosion yellow
  ld (sprite1_pat), a
  jr .update_player_death_wait

.update_player_death_s2:
  ld a, SPRITE_PLAYER_EXPLOSION_2_RED    ; Frames 31..90: explosion_2 red layer
  ld (sprite0_pat), a
  ld a, SPRITE_PLAYER_EXPLOSION_2_YELLOW ; Frames 31..90: explosion_2 yellow layer
  ld (sprite1_pat), a

.update_player_death_wait:
  or 1                            ; Ensure NZ (still counting down)
  ret                             ; Return NZ


; ==============================================================================
; Routine:      finish_player_death
; Description:  Consumes one reserve life (BCD-safe) and sets game_state to the
;               caller's stage-restart state in A, or transitions to
;               STATE_GAME_OVER when player_lives is already 0. Tail-jump here
;               once update_player_death returns Z so its RET returns directly
;               to main_loop.
; Inputs:       A = Stage state to restart if spare lives remain (STATE_STAGE*)
; Outputs:      Updates player_lives (if > 0) and game_state
; Destroys:     A, B, HL
; ==============================================================================
finish_player_death:
  ld b, a                         ; Save stage-restart state (STATE_STAGE*)
  ld hl, player_lives             ; Remaining spare lives (REST 02 -> 01 -> 00)
  ld a, (hl)                      ; Load current reserve lives count
  or a                            ; Any spare lives left?
  jr z, .finish_death_game_over   ; 00 left -> Game Over screen -> Intro
  sub 1                           ; Consume 1 reserve life (BCD-safe: 02 -> 01 -> 00)
  daa                             ; Keep valid packed BCD
  ld (hl), a                      ; Store updated REST count
  ld a, b                         ; Restore stage-restart state
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return directly to main_loop

.finish_death_game_over:
  ld a, STATE_GAME_OVER           ; Transition to Game Over screen
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return directly to main_loop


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
  call move_player_transform      ; Advance active transform or start on SHIFT edge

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
  call move_player_step_y         ; Move 1 px (transforming) or 2 px (spaceship)
  jr .move_player_horizontal      ; Up handled; proceed to horizontal axis

.move_player_check_down:
  bit KEY_DOWN_BIT, b             ; Up not pressed; test Down Arrow bit (Z = pressed)
  jr nz, .move_player_horizontal  ; Neither Up nor Down pressed -> check horizontal
  ld a, 1                         ; Delta = +1 pixel per step (move down)
  call move_player_step_y         ; Move 1 px (transforming) or 2 px (spaceship)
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
  call is_player_grounded         ; Is 1 px below feet solid (NZ = grounded)?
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
  call set_robot_facing_pose      ; Freeze on static ZEXAR1 pose matching facing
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
  jp move_player_step_x           ; Move 1 px (robot) or 2 px (spaceship) & return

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
  jp move_player_step_x           ; Move 1 px (robot) or 2 px (spaceship) & return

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
  call set_robot_facing_pose      ; Show static left-facing pose (no walk anim)
  jr .jump_step_arc               ; Proceed to jump trajectory

.jump_turn_check_right:
  bit KEY_RIGHT_BIT, b            ; Is RIGHT pressed (Z = pressed)?
  jr nz, .jump_step_arc           ; Neither pressed -> keep current facing
  xor a                           ; A = PLAYER_FACING_RIGHT (0)
  ld (player_facing), a           ; Update facing for directional lasers
  call set_robot_facing_pose      ; Show static right-facing pose (no walk anim)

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
is_player_grounded:
  ld a, (sprite0_x)               ; Current X coordinate
  ld d, a                         ; D = X
  ld a, (sprite0_y)               ; Current SAT Y coordinate
  inc a                           ; Candidate SAT Y = Y + 1 (1 px below feet)
  ld e, a                         ; E = Y + 1
  jp check_sprite_collision       ; Return NZ if grounded, Z if airborne

; Internal helper: sets static ZEXAR1 pose (no walk animation) matching
; player_facing (0 = right, 1 = left).
; Destroys: A (preserves BC, DE, HL)
set_robot_facing_pose:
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
move_player_step_y:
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
move_player_step_x:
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
move_player_transform:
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
set_player_transformer1:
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
set_player_transformer2:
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
  jr z, set_player_transformer1   ; Yes -> switch to transformer1 for 4 frames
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
  jr z, set_player_transformer2   ; Yes -> switch to transformer2 for 8 frames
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
