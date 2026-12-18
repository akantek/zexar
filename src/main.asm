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
;               disables key click, and uploads static tile assets while the
;               display is blanked and interrupts are disabled.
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
  ld a, (RG1SAV)                  ; Read VDP Register 1 mirror ($F3E0)
  or $02                          ; Set Bit 1 (SI = 1) for 16x16 hardware sprites
  ld (RG1SAV), a                  ; Update VDP Register 1 mirror
  call DISSCR                     ; BIOS ($0041): Blank display & write RG1SAV to VDP R#1

  ; --- 5. Load Static Assets into VRAM ---
  di                              ; Re-disable interrupts (CHGMOD/DISSCR re-enabled EI)
  call load_tile_patterns         ; Copy tile patterns into all 3 SCREEN 2 VRAM banks

  ; --- 6. Install VBlank Hook ---
  xor a                           ; A = 0
  ld (frame_count), a             ; Reset frame counter in RAM
  ld (vsync_flag), a              ; Clear VBlank flag before hook is used
  call install_vblank_hook        ; Backup HTIMI and install custom VBlank handler

  ret                             ; Return to main (display blanked, interrupts disabled)

