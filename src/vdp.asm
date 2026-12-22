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
.draw_tile_row_loop:
  out (VDP_DATA_PORT), a          ; Write Tile ID to VDP data port (11 T-states)
  djnz .draw_tile_row_loop        ; Decrement B, loop until B == 0 (13 T-states)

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


; ==============================================================================
; Routine:      draw_screen_map
; Description:  Loads a compiled SCREEN 2 screenmap descriptor (generated by
;               screenmap_parser.py) into VRAM and RAM: populates mapped tile
;               patterns and 8-row color tables across Banks 0, 1, and 2,
;               streams all three 32x8 matrices (768 bytes) into VRAM_PNT
;               ($1800), and builds the 32x24 collision_map ($C200-$C4FF) in RAM.
;
; [!] WARNING:  Call while the screen display is disabled (DISSCR) and
;               interrupts are disabled (execute 'di'), since this routine uses
;               fast OTIR transfers to VDP ports.
;
; Inputs:
;   HL = Address of screenmap descriptor in ROM (e.g., intro_screen)
;
; Outputs:
;   Populates VRAM Pattern/Color/Name tables and RAM collision_map ($C200-$C4FF)
;
; Destroys:
;   A, BC, DE, HL
; ==============================================================================
draw_screen_map:
  ; --- 1. Clear Scratch Tile Flag LUT ($C500-$C7FF, 3 x 256 Bytes) ---
  xor a                           ; Default flag = $00 (TILE_PASSABLE)
  ld de, bank_flag_lut            ; Start of 3-bank flag lookup table ($C500)
  ld c, 3                         ; 3 pages ($C5xx=Bank 0, $C6xx=Bank 1, $C7xx=Bank 2)
.draw_screen_map_clear_lut:
  ld b, 0                         ; 0 = 256 entries per bank page
.draw_screen_map_clear_lut_byte:
  ld (de), a                      ; Initialize LUT entry to passable ($00)
  inc de                          ; Advance LUT pointer
  djnz .draw_screen_map_clear_lut_byte ; Clear all 256 entries of current bank
  dec c                           ; Next bank page
  jr nz, .draw_screen_map_clear_lut ; Repeat for all 3 banks (HL preserved)

  ; --- 2. Load Mapped Patterns, 8-Row Colors & Flags for Banks 0, 1, and 2 ---
  ld c, $00                       ; Start at Bank 0 PGT high byte ($00 -> $08 -> $10)

.draw_screen_map_bank_loop:
  ld b, (hl)                      ; Read number of mapped tiles in current bank
  inc hl                          ; Advance to first 6-byte tile entry
  ld a, b                         ; Copy count to A to test for 0
  or a                            ; Check if bank has 0 mapped tiles
  jr z, .draw_screen_map_next_bank ; Skip entry loop if count == 0

.draw_screen_map_entry_loop:
  push bc                         ; Save B (remaining entries) and C (bank PGT high byte)

  ; Read tile_id and collision flag, storing flag into bank_flag_lut[bank][tile_id]
  ld e, (hl)                      ; Read tile_id (0..255) into E
  inc hl                          ; Advance descriptor pointer to collision flag byte
  ld a, c                         ; Load bank PGT high byte ($00, $08, or $10)
  rrca                            ; Shift right 1
  rrca                            ; Shift right 2
  rrca                            ; A = bank index (0, 1, or 2)
  add a, bank_flag_lut >> 8       ; A = LUT page high byte ($C5, $C6, or $C7)
  ld d, a                         ; DE = &bank_flag_lut[bank][tile_id]
  ld a, (hl)                      ; Read collision flag ($00=passable, $01=solid)
  inc hl                          ; Advance descriptor pointer to pattern_ptr
  ld (de), a                      ; Store flag in bank_flag_lut[bank][tile_id]

  ; Compute PGT VRAM address: DE = (C << 8) + (tile_id * 8)
  ld d, 0                         ; Zero-extend tile_id (still in E) into DE
  ex de, hl                       ; HL = tile_id, DE = descriptor pointer
  add hl, hl                      ; HL = tile_id * 2
  add hl, hl                      ; HL = tile_id * 4
  add hl, hl                      ; HL = tile_id * 8 ($0000..$07F8)
  ld a, h                         ; Load high byte of (tile_id * 8) ($00..$07)
  or c                            ; Merge with bank PGT base ($00, $08, or $10)
  ld h, a                         ; HL = PGT VRAM address ($0000..$17F8)
  ex de, hl                       ; DE = PGT VRAM address, HL = descriptor pointer

  ; Copy 8 pattern bytes from pattern_ptr to PGT (DE)
  ld a, (hl)                      ; Read low byte of pattern_ptr
  inc hl                          ; Advance to pattern_ptr high byte
  push hl                         ; Save descriptor pointer on stack
  ld h, (hl)                      ; Read high byte of pattern_ptr
  ld l, a                         ; HL = pattern_ptr in ROM
  call .draw_screen_map_copy_8    ; Copy 8 pattern bytes to VRAM address DE
  pop hl                          ; Restore descriptor pointer
  inc hl                          ; Advance to color_ptr low byte

  ; Copy 8 color bytes from color_ptr to Color Table (DE + $2000)
  set 5, d                        ; Convert PGT address to CT address (+$2000)
  ld a, (hl)                      ; Read low byte of color_ptr
  inc hl                          ; Advance to color_ptr high byte
  push hl                         ; Save descriptor pointer on stack
  ld h, (hl)                      ; Read high byte of color_ptr
  ld l, a                         ; HL = color_ptr in ROM
  call .draw_screen_map_copy_8    ; Copy 8 color bytes to VRAM address DE
  pop hl                          ; Restore descriptor pointer
  inc hl                          ; Advance to next 6-byte tile entry

  pop bc                          ; Restore B (remaining entries) and C (bank high byte)
  djnz .draw_screen_map_entry_loop ; Repeat for remaining mapped tiles in bank

.draw_screen_map_next_bank:
  ld a, c                         ; Load current bank PGT high byte ($00, $08, $10)
  add a, $08                      ; Step to next bank (+$0800 -> +$08 in high byte)
  ld c, a                         ; Update bank PGT high byte
  cp $18                          ; Check if all 3 banks ($00, $08, $10) are done
  jr nz, .draw_screen_map_bank_loop ; Loop until C reaches $18

  ; --- 3. Stream 768 Matrix Bytes to VRAM_PNT ($1800) & Build collision_map ($C200) ---
  ld a, VRAM_PNT & $FF            ; Low byte of VRAM_PNT ($00)
  out (VDP_CONTROL_PORT), a       ; Send low address byte to VDP control port
  ld a, $40 | ((VRAM_PNT >> 8) & $3F) ; High byte ($18) + Write flag ($40) = $58
  out (VDP_CONTROL_PORT), a       ; Latch VRAM write address at $1800

  ld de, collision_map            ; Destination 32x24 RAM collision grid ($C200-$C4FF)
  ld c, bank_flag_lut >> 8        ; Start at Bank 0 LUT page ($C5 -> $C6 -> $C7)

.draw_screen_map_matrix_bank:
  ld b, 0                         ; 256 matrix cells per bank (32 cols * 8 rows)

.draw_screen_map_matrix_cell:
  ld a, (hl)                      ; Read tile_id from ROM screen matrix
  out (VDP_DATA_PORT), a          ; Write tile_id to VRAM_PNT ($1800..$1AFF)
  inc hl                          ; Advance ROM matrix pointer

  push hl                         ; Save ROM matrix pointer on stack
  ld h, c                         ; H = current bank LUT page ($C5, $C6, or $C7)
  ld l, a                         ; L = tile_id -> HL = &bank_flag_lut[bank][tile_id]
  ld a, (hl)                      ; Look up tile collision flag ($00 or $01)
  ld (de), a                      ; Store flag into collision_map cell in RAM
  inc de                          ; Advance collision_map pointer
  pop hl                          ; Restore ROM matrix pointer
  djnz .draw_screen_map_matrix_cell ; Repeat for all 256 cells in current bank

  inc c                           ; Advance to next bank LUT page ($C5 -> $C6 -> $C7)
  ld a, c                         ; Copy LUT page high byte into A
  cp 3 + (bank_flag_lut >> 8)     ; Check if all 3 banks ($C5, $C6, $C7) are done
  jr nz, .draw_screen_map_matrix_bank ; Loop until C reaches $C8

  ret                             ; Return to caller

.draw_screen_map_copy_8:
  ld a, e                         ; Load low byte of VRAM destination address
  out (VDP_CONTROL_PORT), a       ; Send low address byte to VDP control port
  ld a, d                         ; Load high byte of VRAM destination address
  and $3F                         ; Mask to valid 14-bit VRAM range
  or $40                          ; Set bit 6 to enable VDP VRAM write mode
  out (VDP_CONTROL_PORT), a       ; Send high byte and latch VRAM write address
  ld b, 8                         ; 8 bytes per tile (pattern or 8-row color block)
  ld c, VDP_DATA_PORT             ; VDP data port ($98) for OTIR
  otir                            ; Blast 8 bytes from (HL) to VRAM
  ret                             ; Return (DE preserved)
