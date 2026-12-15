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
  ; 1. Temporarily backup the Tile ID into D so we can use A for VDP setup
  ld d, a

  ; 2. Set up VDP VRAM Write Address
  ld a, l
  out (VDP_CONTROL_PORT), a   ; Send Low Byte of VRAM Address

  ld a, h
  and $3F                     ; Clear VDP command bits (6/7) to isolate the
                              ; 14-bit VRAM address
  or $40                      ; Set Bit 6 to enable VDP "Write VRAM" mode
  out (VDP_CONTROL_PORT), a   ; Send High Byte and Latch Address

  ; 3. Restore Tile ID to A for the fast loop
  ld a, d

  ; 4. Blast the data to the VDP
.fill_loop:
  out (VDP_DATA_PORT), a      ; Write Tile ID to VDP (11 T-states)
  djnz .fill_loop             ; Decrement B, jump if not zero (13 T-states)

  ret


; ==============================================================================
; write_vram_large (MSX1 VERSION)
; Transfers a block of data from RAM to VRAM using a 16-bit counter.
;
; INPUTS:
;   HL = Source Address (RAM)
;   DE = Destination Address (VRAM)
;   BC = Length (Bytes)
;
; [!] CRITICAL WARNING:
;   You MUST execute DI (Disable Interrupts) before calling this function.
;   If an interrupt fires during the VDP address setup, the VDP latch 
;   will be corrupted, writing data to the wrong address.
; ==============================================================================
write_vram_large:
  ; --- 1. Set VRAM Address ---
  ld  a, e
  out (VDP_CONTROL_PORT), a  ; Send Low Byte (A0-A7)

  ld  a, d
  and $3f                    ; Safety: Mask to valid 14-bit address range
  or  $40                    ; Set Bit 6: Enable "Write" Mode
  out (VDP_CONTROL_PORT), a  ; Send High Byte (A8-A13) + Latch Address

  ; --- 2. Transfer Data ---
  ld  a, b
  or  c
  ret z                      ; Return immediately if BC (Size) is 0

.write_vram_large_loop:
  ld  a, (hl)                ; Read byte from RAM (7 T-states)
  out (VDP_DATA_PORT), a     ; Write byte to VDP (11 T-states)
  inc hl                     ; Next RAM address (6 T-states)
  dec bc                     ; Decrement 16-bit counter (6 T-states)
  ld  a, b                   ; (4 T-states)
  or  c                      ; Check if BC == 0 (4 T-states)
  jr  nz, .write_vram_large_loop ; (12 T-states) -> Total: 50 T-states
  
  ret

