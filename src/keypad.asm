; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Key Bits in Register A as Returned by scan_keypad (0 = pressed) ---
KEY_SPACE_BIT:          equ 0   ; Space Bar
KEY_SHIFT_BIT:          equ 1   ; SHIFT
KEY_CTRL_BIT:           equ 2   ; CTRL
KEY_LEFT_BIT:           equ 4   ; Left Arrow
KEY_UP_BIT:             equ 5   ; Up Arrow
KEY_DOWN_BIT:           equ 6   ; Down Arrow
KEY_RIGHT_BIT:          equ 7   ; Right Arrow

; --- Keyboard Matrix Rows Used by scan_keypad ---
KEYBOARD_ROW_MODIFIERS: equ 6   ; Row 6: SHIFT (bit 0), CTRL (bit 1)
KEYBOARD_ROW_ARROWS:    equ 8   ; Row 8: SPACE (bit 0), arrows (bits 4-7)

; ==============================================================================
; Routine:      scan_keypad
; Description:  Scans keyboard rows 6 and 8 for game input. Preserves PPI Port C
;               bits 4-7 (cassette motor, CAPS LED, key click) and blocks
;               interrupts during the scan so the BIOS keyboard ISR cannot
;               change the selected row mid-read. The caller's interrupt state
;               (enabled or disabled) is restored on return, so this routine
;               is safe to call from both the main loop (EI) and setup code (DI).
;
; Outputs:      A = 8-bit key state (0 = pressed, 1 = released; idle = $FF)
;                 Bit 7: Right Arrow
;                 Bit 6: Down Arrow
;                 Bit 5: Up Arrow
;                 Bit 4: Left Arrow
;                 Bit 3: (Unused, always 1)
;                 Bit 2: CTRL
;                 Bit 1: SHIFT
;                 Bit 0: Space Bar
;
; Destroys:     A, BC
;
; ------------------------------------------------------------------------------
; [!] NMOS Z80 "LD A, I" BUG - WHY STEP 1 READS THE INTERRUPT STATE TWICE
; ------------------------------------------------------------------------------
; How we save the caller's interrupt state:
;   'ld a, i' copies the CPU's IFF2 flip-flop into the P/V flag:
;     P/V = 1 (PE) -> interrupts were enabled  (EI)
;     P/V = 0 (PO) -> interrupts were disabled (DI)
;   We push that flag, run the scan under DI, then 'pop af' + 'ret po' / 'ei'
;   to leave interrupts exactly as the caller had them.
;
; The bug:
;   On the original NMOS Z80 used in MSX1 machines, if a maskable interrupt is
;   accepted *while* 'ld a, i' executes, the CPU clears IFF2 before the copy
;   into P/V completes. The ISR then runs and returns with EI as normal, but
;   P/V already reads 0 ("disabled") even though interrupts were enabled.
;
; Why it matters here (it would FREEZE the game, not just lag it):
;   1. VBlank IRQ hits exactly on 'ld a, i' -> P/V wrongly reports DI.
;   2. scan_keypad trusts that value and returns WITHOUT 'ei'.
;   3. The main loop calls wait_vsync with interrupts still disabled, so
;      vblank_hook can never set vsync_flag -> wait_vsync spins forever.
;   The window is only a few T-states once per frame, but scan_keypad runs at
;   nearly the same point after VBlank every frame, so on some machines the
;   collision could repeat rather than being a one-in-a-million event.
;
; The fix (standard Zilog workaround):
;   - The bug can only produce a false "disabled", never a false "enabled".
;     So if the first read says ENABLED (PE), it is always correct.
;   - If the first read says DISABLED (PO), read again:
;       * Interrupts truly disabled -> no IRQ can be accepted, second read
;         is also PO (correct).
;       * The bug hit -> the ISR has already run and returned with EI, so the
;         second read now correctly reports PE.
;   - The second read cannot be hit by the bug again in practice: the BIOS ISR
;     just acknowledged the VDP interrupt by reading its status register, and
;     the next VBlank IRQ is ~16.7 ms (one frame) away.
;
;   CMOS Z80s (and the R800 in MSX turbo R) do not have this bug; the second
;   read is simply skipped on them because the first read already returns PE.
; ==============================================================================
scan_keypad:
  ; --- 1. Save Interrupt State (NMOS-Safe) & Disable Interrupts ---
  ld a, i                         ; P/V = IFF2 (PE = enabled, PO = disabled*)
  jp pe, .scan_keypad_irq_known   ; PE is always trustworthy -> skip retry
  ld a, i                         ; *PO may be the NMOS bug: re-read IFF2 (see header)
.scan_keypad_irq_known:
  push af                         ; Save reliable interrupt state (P/V) on stack
  di                              ; Block BIOS ISR from switching rows mid-scan

  ; --- 2. Read Row 8 (Space + Arrow Keys) ---
  in a, (PPI_PORT_C)              ; Read current PPI Port C state
  and $F0                         ; Keep bits 4-7 (cassette motor, CAPS LED, click)
  ld b, a                         ; B = preserved upper bits for both row selects
  or KEYBOARD_ROW_ARROWS          ; Merge row 8 into bits 0-3
  out (PPI_PORT_C), a             ; Select row 8 without disturbing bits 4-7
  in a, (PPI_PORT_B)              ; Read row 8 columns (0 = pressed)
  and %11110001                   ; Keep arrows (bits 4-7) and Space (bit 0)
  ld c, a                         ; Save partial result in C

  ; --- 3. Read Row 6 (SHIFT + CTRL) ---
  ld a, b                         ; Restore preserved upper bits
  or KEYBOARD_ROW_MODIFIERS       ; Merge row 6 into bits 0-3
  out (PPI_PORT_C), a             ; Select row 6 without disturbing bits 4-7
  in a, (PPI_PORT_B)              ; Read row 6 columns (0 = pressed)
  and %00000011                   ; Keep SHIFT (bit 0) and CTRL (bit 1)
  add a, a                        ; Shift into bits 1-2 (SHIFT -> 1, CTRL -> 2)
  or c                            ; Merge with row 8 result
  or %00001000                    ; Force unused bit 3 to 1 so idle state = $FF
  ld c, a                         ; Save final key state in C

  ; --- 4. Restore Caller's Interrupt State ---
  pop af                          ; Restore saved P/V (IFF2) flag from step 1
  ld a, c                         ; A = final key state (LD does not affect flags)
  ret po                          ; Caller had interrupts disabled -> return with DI
  ei                              ; Caller had interrupts enabled -> re-enable them
  ret                             ; Return with A = key state
