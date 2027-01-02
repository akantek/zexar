; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Bonus Stage 1 Sprite Configuration ---
STAGE_BONUS1_NUM_SPRITES:    equ 6     ; 2 player + 4 player lasers
STAGE_BONUS1_PLAYER_START_X: equ 20    ; Player start X coordinate
STAGE_BONUS1_PLAYER_START_Y: equ 168   ; Player start Y coordinate (spans rows 168..183)
STAGE_BONUS1_PLAYER_MIN_Y:   equ 20    ; Top playfield ceiling (below scoreboard)


; ==============================================================================
; Routine:      stage_bonus_1
; Description:  Shows the "BONUS 1" title card for 2 seconds, then disables
;               display, draws bonus_stage_1_screen, initializes Bonus Stage 1
;               sprites (player at (20, 168) and 4 hidden lasers), resets
;               player/system state, turns display back on, and runs the
;               VBlank-synced Bonus Stage 1 gameplay loop.
;
; Control Flow: Called from main_loop via dispatch_state. Exits via RET after
;               setting game_state to the next state.
; ==============================================================================
stage_bonus_1:
  ; --- 0. Show "BONUS 1" Title Card for 2 Seconds (120 Frames) ---
  ld hl, stage_bonus_1_title_text ; "BONUS 1" title string
  call show_stage_title           ; Clear screen, print "BONUS 1", wait 120 frames

  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call disable_display            ; Blank screen via DISSCR and leave DI set

  ; --- 2. Load & Draw Bonus Stage 1 Screen Map + Bank 0 Scoreboard ---
  ld hl, bonus_stage_1_screen     ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT
  call load_scoreboard            ; Load Bank 0 HUD digits & draw SCORE/HISCORE/REST

  ; --- 3. Initialize Hardware Sprites for Bonus Stage 1 ---
  ld hl, stage_bonus_1_sprites_attributes_data ; Player + 4 lasers
  ld a, STAGE_BONUS1_NUM_SPRITES  ; Number of active sprites (6)
  call init_sprite_attributes     ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 4. Reset Player/System State & Re-enable Display ---
  call reset_player_state         ; Reset robot form, walk/jump/lasers, clear callbacks
  xor a                           ; A = 0
  ld (sat_rotate_idx), a          ; Start SAT priority rotation at offset 0
  ld (cannon_count), a            ; Clear Stage 1 cannons (safe if laser hits TILE_LETHAL)
  ld a, STAGE_BONUS1_PLAYER_MIN_Y ; Top screen Y limit so player stays below HUD
  ld (player_min_y), a            ; Store active ceiling for move_player
  call reset_keypad               ; Clear curr_keys/prev_keys for edge detection
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank

.stage_bonus1_loop:
  call wait_vsync                 ; Spin until next VBlank interrupt fires

  ; ==========================================================================
  ; Phase: Render (VBlank-Only VRAM Updates)
  ; ==========================================================================
  ld a, STAGE_BONUS1_NUM_SPRITES      ; Number of active sprites to upload (6)
  call load_sprite_attributes_rotated ; Upload SAT with slots 2..5 rotated per frame

  ld a, (score_dirty)             ; Did SCORE or HISCORE change?
  or a                            ; Test dirty flag
  call nz, draw_scoreboard        ; Yes -> redraw 5-digit SCORE & HISCORE in VBlank

  ; ==========================================================================
  ; Phase: Input & Update
  ; ==========================================================================
  call update_fx                  ; Advance active PSG sound effect (non-blocking)
  call move_player_lasers         ; Advance in-flight lasers (even during death delay)

  ld a, (player_alive)            ; Is player still alive?
  or a                            ; 0 = dead, 1 = alive
  jr z, .stage_bonus1_player_dead ; Dead -> skip keypad/player updates & count down

  call poll_keypad                ; Snapshot hardware keys into curr_keys/prev_keys
  call move_player                ; Handle transform, walk animation, and movement
  call apply_player_gravity       ; Pull robot down when not in spaceship form
  call check_player_lethal_collision ; Did player touch a lethal tile?
  jr nz, .stage_bonus1_player_hit ; Hit -> mark dead before allowing a new shot
  call fire_player_laser          ; Fire laser on Space (only while alive)
  jp .stage_bonus1_loop           ; Continue Bonus Stage 1

.stage_bonus1_player_hit:
  call kill_player                ; Mark dead, switch to explosion sprite, play FX
  jp .stage_bonus1_loop           ; Keep running Bonus Stage 1 during death delay

.stage_bonus1_player_dead:
  call update_player_death        ; Tick death countdown & swap explosion frame
  jp nz, .stage_bonus1_loop       ; Keep waiting until all 120 frames elapse
  ld a, STATE_STAGE_BONUS_1       ; Restart Bonus Stage 1 if spare lives remain
  jp finish_player_death          ; Consume life (or Game Over) & return to main_loop


; "BONUS 1" title card text (7 chars, centered at row 11 col 12)
stage_bonus_1_title_text:
  defb "BONUS 1", 0

; Initial Bonus Stage 1 Sprite Attributes (SAT Y, X, Pattern Index, Color)
stage_bonus_1_sprites_attributes_data:
  defb STAGE_BONUS1_PLAYER_START_Y - SPRITE_Y_BIAS, STAGE_BONUS1_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_ARMOR, GRAY       ; Sprite 0: armor
  defb STAGE_BONUS1_PLAYER_START_Y - SPRITE_Y_BIAS, STAGE_BONUS1_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_TRIM,  DARK_BLUE  ; Sprite 1: trim
  defb SPRITE_OFFSCREEN_Y,                          0,                           SPRITE_LASER,              LIGHT_BLUE ; Sprite 2: laser 0 (hidden)
  defb SPRITE_OFFSCREEN_Y,                          0,                           SPRITE_LASER,              LIGHT_BLUE ; Sprite 3: laser 1 (hidden)
  defb SPRITE_OFFSCREEN_Y,                          0,                           SPRITE_LASER,              LIGHT_BLUE ; Sprite 4: laser 2 (hidden)
  defb SPRITE_OFFSCREEN_Y,                          0,                           SPRITE_LASER,              LIGHT_BLUE ; Sprite 5: laser 3 (hidden)
