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
  ; --- 1. Blank Display & Clear Screen / Sprites ---
  call disable_display            ; Blank screen via DISSCR and leave DI set
  call clear_screen2              ; Blank tile 0 in all banks & clear Name Table
  xor a                           ; A = 0 active sprites (fill SAT with $D0)
  call init_sprite_attributes     ; Clear shadow_sat and upload to VRAM_SAT

  ; --- 2. Load Bank 1 Text Font & Print Victory Message ---
  ld de, VRAM_PGT_BANK1           ; Rows 10 and 12 both live in Bank 1 (rows 8-15)
  call load_text_font             ; Load 0-9, A-Z, and space at ASCII tile IDs
  ld hl, won_line1_text           ; Source: "CONGRATULATIONS"
  ld de, WON_LINE1_VRAM           ; Destination: row 10, column 8
  call print_text                 ; Write line 1 to the Name Table
  ld hl, won_line2_text           ; Source: "THE GALAXY IS AT PEACE"
  ld de, WON_LINE2_VRAM           ; Destination: row 12, column 5
  call print_text                 ; Write line 2 to the Name Table

  ; --- 3. Re-enable Display & Wait 3 Seconds (180 Frames) ---
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank

  ld b, WON_FRAMES                ; B = 180 VBlank frames (~3 seconds at 60 Hz)
.won_loop:
  call wait_vsync                 ; Wait for next VBlank (preserves B)
  djnz .won_loop                  ; Loop until all 180 frames have elapsed

  ; --- 4. Return to Intro State ---
  ld a, STATE_INTRO               ; Select intro screen as next state
  ld (game_state), a              ; Store next state for main_loop dispatcher
  ret                             ; Return cleanly to main_loop


; Victory screen text (ASCII = tile ID, zero-terminated)
won_line1_text:
  defb "CONGRATULATIONS", 0
won_line2_text:
  defb "THE GALAXY IS AT PEACE", 0
