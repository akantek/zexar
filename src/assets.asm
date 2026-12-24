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


; ==============================================================================
; Routine:      init_sprite_attributes
; Description:  Initializes the Sprite Attribute Table (SAT) at startup.
;               First, it copies the default sprite configuration data (Y, X,
;               Pattern, Color) from ROM into the shadow SAT in RAM. Then, it
;               transfers this freshly initialized shadow memory into the VDP
;               VRAM so sprites are correctly positioned for the first frame.
;
; [!] WARNING:  Interrupts MUST be disabled (DI) before calling this routine,
;               as it relies on 'write_vram_large' which uses direct VDP port
;               I/O and will corrupt if a VBlank interrupts the address setup.
;
; Inputs:
;   HL = Source sprite attributes table in ROM
;   A  = Number of initial sprites to copy (0 to 32)
; Outputs:
;   - Populates 'shadow_sat' buffer in RAM
;   - Writes to VRAM $1B00 (SCREEN 2 Sprite Attribute Table)
; Destroys:     A, BC, DE, HL (from LDIR and write_vram_large)
; ==============================================================================
init_sprite_attributes:
  push hl                         ; Save source sprite attributes pointer in ROM
  push af                         ; Save initial sprite count

  ; --- 1. Fill All SAT_SIZE Bytes of shadow_sat with SPRITE_HIDE_Y (Hide All Sprites) ---
  ld hl, shadow_sat               ; Start at first byte of shadow SAT in RAM
  ld a, SPRITE_HIDE_Y             ; Y = $D0 hides sprite and all following sprites
  ld b, SAT_SIZE                  ; 32 sprites * 4 bytes = 128 bytes total
.init_sprite_attributes_clear_loop:
  ld (hl), a                      ; Write SPRITE_HIDE_Y to current shadow SAT byte
  inc hl                          ; Advance to next byte in shadow SAT
  djnz .init_sprite_attributes_clear_loop ; Repeat for all SAT_SIZE bytes

  ; --- 2. Copy Initial Sprite Attributes into shadow_sat (If Count > 0) ---
  pop af                          ; Restore initial sprite count (0..32)
  pop hl                          ; Restore source sprite attributes pointer in ROM
  or a                            ; Check if sprite count == 0
  jr z, .init_sprite_attributes_skip_copy ; Skip LDIR if 0 (avoids 64 KB copy)
  add a, a                        ; A = sprite count * 2
  add a, a                        ; A = sprite count * 4 (SAT_ENTRY_SIZE)
  ld c, a                         ; C = total byte count (4..128)
  ld b, 0                         ; BC = total byte count
  ld de, shadow_sat               ; Destination shadow SAT in RAM
  ldir                            ; Copy active sprites into shadow_sat
.init_sprite_attributes_skip_copy:

  ; --- 3. Copy Full SAT_SIZE-Byte shadow_sat to VRAM_SAT ($1B00) ---
  ld hl, shadow_sat               ; Source shadow SAT in RAM
  ld de, VRAM_SAT                 ; Destination Sprite Attribute Table ($1B00)
  ld bc, SAT_SIZE                 ; Copy all 32 sprites * 4 bytes (128 bytes)
  call write_vram_large           ; Upload entire SAT so RAM and VRAM match
  ret                             ; Return to caller
