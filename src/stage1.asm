; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 1 Sprite Configuration ---
STAGE1_NUM_SPRITES:    equ 8      ; 2 player + 4 laser + 2 enemy sprite layers
STAGE1_PLAYER_START_X: equ 20     ; Player start X coordinate
STAGE1_PLAYER_START_Y: equ 168    ; Player start Y coordinate (spans rows 168..183)
STAGE1_ENEMY0_START_X: equ 200    ; Enemy 0 start X coordinate
STAGE1_ENEMY0_START_Y: equ 80     ; Enemy 0 start Y coordinate
STAGE1_PLAYER_MIN_Y:   equ 20     ; Top playfield ceiling (below scoreboard)
STAGE1_TITLE_FRAMES:   equ 120    ; "STAGE 1" title card duration (2 seconds at 60 Hz)
STAGE1_TITLE_ROW:      equ 11     ; Title row (Bank 1: rows 8-15)
STAGE1_TITLE_COL:      equ 12     ; Title column (centers the 7-char string)
STAGE1_TITLE_VRAM:     equ VRAM_PNT + STAGE1_TITLE_ROW * SCREEN_COLS + STAGE1_TITLE_COL


; ==============================================================================
; Routine:      stage1
; Description:  Shows the "STAGE 1" title card for 2 seconds, then disables
;               display, draws stage1_screen, initializes the player sprite at
;               (20, 160), resets player state, turns the display back on, and
;               runs the stage 1 VBlank-synced gameplay loop.
;
; Control Flow: Called from main_loop via dispatch_state. For now the loop
;               never exits; once gameplay exists it will set game_state
;               (e.g. STATE_GAME_OVER) and return via RET.
; ==============================================================================
stage1:
  ; --- 0. Show "STAGE 1" Title Card for 2 Seconds (120 Frames) ---
  call print_stage1               ; Clear screen, print "STAGE 1", wait 120 frames

  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call disable_display            ; Blank screen via DISSCR and leave DI set

  ; --- 2. Load & Draw Stage 1 Screen Map ---
  ld hl, stage1_screen            ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT

  ; --- 3. Initialize Hardware Sprites for Stage 1 ---
  ld hl, stage1_sprites_attributes_data ; Stage 1 sprite table (X = 20, Y = 160)
  ld a, STAGE1_NUM_SPRITES        ; Number of active stage 1 sprites
  call init_sprite_attributes     ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 4. Reset Stage 1 Player State & Re-enable Display ---
  xor a                           ; A = 0
  ld (player_anim_frame), a       ; Start robot walk cycle on frame 0 (ZEXAR1)
  ld (player_state), a            ; Start in PLAYER_STATE_ROBOT (0)
  ld (player_facing), a           ; Start facing right (PLAYER_FACING_RIGHT = 0)
  ld (player_jump_idx), a         ; Not jumping at stage start
  ld (player_jump_vx), a          ; Zero jump horizontal velocity
  ld (player_transform_timer), a  ; Clear transformation frame timer
  ld (player_laser_active + 0), a ; No laser 0 in flight at stage start
  ld (player_laser_active + 1), a ; No laser 1 in flight at stage start
  ld (player_laser_active + 2), a ; No laser 2 in flight at stage start
  ld (player_laser_active + 3), a ; No laser 3 in flight at stage start
  ld (player_laser_cooldown), a   ; Ready to fire immediately at stage start
  ld (sat_rotate_idx), a          ; Start SAT priority rotation at offset 0
  ld (enemy_anim_timer), a        ; Start enemy animation on frame 0
  ld a, STAGE1_PLAYER_MIN_Y       ; Top screen Y limit so player stays below HUD
  ld (player_min_y), a            ; Store active ceiling for move_player
  ld a, $FF                       ; $FF = all keys released (active-low keypad)
  ld (curr_keys), a               ; Initialize current key state for edge detection
  ld (prev_keys), a               ; Initialize previous key state for edge detection
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank

.stage1_loop:
  call wait_vsync                 ; Spin until next VBlank interrupt fires
.stage1_vblank_trace_start:
  ; ==========================================================================
  ; Phase: Render (VBlank-Only VRAM Updates)
  ; ==========================================================================
  ld a, STAGE1_NUM_SPRITES        ; Number of active sprites to upload (8)
  call load_sprite_attributes_rotated ; Upload SAT with slots 2..7 rotated per frame

.stage1_vblank_trace_end:
  ; ==========================================================================
  ; Phase: Input & Update
  ; ==========================================================================
  call poll_keypad                ; Snapshot hardware keys into curr_keys/prev_keys
  call update_fx                  ; Advance active PSG sound effect (non-blocking)
  call move_player                ; Handle transform, walk animation, and movement
  call apply_player_gravity       ; Pull robot down when not in spaceship form
  call update_player_laser        ; Fire laser on Space & advance active bolts
  call update_enemy               ; Cycle enemy sprite pattern every 4 frames

  jr .stage1_loop                 ; Stay on stage 1


; ==============================================================================
; Routine:      print_stage1
; Description:  Shows the "STAGE 1" title card: blanks the display, clears the
;               screen, hides all sprites, prints "STAGE 1" centered on row 11,
;               turns the display on, and waits STAGE1_TITLE_FRAMES (120 frames
;               = 2 seconds at 60 Hz). Returns with the display ON and
;               interrupts enabled.
; Destroys:     A, BC, DE, HL
; ==============================================================================
print_stage1:
  call disable_display            ; Blank screen via DISSCR and leave DI set
  call clear_screen2              ; Blank tile 0 in all banks & clear Name Table
  xor a                           ; A = 0 active sprites (fill SAT with $D0)
  call init_sprite_attributes     ; Hide all sprites left over from intro
  ld de, VRAM_PGT_BANK1           ; Title row 11 lives in Bank 1 (rows 8-15)
  call load_text_font             ; Load 0-9, A-Z, and space at ASCII tile IDs
  ld hl, stage1_title_text        ; Source: "STAGE 1" string
  ld de, STAGE1_TITLE_VRAM        ; Destination: row 11, column 12
  call print_text                 ; Write string to the Name Table
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank

  ld b, STAGE1_TITLE_FRAMES       ; B = 120 VBlank frames (~2 seconds at 60 Hz)
.print_stage1_loop:
  call wait_vsync                 ; Wait for next VBlank (preserves B)
  djnz .print_stage1_loop         ; Loop until all 120 frames have elapsed
  ret                             ; Return to stage1


; "STAGE 1" title card text (ASCII = tile ID, zero-terminated)
stage1_title_text:
  defb "STAGE 1", 0

; Initial Stage 1 Sprite Attributes (SAT Y, X, Pattern Index, Color)
stage1_sprites_attributes_data:
  defb STAGE1_PLAYER_START_Y - SPRITE_Y_BIAS, STAGE1_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_ARMOR, GRAY       ; Sprite 0: armor
  defb STAGE1_PLAYER_START_Y - SPRITE_Y_BIAS, STAGE1_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_TRIM,  DARK_BLUE  ; Sprite 1: trim
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,              LIGHT_BLUE ; Sprite 2: laser 0 (hidden)
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,              LIGHT_BLUE ; Sprite 3: laser 1 (hidden)
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,              LIGHT_BLUE ; Sprite 4: laser 2 (hidden)
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,              LIGHT_BLUE ; Sprite 5: laser 3 (hidden)
  defb STAGE1_ENEMY0_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY0_START_X, SPRITE_ENEMY_GRAY,         GRAY       ; Sprite 6: enemy 0 gray
  defb STAGE1_ENEMY0_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY0_START_X, SPRITE_ENEMY_WHITE,        WHITE      ; Sprite 7: enemy 0 white
