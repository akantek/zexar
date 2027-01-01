; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 2 Meteor Animation Configuration ---
METEOR_ANIM_STEP:   equ 8                               ; VBlanks per rotation frame
METEOR_ANIM_FRAMES: equ 4                               ; 4 rotation angles (rot0..rot3)
METEOR_ANIM_LEN:    equ METEOR_ANIM_STEP * METEOR_ANIM_FRAMES ; 32-frame full spin cycle


; ==============================================================================
; Routine:      reset_meteor_state
; Description:  Resets the Stage 2 meteor rotation animation timer to frame 0
;               (meteor_rot0).
; Outputs:      enemy_anim_timer = 0
; Destroys:     A
; ==============================================================================
reset_meteor_state:
  xor a                           ; A = 0
  ld (enemy_anim_timer), a        ; Start rotation at frame 0 (rot0)
  ret                             ; Return to caller


; ==============================================================================
; Routine:      update_meteor
; Description:  Rotates the Stage 2 meteor in place (Sprites 6..7) by advancing
;               enemy_anim_timer across a 32-frame cycle (4 rotations x 8
;               VBlanks each) and looking up the (DARK_RED, RED) sprite pattern
;               pair in meteor_anim_frames. Leaves X and Y unchanged.
; Inputs:       enemy_anim_timer
; Outputs:      Updates enemy_anim_timer, sprite6_pat, and sprite7_pat in RAM
; Destroys:     A, DE, HL
; ==============================================================================
update_meteor:
  ld a, (enemy_anim_timer)        ; Load rotation counter (0..31)
  inc a                           ; Advance by 1 frame
  and METEOR_ANIM_LEN - 1         ; Wrap 0..31 (4 frames x 8 VBlanks)
  ld (enemy_anim_timer), a        ; Save updated counter

  srl a                           ; /2
  srl a                           ; /4
  srl a                           ; /8 -> rotation index (0..3)
  add a, a                        ; *2 -> byte offset into pair table (0, 2, 4, 6)
  ld e, a                         ; DE = table offset
  ld d, 0
  ld hl, meteor_anim_frames       ; Base of (dark_red, red) pattern table
  add hl, de                      ; HL = &meteor_anim_frames[frame]

  ld a, (hl)                      ; Dark red layer pattern
  ld (sprite6_pat), a             ; Update Sprite 6 pattern in shadow_sat
  inc hl                          ; Advance to red layer pattern
  ld a, (hl)                      ; Red layer pattern
  ld (sprite7_pat), a             ; Update Sprite 7 pattern in shadow_sat
  ret                             ; Return to caller


; Meteor 4-frame counter-clockwise rotation pattern table (dark_red, red)
meteor_anim_frames:
  defb SPRITE_METEOR_ROT0_DARK_RED, SPRITE_METEOR_ROT0_RED
  defb SPRITE_METEOR_ROT1_DARK_RED, SPRITE_METEOR_ROT1_RED
  defb SPRITE_METEOR_ROT2_DARK_RED, SPRITE_METEOR_ROT2_RED
  defb SPRITE_METEOR_ROT3_DARK_RED, SPRITE_METEOR_ROT3_RED
