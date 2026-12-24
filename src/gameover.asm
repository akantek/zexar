; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Game Over Configuration ---
GAME_OVER_FRAMES: equ 180         ; Display duration: 3 seconds at 60 Hz


; ==============================================================================
; Routine:      game_over
; Description:  Disables display, draws game_over_screen, hides all hardware
;               sprites, waits 3 seconds (GAME_OVER_FRAMES VBlanks), then jumps
;               back to intro (which resets intro state and sprites).
;
; Control Flow: Reached via JP from intro; exits via JP back to intro (no stack
;               return address used).
; ==============================================================================
game_over:
  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call DISSCR                     ; BIOS ($0041): Disable display (enables EI)
  di                              ; Re-disable interrupts before VDP port access

  ; --- 2. Load & Draw Game Over Screen Map ---
  ld hl, game_over_screen         ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT

  ; --- 3. Hide All Hardware Sprites ---
  xor a                           ; A = 0 active sprites (fill SAT with $D0)
  call init_sprite_attributes     ; Clear shadow_sat and upload to VRAM_SAT

  ; --- 4. Re-enable Display & Wait 3 Seconds (180 Frames) ---
  xor a                           ; A = 0
  ld (vsync_flag), a              ; Clear any stale VBlank flag before loop
  call ENASCR                     ; BIOS ($0044): Turn display on (enables EI)
  ei                              ; Ensure interrupts are enabled for wait_vsync

  ld b, GAME_OVER_FRAMES          ; B = 180 VBlank frames (~3 seconds at 60 Hz)
.game_over_loop:
  call wait_vsync                 ; Wait for next VBlank (preserves B)
  djnz .game_over_loop            ; Loop until all 180 frames have elapsed

  ; --- 5. Return to Intro Screen ---
  jp intro                        ; Restart intro (re-draws map, sprites, slow blink)
