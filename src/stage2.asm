; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 2 Sprite Configuration ---
STAGE2_NUM_SPRITES:    equ 8      ; 2 player + 4 lasers + 2 meteor layers
STAGE2_PLAYER_START_X: equ 20     ; Player start X coordinate
STAGE2_PLAYER_START_Y: equ 160    ; Player start Y coordinate (spans rows 168..183)
STAGE2_PLAYER_MIN_Y:   equ 20     ; Top playfield ceiling (below scoreboard)
STAGE2_METEOR_START_X: equ 150    ; Meteor start X coordinate
STAGE2_METEOR_START_Y: equ 100    ; Meteor start Y coordinate

stage2:
  ; --- 0. Show "STAGE 2" Title Card for 2 Seconds (120 Frames) ---
  ld hl, stage2_title_text        ; "STAGE 2" title string
  call show_stage_title           ; Clear screen, print "STAGE 2", wait 120 frames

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

  ; --- 4. Initialize scroll
  call reset_boss_state           ; Ensure boss_state = 0 so scroll's boss hooks no-op
  ld hl, stage2_screen_scroll2_init
  ld de, stage2_screen_scroll2_cols
  ld a, stage2_screen_scroll2_max_col
  call reset_scroll_state

  ; --- 5. Reset Stage 2 Player/System State & Re-enable Display ---
  call reset_player_state         ; Reset robot form, walk/jump/lasers, alive = 1
  call reset_meteor_state         ; Start meteor animation on frame 0 (rot0)
  xor a                           ; A = 0
  ld (sat_rotate_idx), a          ; Start SAT priority rotation at offset 0
  ld (cannon_count), a            ; Clear Stage 1 cannons (safe if laser hits TILE_LETHAL)
  ld a, STAGE2_PLAYER_MIN_Y       ; Top screen Y limit so player stays below HUD
  ld (player_min_y), a            ; Store active ceiling for move_player
  call reset_keypad               ; Clear curr_keys/prev_keys for edge detection
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank

.stage2_loop:
  call wait_vsync                 ; Spin until next VBlank interrupt fires
.stage2_vblank_trace_start:
  ; ==========================================================================
  ; Phase: Render (VBlank-Only VRAM Updates)
  ; ==========================================================================
  ld a, STAGE2_NUM_SPRITES            ; Number of active sprites to upload (17)
  call load_sprite_attributes_rotated ; Upload SAT with slots 2..16 rotated per frame

  ; Scroll
  ld a, (scroll_dirty)            ; Did Bank 2 scroll 1 tile left?
  or a                            ; Test dirty flag
  jr z, .stage2_check_score       ; Not dirty -> check scoreboard redraw
  call draw_scroll_bank2          ; Upload 256-byte Bank 2 shadow PNT (~1.64 ms)
  jr .stage2_vblank_trace_end     ; Stagger other VBlank writes to next frame

.stage2_check_score:
  ld a, (score_dirty)             ; Did SCORE or HISCORE change?
  or a                            ; Test dirty flag
  call nz, draw_scoreboard        ; Yes -> redraw 5-digit SCORE & HISCORE in VBlank

.stage2_vblank_trace_end:

.stage2_update_entities:
  call update_fx                  ; Advance active PSG sound effect (non-blocking)
  call update_scroll              ; Scroll Bank 2 left 1 tile / 30f in spaceship mode
  call update_meteor              ; Rotate Stage 2 meteor in place (rot0..rot3)
  call move_player_lasers         ; Advance in-flight lasers (even during death delay)

  ld a, (player_alive)            ; Is player still alive?
  or a                            ; 0 = dead, 1 = alive
  jr z, .stage2_player_dead       ; Dead -> skip keypad/player updates & count down

.stage2_player_controls:
  call poll_keypad                ; Snapshot hardware keys into curr_keys/prev_keys
  call move_player                ; Handle transform, walk animation, and movement
  call apply_player_gravity       ; Pull robot down when not in spaceship form
  call check_player_lethal_collision ; Did player touch a lethal tile (e.g. walker)?
  jr nz, .stage2_player_hit       ; Hit -> mark dead before allowing a new shot
  call fire_player_laser          ; Fire laser on Space (only while alive)
  jp .stage2_loop                 ; Continue Stage 2

.stage2_player_hit:
  call kill_player                ; Mark dead, switch to explosion sprite, play FX
  jp .stage2_loop                 ; Keep running Stage 2 during death delay

.stage2_player_dead:
  call update_player_death        ; Tick death countdown & swap explosion frame
  jp nz, .stage2_loop             ; Keep waiting until all 120 frames elapse

  ld hl, player_lives             ; Remaining spare lives (REST 02 -> 01 -> 00)
  ld a, (hl)                      ; Load current reserve lives count
  or a                            ; Any spare lives left?
  jr z, .stage2_game_over         ; 00 left -> Game Over screen -> Intro
  sub 1                           ; Consume 1 reserve life (BCD-safe: 02 -> 01 -> 00)
  daa                             ; Keep valid packed BCD
  ld (hl), a                      ; Store updated REST count
  ld a, STATE_STAGE2              ; Restart Stage 2 (shows "STAGE 2" card again)
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return to main_loop -> dispatches stage2

.stage2_game_over:
  ld a, STATE_GAME_OVER           ; Transition to Game Over screen
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return to main_loop -> dispatches game_over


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
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_LASER,                LIGHT_BLUE ; Sprite 5: laser 3 (hidden)
  defb STAGE2_METEOR_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR_START_X, SPRITE_METEOR_ROT0_DARK_RED, DARK_RED   ; Sprite 6: meteor dark red
  defb STAGE2_METEOR_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR_START_X, SPRITE_METEOR_ROT0_RED,      RED        ; Sprite 7: meteor red

