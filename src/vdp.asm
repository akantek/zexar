; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; ==============================================================================
; Routine:      draw_tile_row
; Description:  Fills a sequence of VRAM addresses with a single Tile ID.
;               Extremely fast (24 T-states/byte), ideal for drawing floors or
;               walls while the screen display is disabled.
;
; [!] WARNING:  Interrupts MUST be disabled (execute 'di') before calling this
;               routine. If a VBlank interrupt fires during the VDP address setup,
;               the internal latch will corrupt and write data to the wrong VRAM
;               location.
;
; Inputs:
;   A  = Tile ID to draw
;   HL = VRAM Start Address (e.g., $1800 for top-left of SCREEN 2 Name Table)
;   B  = Number of sequential tiles to draw (1 to 256, where 0 = 256 tiles)
;
; Destroys:
;   A, B, D
; ==============================================================================
draw_tile_row:
  ; --- 1. Backup Tile ID ---
  ld d, a                         ; Save Tile ID in D while A is used for VDP setup

  ; --- 2. Set VRAM Write Address ---
  ld a, l                         ; Load low byte of VRAM address (A0-A7)
  out (VDP_CONTROL_PORT), a       ; Send low address byte to VDP control port

  ld a, h                         ; Load high byte of VRAM address (A8-A13)
  and $3F                         ; Clear VDP command bits (6-7) for 14-bit address
  or $40                          ; Set bit 6 to enable VDP VRAM write mode
  out (VDP_CONTROL_PORT), a       ; Send high byte and latch VRAM write address

  ; --- 3. Restore Tile ID ---
  ld a, d                         ; Restore Tile ID into A for the fill loop

  ; --- 4. Write Data to VDP ---
.fill_loop:
  out (VDP_DATA_PORT), a          ; Write Tile ID to VDP data port (11 T-states)
  djnz .fill_loop                 ; Decrement B, loop until B == 0 (13 T-states)

  ret                             ; Return to caller


; ==============================================================================
; Routine:      write_vram_large (MSX1 VERSION)
; Description:  Transfers a block of data from ROM or RAM to VRAM using a
;               16-bit byte counter. Safe to call during active display or
;               while the screen is disabled (50 Z80 T-states / 57 MSX1 T-states
;               per byte).
;
; [!] CRITICAL WARNING:
;   Interrupts MUST be disabled (execute 'di') before calling this routine.
;   (Note: MSX BIOS calls such as CHGMOD/CHGCLR/DISSCR re-enable interrupts.)
;   If an interrupt fires during the VDP address setup, the VDP latch
;   will be corrupted, writing data to the wrong VRAM address.
;
; Inputs:
;   HL = Source Address (ROM or RAM)
;   DE = Destination Address (VRAM, $0000-$3FFF)
;   BC = Length in bytes
;
; Notes:
;   - VRAM is 16 KB: DE bits 14-15 are ignored, so DE >= $4000 wraps
;     ($4000 -> $0000, $6000 -> $2000).
;   - The VDP address auto-increments and wraps from $3FFF to $0000, so
;     DE + BC must not exceed $4000 or the overflow silently overwrites
;     the start of VRAM (SCREEN 2 Pattern Generator Table).
;
; Outputs:
;   HL = Source + Length (points to the byte after the copied block, so
;        consecutive blocks can be sent without reloading HL)
;
; Destroys:
;   A, BC (DE is preserved)
; ==============================================================================
write_vram_large:
  ; --- 1. Validate Transfer Length ---
  ld a, b                         ; Load high byte of length into A
  or c                            ; Combine with low byte to test if BC == 0
  ret z                           ; Return immediately without touching VDP if 0

  ; --- 2. Set VRAM Write Address ---
  ld a, e                         ; Load low byte of VRAM address (A0-A7)
  out (VDP_CONTROL_PORT), a       ; Send low address byte to VDP control port

  ld a, d                         ; Load high byte of VRAM address (A8-A13)
  and $3F                         ; Ignore bits 14-15 (VRAM is 16 KB; DE >= $4000 wraps)
  or $40                          ; Set bit 6 to enable VDP VRAM write mode
  out (VDP_CONTROL_PORT), a       ; Send high byte and latch VRAM write address

  ; --- 3. Transfer Data to VRAM ---
.write_vram_large_loop:
  ld a, (hl)                      ; Read next byte from source (7 T-states)
  out (VDP_DATA_PORT), a          ; Write byte to VDP data port (11 T-states)
  inc hl                          ; Advance source pointer (6 T-states)
  dec bc                          ; Decrement 16-bit byte counter (6 T-states)
  ld a, b                         ; Load counter high byte into A (4 T-states)
  or c                            ; Check if remaining count BC == 0 (4 T-states)
  jr nz, .write_vram_large_loop   ; Repeat until BC reaches 0 (12 T-states)

  ret                             ; Return (HL = source + length, DE preserved)


; ==============================================================================
; Routine:      enable_16x16_sprites
; Description:  One-time VDP initialization to set hardware sprite size to
;               16x16 pixels by updating VDP Register 1 and its RG1SAV mirror.
;
; [!] WARNING:  Interrupts MUST be disabled (execute 'di') before calling this
;               routine so an ISR cannot corrupt the 2-byte VDP register write.
;               Call before DISSCR during boot so reading RG1SAV does not
;               unblank the display on real MSX1 BIOS ROMs.
;
; Destroys:
;   A
; ==============================================================================
enable_16x16_sprites:
  ld a, (RG1SAV)                  ; Read current VDP Register 1 value from BIOS mirror
  or $02                          ; Set Bit 1 (SI = 1) for 16x16 sprites (0=8x8, 1=16x16)
  ld (RG1SAV), a                  ; Update RG1SAV mirror so BIOS calls preserve 16x16 mode

  out (VDP_CONTROL_PORT), a       ; Step 1: Send register data byte to VDP latch
  ld a, $80 | 1                   ; Step 2: Bit 7 ($80 = register write) | Bit 0 (1 = R#1) = $81
  out (VDP_CONTROL_PORT), a       ; Latch data into VDP Register 1
  ret                             ; Return to caller

