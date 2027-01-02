; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Top-Level Game States (Index into game_state_table) ---
STATE_INTRO:     equ 0            ; Intro title & attract-mode screen
STATE_GAME_OVER: equ 1            ; Game over screen
STATE_STAGE1:    equ 2            ; Stage 1 gameplay screen
STATE_WON:           equ 3        ; Victory screen
STATE_STAGE2:        equ 4        ; Stage 2 gameplay screen
STATE_STAGE_BONUS_1: equ 5        ; Bonus Stage 1 gameplay screen

main:
  ld sp, $F380                    ; Move stack pointer to top of user RAM
  call map_page2_rom              ; Map 32 KB cartridge ROM into Page 2 ($8000-$BFFF)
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
  defw intro                      ; STATE_INTRO         (0)
  defw game_over                  ; STATE_GAME_OVER     (1)
  defw stage1                     ; STATE_STAGE1        (2)
  defw won                        ; STATE_WON           (3)
  defw stage2                     ; STATE_STAGE2        (4)
  defw stage_bonus_1              ; STATE_STAGE_BONUS_1 (5)


; ==============================================================================
; Routine:      map_page2_rom
; Description:  Maps Page 2 ($8000-$BFFF) to the same cartridge slot currently
;               active in Page 1 ($4000-$7FFF), handling both unexpanded and
;               expanded (secondary) slots via BIOS RSLREG ($0138) and ENASLT
;               ($0024). Must execute while running inside Page 1 ($4000-$7FFF).
; Destroys:     A, BC, DE, HL
; ==============================================================================
map_page2_rom:
  call RSLREG                     ; A = PPI $A8 (bits 3-2 = Page 1 primary slot)
  rrca                            ; Shift Page 1 primary slot into bits 1-0
  rrca
  and %00000011                   ; A = primary slot of Page 1 (0..3)
  ld c, a                         ; Save primary slot in C
  ld b, 0
  ld hl, EXPTBL                   ; $FCC1: bit 7 = 1 if primary slot is expanded
  add hl, bc
  ld a, (hl)                      ; Read expansion flag for this primary slot
  and $80                         ; Keep bit 7 (F = expanded flag)
  or c                            ; Merge primary slot into bits 1-0 (F00000PP)
  ld c, a
  bit 7, c                        ; Is this primary slot expanded?
  jr z, .map_page2_apply          ; Unexpanded -> C already holds valid slot ID

  inc hl                          ; Advance +4 from EXPTBL ($FCC1) to SLTTBL ($FCC5)
  inc hl
  inc hl
  inc hl
  ld a, (hl)                      ; Read current secondary slot mirror
  and %00001100                   ; Keep Page 1 secondary slot (bits 3-2 = SS)
  or c                            ; A = full slot ID (F000SSPP)
.map_page2_apply:
  ld h, $80                       ; Page 2 base address ($8000-$BFFF)
  jp ENASLT                       ; BIOS ($0024): map cartridge into Page 2 & return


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

  ; --- 6. Reset System State ---
  xor a                           ; A = 0
  ld (frame_count), a             ; Reset frame counter in RAM
  ld (vsync_flag), a              ; Clear VBlank flag before hook is used
  ld (fx_ptr), a                  ; Clear active FX stream pointer (low byte)
  ld (fx_ptr + 1), a              ; Clear active FX stream pointer (high byte)

  ; --- 7. Initialize scoreboard ---
  call init_scoreboard            ; Clear score, hiscore, and score_dirty once at boot
  
  ; --- 8. Initiate sound hardware (PSG) ---
  call init_psg                   ; Silence & pre-arm PSG registers for FX (under DI)

  ; -- 9. Install VBlank hook ---
  call install_vblank_hook        ; Backup HTIMI and install custom VBlank handler

  ret
