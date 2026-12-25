; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Generated Asset Block Sizes (from tilesheet.asm / spritesheet.asm) ---
TILE_PATTERNS_SIZE:   equ tile_patterns_end - tile_patterns_start     ; Tile pattern bytes
SPRITE_PATTERNS_SIZE: equ sprite_patterns_end - sprite_patterns_start ; Sprite pattern bytes

; --- SAT Priority Rotation Configuration ---
SAT_FIXED_SPRITES:    equ 2                                           ; Slots 0..1 stay fixed (player)
SAT_FIXED_BYTES:      equ SAT_FIXED_SPRITES * SAT_ENTRY_SIZE          ; 8 bytes for slots 0..1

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
; Destroys:     A, BC, DE, HL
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
  ld de, VRAM_SAT                 ; Destination: Sprite Attribute Table
  call set_vram_write_address     ; Latch VRAM write address

  ; --- 4. Transfer Sprite Attributes ---
  otir                            ; Output (HL) -> port C, HL++, B-- until B == 0
  ei                              ; Re-enable interrupts after transfer
  ret                             ; Return to caller


; ==============================================================================
; Routine:      load_sprite_attributes_rotated
; Description:  Transfers N active sprites from shadow_sat to VRAM_SAT ($1B00)
;               during VBlank, keeping slots 0..1 fixed (player armor + trim so
;               it never flickers or splits colors) and circularly rotating
;               slots 2..N-1 by 1 slot per frame via sat_rotate_idx. Uses up to
;               3 fast OTIR bursts (~0.75 ms even at all 32 sprites).
; Inputs:       A = Total active sprites to transfer (0 to 32)
; Outputs:      Uploads rotated shadow_sat to VRAM_SAT; advances sat_rotate_idx
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_sprite_attributes_rotated:
  ; --- 1. Fall Back to Unrotated Upload If <= 2 Sprites (Nothing to Rotate) ---
  cp SAT_FIXED_SPRITES + 1        ; N < 3 (0, 1, or 2)?
  jp c, load_sprite_attributes    ; Yes -> normal unrotated upload

  ; --- 2. Compute Rotating Pool Count M = N - 2 & Advance sat_rotate_idx ---
  sub SAT_FIXED_SPRITES           ; A = M = N - 2 (1..30 rotating sprites)
  ld d, a                         ; D = M
  ld a, (sat_rotate_idx)          ; Load current frame's rotation offset
  cp d                            ; Valid (< M)?
  jr c, .sat_rot_idx_ok           ; Yes -> use it
  xor a                           ; Clamp to 0 if N shrunk between screens
.sat_rot_idx_ok:
  ld e, a                         ; E = this frame's rotation offset (0..M-1)
  inc a                           ; Advance offset for next frame
  cp d                            ; Reached M?
  jr c, .sat_rot_store_next       ; Still < M -> store
  xor a                           ; Wrap back to 0
.sat_rot_store_next:
  ld (sat_rotate_idx), a          ; Save next frame's rotation offset in RAM

  ; Compute Burst 2 byte count D = (M - idx) * 4 and Burst 3 count E = idx * 4
  ld a, d                         ; A = M
  sub e                           ; A = M - idx (1..30)
  add a, a                        ; * 2
  add a, a                        ; A = (M - idx) * 4 (4..120)
  ld d, a                         ; D = Burst 2 (tail) byte count

  ld a, e                         ; A = idx (0..29)
  add a, a                        ; * 2
  add a, a                        ; A = idx * 4 (0..116)
  ld e, a                         ; E = Burst 3 (wrapped head) byte count & offset

  ; --- 3. Latch VRAM_SAT ($1B00) & Stream Up to 3 OTIR Bursts Under DI ---
  push de                         ; Preserve D = tail bytes, E = head bytes
  ld de, VRAM_SAT                 ; Destination: Sprite Attribute Table ($1B00)
  di                              ; Disable interrupts for VDP setup AND transfer
  call set_vram_write_address     ; Latch VRAM write address (preserves BC, DE, HL)
  pop de                          ; Restore D = tail bytes, E = head bytes

  ; Burst 1: Fixed slots 0..1 (player armor & trim, 8 bytes)
  ld hl, shadow_sat               ; Source: sprite0_y ($C120)
  ld b, SAT_FIXED_BYTES           ; 8 bytes (2 fixed sprites)
  ld c, VDP_DATA_PORT             ; VDP data port ($98) for OTIR
  otir                            ; Upload sprites 0..1 (leaves HL = sprite2_y)

  ; Burst 2: Rotating tail [2 + idx .. N - 1] (D bytes from sprite2_y + E)
  push hl                         ; Save HL = sprite2_y for Burst 3
  ld a, l                         ; Compute HL = sprite2_y + E (16-bit safe)
  add a, e                        ; Add wrapped-head byte offset (0..116)
  ld l, a                         ; Store low byte
  jr nc, .sat_rot_no_carry        ; No carry into high byte
  inc h                           ; Propagate carry into H
.sat_rot_no_carry:
  ld b, d                         ; B = tail byte count (4..120)
  otir                            ; Upload slots [2 + idx .. N - 1]

  ; Burst 3: Wrapped head [2 .. 2 + idx - 1] (E bytes from sprite2_y, if E > 0)
  pop hl                          ; Restore HL = sprite2_y
  ld a, e                         ; A = wrapped head byte count (0..116)
  or a                            ; Anything to wrap?
  jr z, .sat_rot_done             ; E == 0 -> all N sprites already uploaded
  ld b, a                         ; B = wrapped head byte count (4..116)
  otir                            ; Upload slots [2 .. 2 + idx - 1]

.sat_rot_done:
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
