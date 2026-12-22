; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- 16x16 Sprite Hitbox Offsets (Tunable Bounding Box Inside 16x16 Canvas) ---
SPRITE_HIT_LEFT:   equ 0                                      ; Left edge X offset (0..15)
SPRITE_HIT_RIGHT:  equ 15                                     ; Right edge X offset (0..15)
SPRITE_HIT_TOP:    equ 0                                      ; Top edge Y offset (0..15)
SPRITE_HIT_BOTTOM: equ 15                                     ; Bottom edge Y offset (0..15)
SPRITE_HIT_MID_X:  equ (SPRITE_HIT_LEFT + SPRITE_HIT_RIGHT) / 2 ; Horizontal midpoint (7)
SPRITE_HIT_MID_Y:  equ (SPRITE_HIT_TOP + SPRITE_HIT_BOTTOM) / 2 ; Vertical midpoint (7)


; ==============================================================================
; Routine:      is_pixel_solid
; Description:  Looks up a screen pixel (X, Y) in the 32x24 RAM collision_map
;               ($C200-$C4FF, 1 byte per 8x8 tile) and checks if the cell is
;               solid.
;
; Inputs:
;   D = Pixel X coordinate (0..255)
;   E = Pixel Y coordinate (0..191)
;
; Outputs:
;   A      = Tile collision flag ($00 = passable, $01 = solid)
;   Z flag = Set (Z) if passable, Clear (NZ) if solid
;
; Destroys:
;   A, HL (BC and DE are preserved)
; ==============================================================================
is_pixel_solid:
  ; --- 1. Compute (tile_row * 32) in HL from Pixel Y (E) ---
  ld a, e                         ; Load pixel Y coordinate (0..191)
  and $F8                         ; Clear low 3 bits -> A = tile_row * 8 (0..184)
  ld l, a                         ; Store (tile_row * 8) in L
  ld h, 0                         ; Zero-extend into HL ($0000..$00B8)
  add hl, hl                      ; HL = tile_row * 16 ($0000..$0170)
  add hl, hl                      ; HL = tile_row * 32 ($0000..$02E0)

  ; --- 2. Merge tile_col = (Pixel X >> 3) into L ---
  ld a, d                         ; Load pixel X coordinate (0..255)
  rrca                            ; Shift right 1
  rrca                            ; Shift right 2
  rrca                            ; Shift right 3
  and $1F                         ; Mask 5 bits -> A = tile_col (0..31)
  or l                            ; Combine into L (low 5 bits of L are 0)
  ld l, a                         ; HL = (tile_row * 32) + tile_col ($0000..$02FF)

  ; --- 3. Add collision_map Page Base ($C200) & Read Flag ---
  ld a, h                         ; High byte of offset ($00, $01, or $02)
  add a, collision_map >> 8       ; Add RAM page base ($C2 -> $C2, $C3, or $C4)
  ld h, a                         ; HL = &collision_map[tile_row][tile_col]
  ld a, (hl)                      ; Read tile collision flag ($00 or $01)
  or a                            ; Set Z if passable ($00), NZ if solid ($01+)
  ret                             ; Return (BC and DE preserved)


; ==============================================================================
; Routine:      check_sprite_collision
; Description:  Tests whether a 16x16 sprite placed at candidate (X, SAT_Y) stays
;               within the 256x192 screen boundaries and does not overlap any
;               solid 8x8 tile in collision_map. Samples 8 perimeter points so
;               an 8x8 obstacle (like 'R') cannot slip between corners.
;
; Inputs:
;   D = Candidate sprite X coordinate
;   E = Candidate sprite SAT Y coordinate (actual_screen_y - 1)
;
; Outputs:
;   Z flag = Set (Z) if position is clear, Clear (NZ) if blocked
;
; Destroys:
;   A, DE, HL (BC is preserved)
; ==============================================================================
check_sprite_collision:
  ; --- 1. Check 256x192 Screen Boundaries ---
  ld a, d                         ; Load candidate sprite X
  cp 256 - SPRITE_HIT_RIGHT       ; Check if right edge exceeds X = 255 (or X wrapped < 0)
  jr nc, .check_sprite_collision_blocked ; Out of horizontal bounds -> blocked

  ld a, e                         ; Load candidate SAT Y (actual_y - 1)
  inc a                           ; Convert to actual screen Y (0..191; $FF -> 0)
  cp 192 - SPRITE_HIT_BOTTOM      ; Check if bottom edge exceeds Y = 191 (or Y wrapped < 0)
  jr nc, .check_sprite_collision_blocked ; Out of vertical bounds -> blocked

  ; --- 2. Test All 8 Perimeter Sample Points Against collision_map ---
  push bc                         ; Preserve caller's BC (e.g. keypad bitmask)
  ld b, d                         ; B = candidate base X
  ld c, a                         ; C = candidate actual screen Y
  ld hl, sprite_hitbox_offsets    ; Start of (dx, dy) perimeter offset table

.check_sprite_collision_loop:
  ld a, (hl)                      ; Read dx offset (or $FF end-of-table sentinel)
  cp $FF                          ; Reached end of sample table?
  jr z, .check_sprite_collision_clear ; All 8 points clear -> Z flag is set!
  add a, b                        ; Compute sample pixel X = base_x + dx
  ld d, a                         ; D = sample pixel X
  inc hl                          ; Advance to dy offset
  ld a, (hl)                      ; Read dy offset
  add a, c                        ; Compute sample pixel Y = base_y + dy
  ld e, a                         ; E = sample pixel Y
  inc hl                          ; Advance to next (dx, dy) pair

  push hl                         ; Save offset table pointer
  call is_pixel_solid             ; Test collision_map at (D, E) (preserves BC)
  pop hl                          ; Restore offset table pointer (flags untouched)
  jr z, .check_sprite_collision_loop ; Passable (Z) -> continue testing remaining points

  pop bc                          ; Solid tile hit (NZ already set); restore BC
  ret                             ; Return NZ (blocked)

.check_sprite_collision_clear:
  pop bc                          ; Restore caller's BC (Z flag still set from cp $FF)
  ret                             ; Return Z (clear)

.check_sprite_collision_blocked:
  or 1                            ; Force NZ flag to report blocked
  ret                             ; Return NZ (BC was untouched)


; --- 8 Perimeter Sample Offsets (dx, dy) Around the 16x16 Sprite ---
sprite_hitbox_offsets:
  defb SPRITE_HIT_LEFT,  SPRITE_HIT_TOP    ; Top-left corner
  defb SPRITE_HIT_MID_X, SPRITE_HIT_TOP    ; Top-center edge
  defb SPRITE_HIT_RIGHT, SPRITE_HIT_TOP    ; Top-right corner
  defb SPRITE_HIT_LEFT,  SPRITE_HIT_MID_Y  ; Middle-left edge
  defb SPRITE_HIT_RIGHT, SPRITE_HIT_MID_Y  ; Middle-right edge
  defb SPRITE_HIT_LEFT,  SPRITE_HIT_BOTTOM ; Bottom-left corner
  defb SPRITE_HIT_MID_X, SPRITE_HIT_BOTTOM ; Bottom-center edge
  defb SPRITE_HIT_RIGHT, SPRITE_HIT_BOTTOM ; Bottom-right corner
  defb $FF                                 ; End-of-table sentinel
