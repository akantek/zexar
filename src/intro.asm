; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; ==============================================================================
; Routine:      intro
; Description:  Draws the compiled intro_screen map (per-bank tile patterns,
;               8-row colors, and 32x24 Name Table), initializes the stacked
;               player sprites, and runs the VBlank-synced intro loop.
; ==============================================================================
intro:
  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call DISSCR                                   ; BIOS ($0041): Disable display (enables EI)
  di                                            ; Re-disable interrupts before VDP port access

  ; --- 2. Load & Draw Intro Screen Map ---
  ld hl, intro_screen                           ; Address of compiled screenmap descriptor
  call draw_screen_map                          ; Load Bank 0-2 patterns, colors, and VRAM_PNT

  ; --- 3. Initialize Hardware Sprites ---
  call init_sprite_attributes                   ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 4. Re-enable Display & Start VBlank-Synced Intro Loop ---
  xor a                                         ; A = 0
  ld (vsync_flag), a                            ; Clear any stale VBlank flag before loop
  call ENASCR                                   ; BIOS ($0044): Turn display on (enables EI)
  ei                                            ; Ensure interrupts are enabled for wait_vsync

.intro_loop:
  call wait_vsync                               ; Spin until next VBlank interrupt fires
.intro_vblank_trace_start:
  ; ==========================================================================
  ; Phase: Render
  ; ==========================================================================
  ; Update sprites immediately while the VDP is guaranteed to be blanking.
  ld a, INIT_NUM_SPRITES                        ; Number of active sprites to upload
  call load_sprite_attributes                   ; Copy active shadow_sat entries to VRAM_SAT

.intro_vblank_trace_end:

  ; ==========================================================================
  ; Phase: Input & Update
  ; ==========================================================================
  call move_player                              ; Poll keypad and update player in shadow_sat

  ; --- Increment Frame Counter (Beep Every 60 Frames / ~1 Second) ---
  ld hl, frame_count                            ; Point HL to frame_count in RAM
  inc (hl)                                      ; frame_count++

  ld a, (hl)                                    ; Load updated frame_count into A
  cp 60                                         ; Compare A against 60 frames
  jr nz, .not_60_frames                         ; Skip reset/beep if frame_count != 60

  ld (hl), 0                                    ; Reset frame_count back to 0
  call BEEP                                     ; BIOS ($00C0): Play debug beep (~1 Hz)

.not_60_frames:
  jr .intro_loop                                ; Loop indefinitely on intro screen


; ==============================================================================
; Routine:      move_player
; Description:  Scans the keypad and updates both stacked player sprites
;               (Sprite 0 and Sprite 1) in shadow_sat for 8-way movement and
;               left/right sprite facing, checking candidate positions against
;               screen bounds and solid tiles in collision_map. Opposing inputs
;               on the same axis (UP+DOWN or LEFT+RIGHT) cancel out.
; Inputs:       None
; Outputs:      Updates sprite0/sprite1 X, Y, and Pattern bytes in shadow_sat
; Destroys:     A, BC, DE, HL
; ==============================================================================
move_player:
  call scan_keypad                              ; Read keypad into A (0 = pressed, 1 = released)
  ld b, a                                       ; Save key state in B (preserved by collision)

  ; --- 1. Vertical Axis (Ignore if Both UP and DOWN are Pressed) ---
  bit KEY_UP_BIT, b                             ; Test Up Arrow bit (Z = pressed)
  jr nz, .move_player_check_down                ; Up not pressed -> check if only Down is pressed
  bit KEY_DOWN_BIT, b                           ; Up is pressed -> check if Down is also pressed
  jr z, .move_player_horizontal                 ; Both Up + Down pressed -> ignore vertical input

  ld a, (sprite0_x)                             ; Load current X coordinate
  ld d, a                                       ; D = candidate X (unchanged)
  ld a, (sprite0_y)                             ; Load current SAT Y coordinate
  dec a                                         ; Candidate SAT Y = Y - 1 (move 1 pixel up)
  ld e, a                                       ; E = candidate SAT Y for collision check
  ld c, a                                       ; Save candidate SAT Y in C (preserved)
  call check_sprite_collision                   ; Check screen bounds & solid tiles
  jr nz, .move_player_horizontal                ; Blocked (NZ) -> keep old Y, check horizontal
  ld a, c                                       ; Restore clear candidate SAT Y
  ld (sprite0_y), a                             ; Update Sprite 0 (gray layer) Y in shadow_sat
  ld (sprite1_y), a                             ; Update Sprite 1 (blue layer) Y in shadow_sat
  jr .move_player_horizontal                    ; Up handled; proceed to horizontal axis

.move_player_check_down:
  bit KEY_DOWN_BIT, b                           ; Up not pressed; test Down Arrow bit (Z = pressed)
  jr nz, .move_player_horizontal                ; Neither Up nor Down pressed -> check horizontal

  ld a, (sprite0_x)                             ; Load current X coordinate
  ld d, a                                       ; D = candidate X (unchanged)
  ld a, (sprite0_y)                             ; Load current SAT Y coordinate
  inc a                                         ; Candidate SAT Y = Y + 1 (move 1 pixel down)
  ld e, a                                       ; E = candidate SAT Y for collision check
  ld c, a                                       ; Save candidate SAT Y in C (preserved)
  call check_sprite_collision                   ; Check screen bounds & solid tiles
  jr nz, .move_player_horizontal                ; Blocked (NZ) -> keep old Y, check horizontal
  ld a, c                                       ; Restore clear candidate SAT Y
  ld (sprite0_y), a                             ; Update Sprite 0 (gray layer) Y in shadow_sat
  ld (sprite1_y), a                             ; Update Sprite 1 (blue layer) Y in shadow_sat

.move_player_horizontal:
  ; --- 2. Horizontal Axis (Ignore if Both LEFT and RIGHT are Pressed) ---
  bit KEY_LEFT_BIT, b                           ; Test Left Arrow bit (Z = pressed)
  jr nz, .move_player_check_right               ; Left not pressed -> check if only Right is pressed
  bit KEY_RIGHT_BIT, b                          ; Left is pressed -> check if Right is also pressed
  ret z                                         ; Both Left + Right pressed -> ignore horizontal

  ld a, SPRITE_ZEXAR_LEFT_HEAD_GRAY             ; Select left-facing gray helmet pattern (8)
  ld (sprite0_pat), a                           ; Update Sprite 0 pattern in shadow_sat
  ld a, SPRITE_ZEXAR_LEFT_HEAD_BLUE             ; Select left-facing blue visor pattern (12)
  ld (sprite1_pat), a                           ; Update Sprite 1 pattern in shadow_sat

  ld a, (sprite0_y)                             ; Load current (or newly updated) SAT Y
  ld e, a                                       ; E = candidate SAT Y
  ld a, (sprite0_x)                             ; Load current X coordinate
  dec a                                         ; Candidate X = X - 1 (move 1 pixel left)
  ld d, a                                       ; D = candidate X for collision check
  ld c, a                                       ; Save candidate X in C (preserved)
  call check_sprite_collision                   ; Check screen bounds & solid tiles
  ret nz                                        ; Blocked (NZ) -> keep old X and return
  ld a, c                                       ; Restore clear candidate X
  ld (sprite0_x), a                             ; Update Sprite 0 (gray layer) X in shadow_sat
  ld (sprite1_x), a                             ; Update Sprite 1 (blue layer) X in shadow_sat
  ret                                           ; Return to caller

.move_player_check_right:
  bit KEY_RIGHT_BIT, b                          ; Left not pressed; test Right Arrow (Z = pressed)
  ret nz                                        ; Neither Left nor Right pressed -> return

  ld a, SPRITE_ZEXAR_RIGHT_HEAD_GRAY            ; Select right-facing gray helmet pattern (0)
  ld (sprite0_pat), a                           ; Update Sprite 0 pattern in shadow_sat
  ld a, SPRITE_ZEXAR_RIGHT_HEAD_BLUE            ; Select right-facing blue visor pattern (4)
  ld (sprite1_pat), a                           ; Update Sprite 1 pattern in shadow_sat

  ld a, (sprite0_y)                             ; Load current (or newly updated) SAT Y
  ld e, a                                       ; E = candidate SAT Y
  ld a, (sprite0_x)                             ; Load current X coordinate
  inc a                                         ; Candidate X = X + 1 (move 1 pixel right)
  ld d, a                                       ; D = candidate X for collision check
  ld c, a                                       ; Save candidate X in C (preserved)
  call check_sprite_collision                   ; Check screen bounds & solid tiles
  ret nz                                        ; Blocked (NZ) -> keep old X and return
  ld a, c                                       ; Restore clear candidate X
  ld (sprite0_x), a                             ; Update Sprite 0 (gray layer) X in shadow_sat
  ld (sprite1_x), a                             ; Update Sprite 1 (blue layer) X in shadow_sat
  ret                                           ; Return to caller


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
; Inputs:       None (Relies on INIT_NUM_SPRITES constant)
; Outputs:      - Populates 'shadow_sat' buffer in RAM
;               - Writes to VRAM $1B00 (SCREEN 2 Sprite Attribute Table)
; Destroys:     A, BC, DE, HL (from LDIR and write_vram_large)
; ==============================================================================
init_sprite_attributes:
  ; 1. Fill all 128 bytes of shadow_sat with $D0 (hide all 32 sprites)
  ld hl, shadow_sat                 ; Start at first byte of shadow SAT in RAM
  ld a, $D0                         ; Y = $D0 hides sprite and all following sprites
  ld b, 128                         ; 32 sprites * 4 bytes = 128 bytes total
.clear_shadow_sat_loop:
  ld (hl), a                        ; Write $D0 to current shadow SAT byte
  inc hl                            ; Advance to next byte in shadow SAT
  djnz .clear_shadow_sat_loop       ; Repeat for all 128 bytes

  ; 2. Copy initial sprite attributes into shadow_sat (if BC > 0)
  ld hl, stage1_sprites_attributes_data ; Source sprite attributes in ROM
  ld de, shadow_sat                     ; Destination shadow SAT in RAM
  ld bc, INIT_NUM_SPRITES * 4           ; Number of active sprite bytes
  ld a, b                               ; Load high byte of BC into A
  or c                                  ; Check if BC == 0
  jr z, .skip_sat_copy                  ; Skip LDIR if 0 (avoids 64 KB copy)
  ldir                                  ; Copy active sprites into shadow_sat
.skip_sat_copy:

  ; 3. Copy full 128-byte shadow_sat to VRAM_SAT ($1B00)
  ld hl, shadow_sat                     ; Source shadow SAT in RAM
  ld de, VRAM_SAT                       ; Destination Sprite Attribute Table ($1B00)
  ld bc, 128                            ; Copy all 32 sprites * 4 bytes (128 bytes)
  call write_vram_large                 ; Upload entire SAT so RAM and VRAM match
  ret                                   ; Return to caller


; --- Initial Sprite Attributes (Y - 1, X, Pattern Index, Color) ---
INIT_NUM_SPRITES: equ 2

stage1_sprites_attributes_data:
  db 96 - 1, 120, SPRITE_ZEXAR_RIGHT_HEAD_GRAY, GRAY        ; Sprite 0: gray helmet layer
  db 96 - 1, 120, SPRITE_ZEXAR_RIGHT_HEAD_BLUE, DARK_BLUE  ; Sprite 1: blue visor layer

