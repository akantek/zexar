; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Non-Mobile Ground Cannon Configuration (Bank 2: Rows 17-18, Cols 15-16) ---
CANNON_ROW:       equ 17          ; Top tile row of 2x2 cannon (Bank 2 row 1)
CANNON_COL:       equ 15          ; Left tile column of 2x2 cannon
CANNON_X:         equ CANNON_COL * 8 ; Screen X of cannon (120)
CANNON_VRAM1:     equ VRAM_PNT + CANNON_ROW * SCREEN_COLS + CANNON_COL
CANNON_VRAM2:     equ CANNON_VRAM1 + SCREEN_COLS
CANNON_DIR_RIGHT: equ 0           ; cannon0_* (player X >= cannon X)
CANNON_DIR_LEFT:  equ 1           ; cannon1_* (player X <  cannon X)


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
; Description:  Chooses cannon1 (left) when player X < CANNON_X (120) or
;               cannon0 (right) when player X >= CANNON_X. Sets cannon_dirty
;               only when the facing changes so VBlank redraws the 2x2 Name
;               Table tiles via print_text.
; Destroys:     A, B
; ==============================================================================
update_cannon:
  ld a, (sprite0_x)               ; Load player screen X coordinate
  cp CANNON_X                     ; Is player X < cannon X (120)?
  ld b, CANNON_DIR_RIGHT          ; Default: player X >= cannon X -> cannon0 (right)
  jr nc, .update_cannon_compare   ; X >= 120 -> keep right
  ld b, CANNON_DIR_LEFT           ; X < 120 -> cannon1 (left)
.update_cannon_compare:
  ld a, (cannon_dir)              ; Compare with current cannon direction
  cp b                            ; Unchanged?
  ret z                           ; Yes -> no VRAM update needed
  ld a, b                         ; Store new direction
  ld (cannon_dir), a              ; Save active cannon direction
  ld a, 1                         ; Mark dirty for next VBlank redraw
  ld (cannon_dirty), a            ; Queue draw_cannon
  ret                             ; Return to caller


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
