; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Enemy State & Animation Configuration ---
ENEMY_COUNT:           equ 5                  ; Number of Stage 1 enemies (sprites 6..15)
ENEMY_SAT_BASE:        equ sprite6_y          ; First enemy SAT entry (2 layers = 8 bytes each)
ENEMY_SAT_STRIDE:      equ SAT_ENTRY_SIZE * 2 ; 8 bytes per 2-layer enemy
ENEMY_STATE_DEAD:      equ 0                  ; Hidden off-screen, inactive
ENEMY_STATE_ALIVE:     equ 1                  ; Active, moving left, and animating
ENEMY_STATE_EXPLODING: equ 2                  ; Showing explosion sprite before vanishing
ENEMY_ANIM_LEN:        equ 12                 ; 3 enemy animation frames x 4 VBlanks each
ENEMY_EXPLODE_FRAMES:  equ 16                 ; Explosion display duration (~0.27 s at 60 Hz)
SPACE_ENEMY_START_X:   equ 240                ; Initial X when space_enemy spawns on right
SPACE_ENEMY_START_Y:   equ 80                 ; Initial screen Y for space_enemy


; ==============================================================================
; Routine:      reset_enemy_state
; Description:  Resets stage1_wave (0), the shared enemy animation timer, and
;               initializes all ENEMY_COUNT enemies to ENEMY_STATE_ALIVE with
;               zeroed explosion countdown timers.
; Outputs:      Resets stage1_wave, enemy_anim_timer, enemy_state[0..N-1],
;               enemy_explode_timer[0..N-1]
; Destroys:     A, B, DE, HL
; ==============================================================================
reset_enemy_state:
  xor a                           ; A = 0
  ld (stage1_wave), a             ; Start on Wave 0 (5 spinning enemies)
  ld (enemy_anim_timer), a        ; Start enemy animation on frame 0

  ld hl, enemy_state              ; Base of enemy_state array
  ld de, enemy_explode_timer      ; Base of enemy_explode_timer array
  ld b, ENEMY_COUNT               ; Number of enemies to initialize
.reset_enemy_loop:
  ld (hl), ENEMY_STATE_ALIVE      ; Mark enemy alive (1)
  ld (de), a                      ; Clear explosion countdown timer (A = 0)
  inc hl                          ; Next enemy_state entry
  inc de                          ; Next enemy_explode_timer entry
  djnz .reset_enemy_loop          ; Repeat for all ENEMY_COUNT enemies
  ret                             ; Return to caller


; ==============================================================================
; Routine:      spawn_space_enemy
; Description:  Starts Wave 1 (stage1_wave = 1) by reusing enemy 0's two SAT
;               slots (sprite6 & sprite7) for the 2-layer space_enemy sprite
;               (LIGHT_BLUE + GRAY), starting at (SPACE_ENEMY_START_X, Y) and
;               moving left (X--) continuously via enemy_speeds[0] = 1.
; Outputs:      stage1_wave = 1, enemy_state[0] = ENEMY_STATE_ALIVE,
;               enemy_explode_timer[0] = 0, updates sprite6 & sprite7 in SAT
; Destroys:     A, HL
; ==============================================================================
spawn_space_enemy:
  ld a, 1
  ld (stage1_wave), a             ; Enter Wave 1 (space_enemy)
  ld (enemy_state), a             ; Mark slot 0 alive (ENEMY_STATE_ALIVE = 1)
  xor a
  ld (enemy_explode_timer), a     ; Clear explosion countdown timer

  ld hl, ENEMY_SAT_BASE           ; Reuse enemy 0 SAT pair (sprite6 & sprite7)
  ld (hl), SPACE_ENEMY_START_Y - SPRITE_Y_BIAS ; Layer 0 SAT Y
  inc hl
  ld (hl), SPACE_ENEMY_START_X    ; Layer 0 X
  inc hl
  ld (hl), SPRITE_SPACE_ENEMY_LIGHT_BLUE ; Layer 0 pattern
  inc hl
  ld (hl), LIGHT_BLUE             ; Layer 0 color
  inc hl
  ld (hl), SPACE_ENEMY_START_Y - SPRITE_Y_BIAS ; Layer 1 SAT Y
  inc hl
  ld (hl), SPACE_ENEMY_START_X    ; Layer 1 X
  inc hl
  ld (hl), SPRITE_SPACE_ENEMY_GRAY ; Layer 1 pattern
  inc hl
  ld (hl), GRAY                   ; Layer 1 color
  ret                             ; Return to caller


; ==============================================================================
; Routine:      explode_enemy
; Description:  Switches enemy A (0..ENEMY_COUNT-1) to its exploding state and
;               updates its two SAT sprite layers to enemy_explosion
;               (LIGHT_BLUE + DARK_BLUE).
; Inputs:       A = Enemy index (0..ENEMY_COUNT-1)
; Outputs:      Updates enemy_state[A], enemy_explode_timer[A], and SAT entries
; Destroys:     A, DE, HL (BC preserved)
; ==============================================================================
explode_enemy:
  ld e, a                         ; E = enemy index (0..ENEMY_COUNT-1)
  ld d, 0                         ; DE = enemy index
  ld hl, enemy_state              ; Base of enemy_state array
  add hl, de                      ; HL = &enemy_state[idx]
  ld (hl), ENEMY_STATE_EXPLODING  ; Mark this enemy as exploding
  ld hl, enemy_explode_timer      ; Base of enemy_explode_timer array
  add hl, de                      ; HL = &enemy_explode_timer[idx]
  ld (hl), ENEMY_EXPLODE_FRAMES   ; Display explosion for 16 frames

  ; Point HL to this enemy's 2-sprite SAT pair: ENEMY_SAT_BASE + (idx * 8)
  ld a, e                         ; A = enemy index
  add a, a                        ; * 2
  add a, a                        ; * 4
  add a, a                        ; * 8 (ENEMY_SAT_STRIDE)
  ld e, a                         ; DE = byte offset into shadow_sat
  ld hl, ENEMY_SAT_BASE           ; Base of enemy SAT slots (sprite6_y)
  add hl, de                      ; HL = &layer0_y

  inc hl                          ; -> layer0_x
  inc hl                          ; -> layer0_pat
  ld (hl), SPRITE_ENEMY_EXPLOSION_LIGHT_BLUE ; Layer 0: explosion light blue
  inc hl                          ; -> layer0_color
  ld (hl), LIGHT_BLUE             ; Layer 0 color = LIGHT_BLUE
  inc hl                          ; -> layer1_y
  inc hl                          ; -> layer1_x
  inc hl                          ; -> layer1_pat
  ld (hl), SPRITE_ENEMY_EXPLOSION_DARK_BLUE  ; Layer 1: explosion dark blue
  inc hl                          ; -> layer1_color
  ld (hl), DARK_BLUE              ; Layer 1 color = DARK_BLUE
  ld a, SCORE_ENEMY_POINTS        ; Award +10 points (packed BCD) for enemy kill
  jp add_score                    ; Update score/hiscore & return (BC preserved)


; ==============================================================================
; Routine:      update_enemies
; Description:  Updates all ENEMY_COUNT enemies (sprites 6..11): advances the
;               shared 3-frame spin animation timer, moves each alive enemy
;               left by enemy_speeds[i] pixels per frame (wrapping continuously)
;               and updates its spin patterns, and counts down any exploding
;               enemy's timer before hiding both of its sprite layers off-screen.
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
update_enemies:
  ; --- 1. Advance Shared Spin Animation Counter & Look Up Pattern Pair ---
  ld a, (enemy_anim_timer)        ; Load enemy animation frame counter (0..11)
  inc a                           ; Advance by 1 frame
  cp ENEMY_ANIM_LEN               ; Reached end of 3-frame cycle (12)?
  jr c, .update_enemies_anim_ok   ; No -> keep counter
  xor a                           ; Yes -> wrap back to 0
.update_enemies_anim_ok:
  ld (enemy_anim_timer), a        ; Store updated counter
  srl a                           ; Divide by 2
  srl a                           ; A = frame index (0, 1, or 2)
  add a, a                        ; A = byte offset into 2-byte pair table (0, 2, 4)
  ld e, a                         ; DE = table offset
  ld d, 0
  ld hl, enemy_anim_frames        ; Table of (gray, white) pattern pairs
  add hl, de                      ; HL = &enemy_anim_frames[frame]
  ld d, (hl)                      ; D = gray layer pattern
  inc hl                          ; Advance to white layer pattern
  ld e, (hl)                      ; E = white layer pattern

  ; --- 2. Update Each Enemy Slot (Alive -> Move/Animate, Exploding -> Tick) ---
  ld ix, ENEMY_SAT_BASE           ; IX = &sprite6_y (+8 bytes per enemy)
  ld hl, enemy_state              ; HL = &enemy_state[0]
  ld c, 0                         ; C = enemy index (0..ENEMY_COUNT-1)
  ld b, ENEMY_COUNT               ; B = remaining enemies

.update_enemies_loop:
  ld a, (hl)                      ; Load enemy_state[i] (0=dead, 1=alive, 2=exploding)
  cp ENEMY_STATE_ALIVE            ; Alive?
  jr z, .update_enemies_alive     ; Yes -> move left and update spin patterns
  cp ENEMY_STATE_EXPLODING        ; Exploding?
  jr nz, .update_enemies_next     ; Dead/hidden -> skip

  ; --- Exploding: count down enemy_explode_timer[i] and hide when done ---
  push hl                         ; Save &enemy_state[i]
  ld a, c                         ; A = enemy index i
  ld hl, enemy_explode_timer      ; HL = &enemy_explode_timer[0]
  add a, l                        ; Compute &enemy_explode_timer[i] (16-bit safe)
  ld l, a
  jr nc, .update_enemies_exp_nc
  inc h
.update_enemies_exp_nc:
  dec (hl)                        ; Decrement remaining explosion frames
  pop hl                          ; Restore &enemy_state[i] (Z flag intact)
  jr nz, .update_enemies_next     ; Keep showing explosion sprite

  ld (hl), ENEMY_STATE_DEAD       ; Mark enemy_state[i] = DEAD (0)
  ld (ix + SAT_OFF_Y), SPRITE_OFFSCREEN_Y ; Hide layer 0 off-screen without SAT $D0 stop
  ld (ix + SAT_ENTRY_SIZE + SAT_OFF_Y), SPRITE_OFFSCREEN_Y ; Hide layer 1 off-screen without SAT $D0 stop
  jr .update_enemies_next         ; Continue to next enemy

.update_enemies_alive:
  push hl                         ; Save &enemy_state[i]
  ld hl, enemy_speeds             ; Base of per-enemy horizontal speed table
  ld a, c                         ; A = enemy index i (0..ENEMY_COUNT-1)
  add a, l                        ; Compute &enemy_speeds[i] (16-bit safe)
  ld l, a
  jr nc, .update_enemies_spd_nc
  inc h
.update_enemies_spd_nc:
  ld a, (ix + SAT_OFF_X)          ; Load current enemy X coordinate
  sub (hl)                        ; Move enemy_speeds[i] px left (wraps continuously)
  pop hl                          ; Restore &enemy_state[i]
  ld (ix + SAT_OFF_X), a          ; Update layer 0 X in shadow_sat
  ld (ix + SAT_ENTRY_SIZE + SAT_OFF_X), a ; Update layer 1 X in shadow_sat
  ld a, (stage1_wave)             ; Wave 0 = animated spin enemies, Wave 1 = static space_enemy
  or a
  jr nz, .update_enemies_next     ; Wave 1 -> keep space_enemy patterns untouched
  ld (ix + SAT_OFF_PAT), d        ; Update layer 0 (gray) spin pattern
  ld (ix + SAT_ENTRY_SIZE + SAT_OFF_PAT), e ; Update layer 1 (white) spin pattern

.update_enemies_next:
  push de                         ; Preserve (D=gray_pat, E=white_pat)
  ld de, ENEMY_SAT_STRIDE         ; 8 bytes (2 sprite layers per enemy)
  add ix, de                      ; Advance IX to next enemy's SAT pair
  pop de                          ; Restore spin pattern pair
  inc hl                          ; Advance HL to next enemy_state[i]
  inc c                           ; Next enemy index
  djnz .update_enemies_loop       ; Repeat for all ENEMY_COUNT enemies
  ret                             ; Return to caller


; ==============================================================================
; Routine:      check_all_enemies_dead
; Description:  Tests whether every enemy in enemy_state[0..ENEMY_COUNT-1] has
;               reached ENEMY_STATE_DEAD (0).
; Outputs:      Z flag = Set (Z) if all enemies are dead, Clear (NZ) otherwise
; Destroys:     A, B, HL
; ==============================================================================
check_all_enemies_dead:
  ld hl, enemy_state              ; Base of enemy_state array
  ld b, ENEMY_COUNT               ; Number of enemies to check
.check_all_dead_loop:
  ld a, (hl)                      ; Load enemy_state[i]
  or a                            ; ENEMY_STATE_DEAD (0)?
  ret nz                          ; Still alive or exploding -> return NZ
  inc hl                          ; Next enemy
  djnz .check_all_dead_loop       ; Repeat for all ENEMY_COUNT enemies
  xor a                           ; All enemies dead -> set Z flag
  ret                             ; Return Z

enemy_anim_frames:
  defb SPRITE_ENEMY_GRAY,   SPRITE_ENEMY_WHITE
  defb SPRITE_ENEMY_1_GRAY, SPRITE_ENEMY_1_WHITE
  defb SPRITE_ENEMY_2_GRAY, SPRITE_ENEMY_2_WHITE

; Per-enemy leftward speed in pixels per frame (indexed by enemy 0..ENEMY_COUNT-1)
enemy_speeds:
  defb 1                          ; Enemy 0: 1 px/frame left
  defb 2                          ; Enemy 1: 2 px/frame left
  defb 2                          ; Enemy 2: 2 px/frame left
  defb 1                          ; Enemy 3: 1 px/frame left
  defb 2                          ; Enemy 4: 2 px/frame left
