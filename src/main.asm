; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Top-Level Game States (Index into game_state_table) ---
STATE_INTRO:     equ 0            ; Intro title & attract-mode screen
STATE_GAME_OVER: equ 1            ; Game over screen
STATE_STAGE1:    equ 2            ; Stage 1 gameplay screen
STATE_WON:       equ 3            ; Victory screen

main:
  ld sp, $F380                    ; Move stack pointer to top of user RAM
  di                              ; Disable interrupts during startup
  call boot                       ; Initialize hardware, SCREEN 2, and static VRAM assets

  ld a, STATE_INTRO               ; Start game in intro state
  ld (game_state), a              ; Store initial state in RAM

main_loop:
  ld a, (game_state)              ; Read current state index (0, 1, ...)
  call dispatch_state             ; Run active screen routine until it returns
  jr main_loop                    ; Dispatch the next state chosen by that screen


; ==============================================================================
; Routine:      dispatch_state
; Description:  Looks up game_state_table[A] and tail-jumps to the screen
;               routine so its RET returns directly to main_loop.
; Inputs:       A = Game state index (STATE_*)
; Destroys:     A, DE, HL (plus whatever the target screen routine destroys)
; ==============================================================================
dispatch_state:
  add a, a                        ; A = state * 2 (2 bytes per table entry)
  ld e, a                         ; DE = byte offset into game_state_table
  ld d, 0                         ; Zero-extend offset into DE
  ld hl, game_state_table         ; Base address of state routine table
  add hl, de                      ; HL = &game_state_table[state]
  ld e, (hl)                      ; Read low byte of target routine address
  inc hl                          ; Advance to high byte
  ld d, (hl)                      ; Read high byte of target routine address
  ex de, hl                       ; HL = target screen routine address
  jp (hl)                         ; Tail-jump: screen's RET returns to main_loop

game_state_table:
  defw intro                      ; STATE_INTRO     (0)
  defw game_over                  ; STATE_GAME_OVER (1)
  defw stage1                     ; STATE_STAGE1    (2)
  defw won                        ; STATE_WON       (3)


; ==============================================================================
; Routine:      boot
; Description:  Initializes MSX1 video mode (SCREEN 2, 16x16 sprites), colors,
;               disables key click, uploads sprite patterns, and installs the
;               VBlank hook while the display is blanked and interrupts are
;               disabled. Tile patterns, colors, and the Name Table are loaded
;               per screen by draw_screen_map (intro/stage1) or text.asm
;               (game_over/won).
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
  call disable_display            ; Blank display (preserves 16x16 in R#1) & keep DI

  ; --- 5. Load Static Sprite Patterns into VRAM ---
  call load_sprite_patterns       ; Copy 16x16 sprite patterns into VRAM_SPT ($3800)

  ; --- 6. Reset System State & Install VBlank Hook ---
  xor a                           ; A = 0
  ld (frame_count), a             ; Reset frame counter in RAM
  ld (vsync_flag), a              ; Clear VBlank flag before hook is used
  ld (fx_ptr), a                  ; Clear active FX stream pointer (low byte)
  ld (fx_ptr + 1), a              ; Clear active FX stream pointer (high byte)
  ld (score), a                   ; Clear score (tens/ones)
  ld (score + 1), a               ; Clear score (thousands/hundreds)
  ld (score + 2), a               ; Clear score (ten-thousands)
  ld (hiscore), a                 ; Clear high score once at boot (persists across runs)
  ld (hiscore + 1), a             ; Clear high score (thousands/hundreds)
  ld (hiscore + 2), a             ; Clear high score (ten-thousands)
  ld (score_dirty), a             ; No scoreboard redraw pending
  call init_psg                   ; Silence & pre-arm PSG registers for FX (under DI)
  call install_vblank_hook        ; Backup HTIMI and install custom VBlank handler

  ret                             ; Return to main (display blanked, interrupts disabled)
