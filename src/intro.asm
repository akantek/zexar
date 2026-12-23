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
  call DISSCR                     ; BIOS ($0041): Disable display (enables EI)
  di                              ; Re-disable interrupts before VDP port access

  ; --- 2. Load & Draw Intro Screen Map ---
  ld hl, intro_screen             ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT

  ; --- 3. Initialize Hardware Sprites ---
  call init_sprite_attributes     ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 4. Re-enable Display & Start VBlank-Synced Intro Loop ---
  xor a                           ; A = 0
  ld (vsync_flag), a              ; Clear any stale VBlank flag before loop
  ld (player_anim_frame), a       ; Start player walk cycle on frame 0 (ZEXAR1)
  ld (player_state), a            ; Start in PLAYER_STATE_ROBOT (0)
  ld (player_transform_timer), a  ; Clear transformation frame timer
  ld a, $FF                       ; $FF = all keys released (active-low keypad)
  ld (prev_keys), a               ; Initialize previous key state for edge detection
  call ENASCR                     ; BIOS ($0044): Turn display on (enables EI)
  ei                              ; Ensure interrupts are enabled for wait_vsync

.intro_loop:
  call wait_vsync                 ; Spin until next VBlank interrupt fires
.intro_vblank_trace_start:
  ; ==========================================================================
  ; Phase: Render
  ; ==========================================================================
  ; Update sprites immediately while the VDP is guaranteed to be blanking.
  ld a, INIT_NUM_SPRITES          ; Number of active sprites to upload
  call load_sprite_attributes     ; Copy active shadow_sat entries to VRAM_SAT

.intro_vblank_trace_end:

  ; ==========================================================================
  ; Phase: Input & Update
  ; ==========================================================================
  call move_player                ; Poll keypad and update player in shadow_sat

  ; --- Increment Frame Counter (Reset Every FRAMES_PER_SECOND / ~1 Second) ---
  ld hl, frame_count              ; Point HL to frame_count in RAM
  inc (hl)                        ; frame_count++

  ld a, (hl)                      ; Load updated frame_count into A
  cp FRAMES_PER_SECOND            ; Has one second (60 frames) elapsed?
  jr nz, .intro_not_one_second    ; Skip reset/beep if not yet one second

  ld (hl), 0                      ; Reset frame_count back to 0
  ; call BEEP                                     ; BIOS ($00C0): Play debug beep (~1 Hz)

.intro_not_one_second:
  jr .intro_loop                  ; Loop indefinitely on intro screen


; --- Initial Sprite Attributes (SAT Y, X, Pattern Index, Color) ---
INIT_NUM_SPRITES:  equ 2          ; Player armor + trim layers
PLAYER_START_X:    equ 120        ; Player start X (centered: (256 - 16) / 2)
PLAYER_START_Y:    equ 175        ; Player start screen Y (16x16 sprite spans 175..190)
FRAMES_PER_SECOND: equ 60         ; VBlank interrupts per second (60 Hz NTSC)

stage1_sprites_attributes_data:
  defb PLAYER_START_Y - SPRITE_Y_BIAS, PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_ARMOR, WHITE ; Sprite 0: armor
  defb PLAYER_START_Y - SPRITE_Y_BIAS, PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_TRIM,  RED   ; Sprite 1: trim
