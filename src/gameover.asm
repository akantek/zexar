; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Game Over Configuration ---
GAME_OVER_FRAMES: equ 180         ; Display duration: 3 seconds at 60 Hz
GAME_OVER_ROW:    equ 11          ; Centered row (Bank 1: rows 8-15)
GAME_OVER_COL:    equ 11          ; Centered column for 9-char "GAME OVER"
GAME_OVER_VRAM:   equ VRAM_PNT + GAME_OVER_ROW * SCREEN_COLS + GAME_OVER_COL


; ==============================================================================
; Routine:      game_over
; Description:  Disables display, clears SCREEN 2, hides all hardware sprites,
;               loads the ASCII text font into Bank 1, prints "GAME OVER" in
;               the middle of the screen, waits 3 seconds (180 VBlanks), then
;               sets game_state = STATE_INTRO and returns to main_loop.
;
; Control Flow: Called from main_loop via dispatch_state; returns via RET.
; ==============================================================================
game_over:
  call prepare_text_screen        ; Blank display, clear screen/sprites, load Bank 1 font
  ld hl, game_over_text           ; Source: "GAME OVER" string
  ld de, GAME_OVER_VRAM           ; Destination: row 11, column 11
  call print_text                 ; Write string to the Name Table
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank
  ld b, GAME_OVER_FRAMES          ; Wait 3 seconds (180 frames at 60 Hz)
  call wait_frames

  ld a, STATE_INTRO               ; Select intro screen as next state
  ld (game_state), a              ; Store next state for main_loop dispatcher
  ret                             ; Return cleanly to main_loop


; "GAME OVER" text (ASCII = tile ID, zero-terminated)
game_over_text:
  defb "GAME OVER", 0
