; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Enemy State & Animation Configuration ---
ENEMY_STATE_DEAD:      equ 0      ; Hidden off-screen, inactive
ENEMY_STATE_ALIVE:     equ 1      ; Active and animating
ENEMY_STATE_EXPLODING: equ 2      ; Showing explosion sprite before vanishing
ENEMY_ANIM_LEN:        equ 12     ; 3 enemy animation frames x 4 VBlanks each
ENEMY_EXPLODE_FRAMES:  equ 16     ; Explosion display duration (~0.27 s at 60 Hz)


; ==============================================================================
; Routine:      explode_enemy
; Description:  Switches the enemy (sprite6/sprite7) to its exploding state and
;               updates its patterns and colors to enemy_explosion
;               (LIGHT_BLUE + DARK_BLUE).
; Outputs:      Updates enemy_state, enemy_explode_timer, sprite6/sprite7
; Destroys:     A (BC, DE, HL preserved)
; ==============================================================================
explode_enemy:
  ld a, ENEMY_STATE_EXPLODING     ; Mark enemy as exploding
  ld (enemy_state), a
  ld a, ENEMY_EXPLODE_FRAMES      ; Display explosion for 16 frames
  ld (enemy_explode_timer), a
  ld a, SPRITE_ENEMY_EXPLOSION_LIGHT_BLUE ; Sprite 6: explosion light blue layer
  ld (sprite6_pat), a
  ld a, LIGHT_BLUE                ; Sprite 6 color = LIGHT_BLUE
  ld (sprite6_color), a
  ld a, SPRITE_ENEMY_EXPLOSION_DARK_BLUE  ; Sprite 7: explosion dark blue layer
  ld (sprite7_pat), a
  ld a, DARK_BLUE                 ; Sprite 7 color = DARK_BLUE
  ld (sprite7_color), a
  ret                             ; Return (BC, DE, HL preserved)


; ==============================================================================
; Routine:      update_enemy
; Description:  Updates the enemy (sprite6/sprite7): when alive, moves 1 pixel
;               left per frame (wrapping continuously 0 -> 255) and cycles
;               through enemy_0, enemy_1, and enemy_2 patterns every 4 frames;
;               when exploding, counts down enemy_explode_timer and hides both
;               sprites off-screen when done.
; Destroys:     A, DE, HL
; ==============================================================================
update_enemy:
  ld a, (enemy_state)             ; Load enemy state (0=dead, 1=alive, 2=exploding)
  cp ENEMY_STATE_ALIVE            ; Alive?
  jr z, .update_enemy_alive       ; Yes -> move left and run spin animation
  cp ENEMY_STATE_EXPLODING        ; Exploding?
  ret nz                          ; Dead/hidden -> nothing to do

  ; --- Exploding: count down and hide sprites once finished ---
  ld hl, enemy_explode_timer      ; Point to explosion countdown
  dec (hl)                        ; Decrement remaining frames
  ret nz                          ; Keep showing explosion sprite
  xor a                           ; A = ENEMY_STATE_DEAD (0)
  ld (enemy_state), a             ; Mark enemy dead
  ld a, SPRITE_OFFSCREEN_Y        ; Hide off-screen without SAT $D0 stop
  ld (sprite6_y), a               ; Hide Sprite 6
  ld (sprite7_y), a               ; Hide Sprite 7
  ret                             ; Return to caller

.update_enemy_alive:
  ld a, (sprite6_x)               ; Load current enemy X coordinate
  dec a                           ; Move 1 pixel left (wraps 0 -> 255)
  ld (sprite6_x), a               ; Update Sprite 6 (gray layer) X in shadow_sat
  ld (sprite7_x), a               ; Update Sprite 7 (white layer) X in shadow_sat

  ld a, (enemy_anim_timer)        ; Load enemy animation frame counter (0..11)
  inc a                           ; Advance by 1 frame
  cp ENEMY_ANIM_LEN               ; Reached end of 3-frame cycle (12)?
  jr c, .update_enemy_ok          ; No -> keep counter
  xor a                           ; Yes -> wrap back to 0
.update_enemy_ok:
  ld (enemy_anim_timer), a        ; Store updated counter
  srl a                           ; Divide by 2
  srl a                           ; A = frame index (0, 1, or 2)
  add a, a                        ; A = byte offset into 2-byte pair table (0, 2, 4)
  ld e, a                         ; DE = table offset
  ld d, 0                         ;
  ld hl, enemy_anim_frames        ; Table of (gray, white) pattern pairs
  add hl, de                      ; HL = &enemy_anim_frames[frame]
  ld a, (hl)                      ; Read gray layer pattern
  ld (sprite6_pat), a             ; Update Sprite 6 pattern in shadow_sat
  inc hl                          ; Advance to white layer pattern
  ld a, (hl)                      ; Read white layer pattern
  ld (sprite7_pat), a             ; Update Sprite 7 pattern in shadow_sat
  ret                             ; Return to caller

enemy_anim_frames:
  defb SPRITE_ENEMY_GRAY,   SPRITE_ENEMY_WHITE
  defb SPRITE_ENEMY_1_GRAY, SPRITE_ENEMY_1_WHITE
  defb SPRITE_ENEMY_2_GRAY, SPRITE_ENEMY_2_WHITE
