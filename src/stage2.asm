; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 2 Sprite Configuration ---
STAGE2_NUM_SPRITES:    equ 6      ; 2 player + 4 lasers
STAGE2_PLAYER_START_X: equ 20     ; Player start X coordinate
STAGE2_PLAYER_START_Y: equ 160    ; Player start Y coordinate (spans rows 168..183)

; --- Stage 2 start message
STAGE2_TITLE_FRAMES:   equ 120    ; "STAGE 2" title card duration (2 seconds at 60 Hz)
STAGE2_TITLE_ROW:      equ 11     ; Title row (Bank 1: rows 8-15)
STAGE2_TITLE_COL:      equ 12     ; Title column (centers the 7-char string)
STAGE2_TITLE_VRAM:     equ VRAM_PNT + STAGE2_TITLE_ROW * SCREEN_COLS + STAGE2_TITLE_COL

stage2:
  ; --- 0. Show "STAGE 2" Title Card for 2 Seconds (120 Frames) ---
  call print_stage2               ; Clear screen, print "STAGE 2", wait 120 frames

  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call disable_display            ; Blank screen via DISSCR and leave DI set

  ; --- 2. Load & Draw Stage 1 Screen Map + Bank 0 Scoreboard + Boss Tiles ---
  ld hl, stage2_screen            ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT
  call load_scoreboard            ; Load Bank 0 HUD digits & draw SCORE/HISCORE/REST

  ; --- 3. Initialize Hardware Sprites for Stage 1 ---
  ld hl, stage2_sprites_attributes_data ; Stage 1 sprite table (player, lasers, enemy)
  ld a, STAGE2_NUM_SPRITES        ; Number of active stage 1 sprites
  call init_sprite_attributes     ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 4. Reset Stage 1 Player/Enemy State & Re-enable Display ---
  call reset_player_state         ; Reset robot form, walk/jump/lasers, alive = 1

  ld a, KEYS_ALL_RELEASED         ; Active-low idle state ($FF = no keys pressed)
  ld (curr_keys), a               ; Initialize current key state for edge detection
  ld (prev_keys), a               ; Initialize previous key state for edge detection
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank

.stage2_loop:
  call wait_vsync                 ; Spin until next VBlank interrupt fires
.stage2_vblank_trace_start:
  ; ==========================================================================
  ; Phase: Render (VBlank-Only VRAM Updates)
  ; ==========================================================================
  ld a, STAGE2_NUM_SPRITES            ; Number of active sprites to upload (17)
  call load_sprite_attributes_rotated ; Upload SAT with slots 2..16 rotated per frame

.stage2_vblank_trace_end:

.stage2_player_controls:
  call poll_keypad                ; Snapshot hardware keys into curr_keys/prev_keys
  call move_player                ; Handle transform, walk animation, and movement
  call apply_player_gravity       ; Pull robot down when not in spaceship form
  call fire_player_laser          ; Fire laser on Space (only while alive)

.stage2_update_entities:
  call move_player_lasers         ; Advance in-flight lasers (even during death delay)
  
  jp .stage2_loop                 ; Keep running Stage 2 during death delay
.stage2_player_dead:

.stage2_game_over:
  ld a, STATE_GAME_OVER           ; Transition to Game Over screen
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return to main_loop -> dispatches game_over


; ==============================================================================
; Routine:      print_stage2
; Description:  Shows the "STAGE 2" title card: blanks the display, clears the
;               screen, hides all sprites, prints "STAGE 2" centered on row 11,
;               turns the display on, and waits STAGE2_TITLE_FRAMES (120 frames
;               = 2 seconds at 60 Hz). Returns with the display ON and
;               interrupts enabled.
; Destroys:     A, BC, DE, HL
; ==============================================================================
print_stage2:
  call prepare_text_screen        ; Blank display, clear screen/sprites, load Bank 1 font
  ld hl, stage2_title_text        ; Source: "STAGE 2" string
  ld de, STAGE2_TITLE_VRAM        ; Destination: row 11, column 12
  call print_text                 ; Write string to the Name Table
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank
  ld b, STAGE2_TITLE_FRAMES       ; Wait 2 seconds (120 frames at 60 Hz)
  jp wait_frames                  ; Wait and return to stage2


; "STAGE 2" title card text (ASCII = tile ID, zero-terminated)
stage2_title_text:
  defb "STAGE 2", 0

; Initial Stage 2 Sprite Attributes (SAT Y, X, Pattern Index, Color)
stage2_sprites_attributes_data:
  defb STAGE2_PLAYER_START_Y - SPRITE_Y_BIAS, STAGE2_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_ARMOR, GRAY       ; Sprite 0: armor
  defb STAGE2_PLAYER_START_Y - SPRITE_Y_BIAS, STAGE2_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_TRIM,  DARK_BLUE  ; Sprite 1: trim
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,              LIGHT_BLUE ; Sprite 2: laser 0 (hidden)
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,              LIGHT_BLUE ; Sprite 3: laser 1 (hidden)
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,              LIGHT_BLUE ; Sprite 4: laser 2 (hidden)
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,              LIGHT_BLUE ; Sprite 5: laser 3 (hidden)

