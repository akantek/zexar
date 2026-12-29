; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Victory Screen Configuration ---
WON_FRAMES:     equ 180           ; Display duration: 3 seconds at 60 Hz
WON_LINE1_ROW:  equ 10            ; First line row (Bank 1: rows 8-15)
WON_LINE1_COL:  equ 8             ; Centered column for 15-char "CONGRATULATIONS"
WON_LINE1_VRAM: equ VRAM_PNT + WON_LINE1_ROW * SCREEN_COLS + WON_LINE1_COL
WON_LINE2_ROW:  equ 12            ; Second line row (Bank 1: rows 8-15)
WON_LINE2_COL:  equ 5             ; Centered column for 22-char "THE GALAXY IS AT PEACE"
WON_LINE2_VRAM: equ VRAM_PNT + WON_LINE2_ROW * SCREEN_COLS + WON_LINE2_COL


; ==============================================================================
; Routine:      won
; Description:  Disables display, clears SCREEN 2, hides all hardware sprites,
;               loads the ASCII text font into Bank 1, prints the victory
;               message centered on rows 10 and 12, waits 3 seconds (180
;               VBlanks), then sets game_state = STATE_INTRO and returns to
;               main_loop.
;
; Control Flow: Called from main_loop via dispatch_state; returns via RET.
; ==============================================================================
won:
  call prepare_text_screen        ; Blank display, clear screen/sprites, load Bank 1 font
  ld hl, won_line1_text           ; Source: "CONGRATULATIONS"
  ld de, WON_LINE1_VRAM           ; Destination: row 10, column 8
  call print_text                 ; Write line 1 to the Name Table
  ld hl, won_line2_text           ; Source: "THE GALAXY IS AT PEACE"
  ld de, WON_LINE2_VRAM           ; Destination: row 12, column 5
  call print_text                 ; Write line 2 to the Name Table
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank
  ld b, WON_FRAMES                ; Wait 3 seconds (180 frames at 60 Hz)
  call wait_frames

  ld a, STATE_INTRO               ; Select intro screen as next state
  ld (game_state), a              ; Store next state for main_loop dispatcher
  ret                             ; Return cleanly to main_loop


; Victory screen text (ASCII = tile ID, zero-terminated)
won_line1_text:
  defb "CONGRATULATIONS", 0
won_line2_text:
  defb "THE GALAXY IS AT PEACE", 0
