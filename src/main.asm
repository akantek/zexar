; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

main:
  ld sp, $F380                    ; Move stack pointer to top of user RAM
  di                              ; Disable interrupts during startup
  call boot                       ; Initialize hardware, SCREEN 2, and static VRAM assets
  jp intro                        ; Jump to intro state (no return address pushed)


; ==============================================================================
; Routine:      boot
; Description:  Initializes MSX1 video mode (SCREEN 2, 16x16 sprites), colors,
;               disables key click, uploads sprite patterns, and installs the
;               VBlank hook while the display is blanked and interrupts are
;               disabled. Tile patterns, colors, and the Name Table are loaded
;               per screen by draw_screen_map (see intro).
;
; Destroys:
;   A, BC, DE, HL
; ==============================================================================
boot:
  ; --- 1. Disable Keyboard Click (CLICK OFF) ---
  xor a                           ; A = 0
  ld (CLIKSW), a                  ; Set key click switch ($F3DB) to 0 (Off)

  ; --- 2. Configure Default Colors (COLOR 15, 1, 1) ---
  ld a, WHITE                     ; Load foreground color (15)
  ld (FORCLR), a                  ; Store in BIOS foreground variable ($F3E9)
  ld a, BLACK                     ; Load background/border color (1)
  ld (BAKCLR), a                  ; Store in BIOS background variable ($F3EA)
  ld (BDRCLR), a                  ; Store in BIOS border variable ($F3EB)

  ; --- 3. Initialize SCREEN 2 (Graphics II) ---
  ld a, 2                         ; Select SCREEN 2 mode
  call CHGMOD                     ; BIOS ($005F): Init SCREEN 2 & apply colors (enables EI)

  ; --- 4. Enable 16x16 Sprites & Blank Display for Safe Fast VRAM Upload ---
  di                              ; Disable interrupts before direct VDP register write
  call enable_16x16_sprites       ; Set 16x16 sprite mode in RG1SAV and VDP R#1
  call DISSCR                     ; BIOS ($0041): Blank display (preserves 16x16 in R#1)

  ; --- 5. Load Static Sprite Patterns into VRAM ---
  di                              ; Re-disable interrupts (CHGMOD/DISSCR re-enabled EI)
  call load_sprite_patterns       ; Copy 16x16 sprite patterns into VRAM_SPT ($3800)

  ; --- 6. Install VBlank Hook ---
  xor a                           ; A = 0
  ld (frame_count), a             ; Reset frame counter in RAM
  ld (vsync_flag), a              ; Clear VBlank flag before hook is used
  call install_vblank_hook        ; Backup HTIMI and install custom VBlank handler

  ret                             ; Return to main (display blanked, interrupts disabled)
