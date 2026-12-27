; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Non-Mobile Ground Cannon Configuration (Bank 2: Rows 17-18, Cols 15-16) ---
CANNON_ROW:          equ 17       ; Top tile row of 2x2 cannon (Bank 2 row 1)
CANNON_COL:          equ 15       ; Left tile column of 2x2 cannon
CANNON_X:            equ CANNON_COL * 8 ; Screen X of cannon (120)
CANNON_Y:            equ CANNON_ROW * 8 ; Top screen Y of 2x2 cannon (136)
CANNON_H:            equ 16       ; Height of 2x2 cannon (136..151)
CANNON_VRAM1:        equ VRAM_PNT + CANNON_ROW * SCREEN_COLS + CANNON_COL
CANNON_VRAM2:        equ CANNON_VRAM1 + SCREEN_COLS
CANNON_DIR_RIGHT:    equ 0        ; cannon0_* (player X >= cannon X)
CANNON_DIR_LEFT:     equ 1        ; cannon1_* (player X <  cannon X)

; --- Cannon Projectile Spawn Configuration (Uses enemy_shot.asm Slot 0) ---
CANNON_SHOT_SLOT:    equ 0        ; Dedicated slot in enemy_shot_active (max 1 visible)
CANNON_SHOT_Y:       equ CANNON_Y + 6  ; Barrel Y (142..143, rows 6-7 of row 17)
CANNON_SHOT_X_LEFT:  equ CANNON_X - 2  ; Left muzzle spawn X (118)
CANNON_SHOT_X_RIGHT: equ CANNON_X + 16 ; Right muzzle spawn X (136)
CANNON_SHOT_COLOR:   equ RED      ; Projectile color (RED)


; ==============================================================================
; Routine:      reset_cannon_state
; Description:  Initializes cannon tracking state for stage start (facing left
;               to match the initial screenmap tiles, with no VBlank redraw
;               pending).
; Outputs:      cannon_dir = CANNON_DIR_LEFT, cannon_dirty = 0
; Destroys:     A
; ==============================================================================
reset_cannon_state:
  xor a                           ; A = 0
  ld (cannon_dirty), a            ; Screenmap already starts with cannon1 (left)
  ld a, CANNON_DIR_LEFT           ; Player starts at X=20 < 120 -> facing left
  ld (cannon_dir), a              ; Store initial cannon direction
  ret                             ; Return to caller


; ==============================================================================
; Routine:      update_cannon
; Description:  1. Tracks player X: chooses cannon1 (left) when player X <
;                  CANNON_X (120) or cannon0 (right) when X >= 120, setting
;                  cannon_dirty only when the facing changes.
;               2. Fires a RED cannon_shoot via spawn_enemy_shot (slot 0) only
;                  if the player is alive, no cannon shot is currently visible,
;                  and the player's vertical hitbox overlaps the cannon's Y
;                  band (136..151).
; Destroys:     A, BC, DE, HL
; ==============================================================================
update_cannon:
  ; --- 1. Update Facing Direction Based on Player X ---
  ld a, (sprite0_x)               ; Load player screen X coordinate
  cp CANNON_X                     ; Is player X < cannon X (120)?
  ld b, CANNON_DIR_RIGHT          ; Default: player X >= cannon X -> cannon0 (right)
  jr nc, .update_cannon_compare   ; X >= 120 -> keep right
  ld b, CANNON_DIR_LEFT           ; X < 120 -> cannon1 (left)
.update_cannon_compare:
  ld a, (cannon_dir)              ; Compare with current cannon direction
  cp b                            ; Unchanged?
  jr z, .update_cannon_try_fire   ; Yes -> skip redraw, check firing trigger
  ld a, b                         ; Store new direction
  ld (cannon_dir), a              ; Save active cannon direction
  ld a, 1                         ; Mark dirty for next VBlank redraw
  ld (cannon_dirty), a            ; Queue draw_cannon

  ; --- 2. Fire Only If Player Alive, No Shot Visible, & Player Y Aligned ---
.update_cannon_try_fire:
  ld a, (player_alive)            ; Do not fire after player is dead
  or a
  ret z
  ld a, (enemy_shot_active + CANNON_SHOT_SLOT) ; Is a cannon shot already visible?
  or a
  ret nz                          ; Yes -> wait until it disappears

  ; Compute player form-specific vertical hitbox (A = py, C = height)
  ld c, PLAYER_HIT_H              ; Default: robot / transforming height (16 px)
  ld a, (sprite0_y)               ; Load player SAT Y
  inc a                           ; Convert to screen Y (0..191)
  ld b, a                         ; Save screen Y in B
  ld a, (player_state)            ; Check current player form
  cp PLAYER_STATE_SPACESHIP       ; In spaceship mode?
  ld a, b                         ; Restore screen Y (preserves Z flag)
  jr nz, .cannon_check_y          ; Robot -> use full 16 px height
  add a, SHIP_HIT_Y_OFF           ; Spaceship hull starts at row 4
  ld c, SHIP_HIT_H                ; Spaceship hull height (7 px)

.cannon_check_y:
  sub CANNON_Y                    ; A = py - CANNON_Y (C set if py < 136)
  jr c, .cannon_player_above      ; Player above cannon -> test (136 - py) < player_h
  cp CANNON_H                     ; py >= 136: overlap iff (py - 136) < 16
  ret nc                          ; Below cannon -> do not fire
  jr .cannon_fire                 ; Y aligned -> fire!

.cannon_player_above:
  neg                             ; A = CANNON_Y - py
  cp c                            ; Overlap iff (136 - py) < player_h (16 or 7)
  ret nc                          ; Above cannon -> do not fire

.cannon_fire:
  ld a, (cannon_dir)              ; Choose muzzle X & direction from facing
  or a                            ; CANNON_DIR_RIGHT (0)?
  jr nz, .cannon_fire_left        ; No -> fire left
  ld b, ENEMY_SHOT_DIR_RIGHT      ; Flying right
  ld d, CANNON_SHOT_X_RIGHT       ; Right muzzle X (136)
  jr .cannon_fire_spawn
.cannon_fire_left:
  ld b, ENEMY_SHOT_DIR_LEFT       ; Flying left
  ld d, CANNON_SHOT_X_LEFT        ; Left muzzle X (118)
.cannon_fire_spawn:
  ld e, CANNON_SHOT_Y - SPRITE_Y_BIAS ; Barrel SAT Y (141 -> screen Y 142)
  ld c, CANNON_SHOT_COLOR         ; RED
  ld a, CANNON_SHOT_SLOT          ; Dedicated cannon shot slot (0)
  jp spawn_enemy_shot             ; Spawn projectile via enemy_shot.asm & return


; ==============================================================================
; Routine:      draw_cannon
; Description:  Swaps the 2x2 cannon tiles in VRAM_PNT (rows 17-18, cols 15-16)
;               using print_text from text.asm. Call during VBlank only.
; Destroys:     A, DE, HL
; ==============================================================================
draw_cannon:
  xor a                           ; A = 0
  ld (cannon_dirty), a            ; Clear dirty flag

  ld a, (cannon_dir)              ; 0 = right (cannon0), 1 = left (cannon1)
  or a                            ; Facing right?
  ld hl, cannon0_tiles            ; Default: cannon0 (right) tile strings
  jr z, .draw_cannon_write        ; Yes -> draw cannon0
  ld hl, cannon1_tiles            ; No -> draw cannon1 (left) tile strings

.draw_cannon_write:
  di                              ; Protect VDP address latch during VBlank
  ld de, CANNON_VRAM1             ; Top row of 2x2 cannon (row 17, col 15)
  call print_text                 ; Write 2 top tiles (HL now points at 0)
  inc hl                          ; Advance HL to bottom-row 2-tile string
  ld de, CANNON_VRAM2             ; Bottom row of 2x2 cannon (row 18, col 15)
  call print_text                 ; Write 2 bottom tiles
  ei                              ; Re-enable interrupts
  ret                             ; Return to caller


; Zero-terminated Bank 2 tile-ID pairs for print_text (pinned in screenmaps.txt)
cannon0_tiles:
  defb $04, $05, 0                ; cannon0_up_left, cannon0_up_right
  defb $06, $07, 0                ; cannon0_down_left, cannon0_down_right

cannon1_tiles:
  defb $08, $09, 0                ; cannon1_up_left, cannon1_up_right
  defb $0A, $0B, 0                ; cannon1_down_left, cannon1_down_right
