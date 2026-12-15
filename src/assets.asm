; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; ==============================================================================
; Routine:      load_all_tile_patterns
; Description:  Copies all tile graphics to all three thirds of SCREEN 2
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_tile_patterns:
  ; --- 1. Top Third (VRAM $0000) ---
  ld hl, tile_patterns_start
  ld de, $0000
  ld bc, tile_patterns_end - tile_patterns_start
  call write_vram_large
  
  ; --- 2. Middle Third (VRAM $0800) ---
  ld hl, tile_patterns_start
  ld de, $0800
  ld bc, tile_patterns_end - tile_patterns_start
  call write_vram_large
  
  ; --- 3. Bottom Third (VRAM $1000) ---
  ld hl, tile_patterns_start
  ld de, $1000
  ld bc, tile_patterns_end - tile_patterns_start
  call write_vram_large
  
  ret
