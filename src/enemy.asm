; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Enemy Animation Configuration ---
ENEMY_ANIM_LEN: equ 12            ; 3 enemy animation frames x 4 VBlanks each


; ==============================================================================
; Routine:      update_enemy
; Description:  Cycles the enemy sprite (sprite6/sprite7) through enemy_0,
;               enemy_1, and enemy_2 patterns every 4 frames.
; Destroys:     A, DE, HL
; ==============================================================================
update_enemy:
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
