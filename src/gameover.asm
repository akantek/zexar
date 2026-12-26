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
  ; --- 1. Blank Display & Clear Screen / Sprites ---
  call disable_display            ; Blank screen via DISSCR and leave DI set
  call clear_screen2              ; Blank tile 0 in all banks & clear Name Table
  xor a                           ; A = 0 active sprites (fill SAT with $D0)
  call init_sprite_attributes     ; Clear shadow_sat and upload to VRAM_SAT

  ; --- 2. Load Bank 1 Text Font & Print "GAME OVER" ---
  ld de, VRAM_PGT_BANK1           ; Row 11 lives in Bank 1 (rows 8-15)
  call load_text_font             ; Load 0-9, A-Z, and space at ASCII tile IDs
  ld hl, game_over_text           ; Source: "GAME OVER" string
  ld de, GAME_OVER_VRAM           ; Destination: row 11, column 11
  call print_text                 ; Write string to the Name Table

  ; --- 3. Re-enable Display & Wait 3 Seconds (180 Frames) ---
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank

  ld b, GAME_OVER_FRAMES          ; B = 180 VBlank frames (~3 seconds at 60 Hz)
.game_over_loop:
  call wait_vsync                 ; Wait for next VBlank (preserves B)
  djnz .game_over_loop            ; Loop until all 180 frames have elapsed

  ; --- 4. Return to Intro State ---
  ld a, STATE_INTRO               ; Select intro screen as next state
  ld (game_state), a              ; Store next state for main_loop dispatcher
  ret                             ; Return cleanly to main_loop


; "GAME OVER" text (ASCII = tile ID, zero-terminated)
game_over_text:
  defb "GAME OVER", 0
