; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; ==============================================================================
; Routine:      load_tile_patterns
; Description:  Copies all tile patterns to all three SCREEN 2 PGT banks
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_tile_patterns:
  ; --- 1. Top Third (Pattern Bank 0: $0000) ---
  ld hl, tile_patterns_start                     ; Source start in ROM
  ld de, VRAM_PGT_BANK0                          ; Destination: Pattern Bank 0 ($0000)
  ld bc, tile_patterns_end - tile_patterns_start ; Total pattern bytes to copy
  call write_vram_large                          ; Copy patterns to Bank 0

  ; --- 2. Middle Third (Pattern Bank 1: $0800) ---
  ld hl, tile_patterns_start                     ; Source start in ROM
  ld de, VRAM_PGT_BANK1                          ; Destination: Pattern Bank 1 ($0800)
  ld bc, tile_patterns_end - tile_patterns_start ; Total pattern bytes to copy
  call write_vram_large                          ; Copy patterns to Bank 1

  ; --- 3. Bottom Third (Pattern Bank 2: $1000) ---
  ld hl, tile_patterns_start                     ; Source start in ROM
  ld de, VRAM_PGT_BANK2                          ; Destination: Pattern Bank 2 ($1000)
  ld bc, tile_patterns_end - tile_patterns_start ; Total pattern bytes to copy
  call write_vram_large                          ; Copy patterns to Bank 2

  ret                                            ; Return to caller
