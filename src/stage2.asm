; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

STAGE2_TITLE_FRAMES:   equ 120    ; "STAGE 2" title card duration (2 seconds at 60 Hz)
STAGE2_TITLE_ROW:      equ 11     ; Title row (Bank 1: rows 8-15)
STAGE2_TITLE_COL:      equ 12     ; Title column (centers the 7-char string)
STAGE2_TITLE_VRAM:     equ VRAM_PNT + STAGE2_TITLE_ROW * SCREEN_COLS + STAGE2_TITLE_COL

stage2:
  ; --- 0. Show "STAGE 2" Title Card for 2 Seconds (120 Frames) ---
  call print_stage2               ; Clear screen, print "STAGE 2", wait 120 frames

  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call disable_display            ; Blank screen via DISSCR and leave DI set

  ; --- 2. Load & Draw Stage 1 Screen Map + Bank 0 Scoreboard + Boss Tiles ---
  ld hl, stage2_screen            ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT
  call load_scoreboard            ; Load Bank 0 HUD digits & draw SCORE/HISCORE/REST

  call ENASCR

.stage2_loop:
.stage2_vblank_trace_start:
.stage2_vblank_trace_end:
  jp .stage2_loop                 ; Keep running Stage 2 during death delay
.stage2_player_dead:
.stage2_game_over:
  ret                             ; Return to main_loop -> dispatches game_over

; ==============================================================================
; Routine:      print_stage2
; Description:  Shows the "STAGE 2" title card: blanks the display, clears the
;               screen, hides all sprites, prints "STAGE 2" centered on row 11,
;               turns the display on, and waits STAGE2_TITLE_FRAMES (120 frames
;               = 2 seconds at 60 Hz). Returns with the display ON and
;               interrupts enabled.
; Destroys:     A, BC, DE, HL
; ==============================================================================
print_stage2:
  call prepare_text_screen        ; Blank display, clear screen/sprites, load Bank 1 font
  ld hl, stage2_title_text        ; Source: "STAGE 2" string
  ld de, STAGE2_TITLE_VRAM        ; Destination: row 11, column 12
  call print_text                 ; Write string to the Name Table
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank
  ld b, STAGE2_TITLE_FRAMES       ; Wait 2 seconds (120 frames at 60 Hz)
  jp wait_frames                  ; Wait and return to stage2


; "STAGE 2" title card text (ASCII = tile ID, zero-terminated)
stage2_title_text:
  defb "STAGE 2", 0

