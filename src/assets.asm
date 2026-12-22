; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Generated Asset Block Sizes (from tilesheet.asm / spritesheet.asm) ---
TILE_PATTERNS_SIZE:   equ tile_patterns_end - tile_patterns_start     ; Tile pattern bytes
SPRITE_PATTERNS_SIZE: equ sprite_patterns_end - sprite_patterns_start ; Sprite pattern bytes

; ==============================================================================
; Routine:      load_tile_patterns
; Description:  Copies all tile patterns to all three SCREEN 2 PGT banks
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_tile_patterns:
  ; --- 1. Top Third (Pattern Bank 0: $0000) ---
  ld hl, tile_patterns_start      ; Source start in ROM
  ld de, VRAM_PGT_BANK0           ; Destination: Pattern Bank 0 ($0000)
  ld bc, TILE_PATTERNS_SIZE       ; Total pattern bytes to copy
  call write_vram_large           ; Copy patterns to Bank 0

  ; --- 2. Middle Third (Pattern Bank 1: $0800) ---
  ld hl, tile_patterns_start      ; Source start in ROM
  ld de, VRAM_PGT_BANK1           ; Destination: Pattern Bank 1 ($0800)
  ld bc, TILE_PATTERNS_SIZE       ; Total pattern bytes to copy
  call write_vram_large           ; Copy patterns to Bank 1

  ; --- 3. Bottom Third (Pattern Bank 2: $1000) ---
  ld hl, tile_patterns_start      ; Source start in ROM
  ld de, VRAM_PGT_BANK2           ; Destination: Pattern Bank 2 ($1000)
  ld bc, TILE_PATTERNS_SIZE       ; Total pattern bytes to copy
  call write_vram_large           ; Copy patterns to Bank 2

  ret                             ; Return to caller


; ==============================================================================
; Routine:      load_sprite_patterns
; Description:  Copies all 16x16 sprite patterns to the SCREEN 2 Sprite Pattern
;               Generator Table ($3800).
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_sprite_patterns:
  ld hl, sprite_patterns_start    ; Source start in ROM
  ld de, VRAM_SPT                 ; Destination: Sprite Pattern Table ($3800)
  ld bc, SPRITE_PATTERNS_SIZE     ; Total sprite pattern bytes to copy
  call write_vram_large           ; Copy sprite patterns to VRAM

  ret                             ; Return to caller


; ==============================================================================
; Routine:      load_sprite_attributes
; Description:  Transfers Shadow RAM to VRAM for a specific number of sprites.
; Inputs:       A = Number of sprites to transfer (0 to 32)
; Destroys:     A, B, C, HL
; ==============================================================================
load_sprite_attributes:
  ; --- 1. Validate Sprite Count ---
  or a                            ; Test if A (sprite count) is 0
  ret z                           ; If 0 sprites, exit immediately

  ; --- 2. Compute Byte Count & Source (Count * SAT_ENTRY_SIZE) ---
  add a, a                        ; A = sprite count * 2
  add a, a                        ; A = sprite count * 4 (SAT_ENTRY_SIZE)
  ld b, a                         ; B = total byte count for OTIR
  ld hl, shadow_sat               ; Source: shadow SAT in RAM
  ld c, VDP_DATA_PORT             ; C = VDP data port ($98) for OTIR

  di                              ; Disable interrupts for VDP setup AND transfer

  ; --- 3. Set VRAM Write Address to VRAM_SAT ($1B00) ---
  ld a, VRAM_SAT & $FF            ; Load low byte of VRAM_SAT ($00)
  out (VDP_CONTROL_PORT), a       ; Send low address byte to VDP control port
  ld a, VRAM_SAT >> 8             ; Load high byte of VRAM_SAT ($1B)
  and $3F                         ; Clear top 2 bits (safety mask)
  or $40                          ; Set bit 6 to enable VDP write mode
  out (VDP_CONTROL_PORT), a       ; Send high byte and latch VRAM write address

  ; --- 4. Transfer Sprite Attributes ---
  otir                            ; Output (HL) -> port C, HL++, B-- until B == 0
  ei                              ; Re-enable interrupts after transfer
  ret                             ; Return to caller
