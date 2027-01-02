; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 2 Sprite Configuration ---
STAGE2_NUM_SPRITES:     equ 16    ; 2 player + 4 lasers + 10 meteor layers (5 meteors)
STAGE2_PLAYER_START_X:  equ 20    ; Player start X coordinate
STAGE2_PLAYER_START_Y:  equ 160   ; Player start Y coordinate (spans rows 160..175)
STAGE2_PLAYER_MIN_Y:    equ 20    ; Top playfield ceiling (below scoreboard)
STAGE2_METEOR0_START_X: equ 200   ; Meteor 0 start X coordinate (Y += 4)
STAGE2_METEOR0_START_Y: equ 16    ; Meteor 0 start Y coordinate
STAGE2_METEOR1_START_X: equ 150   ; Meteor 1 start X coordinate (Y += 3)
STAGE2_METEOR1_START_Y: equ 16    ; Meteor 1 start Y coordinate
STAGE2_METEOR2_START_X: equ 115   ; Meteor 2 start X coordinate (Y += 1)
STAGE2_METEOR2_START_Y: equ 16    ; Meteor 2 start Y coordinate
STAGE2_METEOR3_START_X: equ 240   ; Meteor 3 start X coordinate (Y += 1)
STAGE2_METEOR3_START_Y: equ 16    ; Meteor 3 start Y coordinate
STAGE2_METEOR4_START_X: equ 95    ; Meteor 4 start X coordinate (Y += 2)
STAGE2_METEOR4_START_Y: equ 16    ; Meteor 4 start Y coordinate

stage2:
  ; --- 0. Show "STAGE 2" Title Card for 2 Seconds (120 Frames) ---
  ld hl, stage2_title_text        ; "STAGE 2" title string
  call show_stage_title           ; Clear screen, print "STAGE 2", wait 120 frames

  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call disable_display            ; Blank screen via DISSCR and leave DI set

  ; --- 2. Load & Draw Stage 2 Screen Map + Bank 0 Scoreboard + Boss Tiles ---
  ld hl, stage2_screen            ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT
  call load_stage2_boss_tiles     ; Preload stage2_boss tiles ($80..$AF) into Banks 1-2
  call load_scoreboard            ; Load Bank 0 HUD digits & draw SCORE/HISCORE/REST

  ; --- 3. Initialize Hardware Sprites for Stage 2 ---
  ld hl, stage2_sprites_attributes_data ; Stage 2 sprite table (player, lasers, meteors)
  ld a, STAGE2_NUM_SPRITES        ; Number of active Stage 2 sprites (16)
  call init_sprite_attributes     ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 4. Initialize Bank 2 Scroll ---
  call reset_stage2_boss_state    ; Reset Stage 2 boss state (inactive until scroll end)
  ld hl, stage2_screen_scroll2_init
  ld de, stage2_screen_scroll2_cols
  ld a, stage2_screen_scroll2_max_col
  call reset_scroll_state

  ; --- 5. Reset Stage 2 Player/System State & Re-enable Display ---
  call reset_player_state         ; Reset robot form, walk/jump/lasers, alive = 1
  ld hl, check_stage2_laser_hit   ; Register Stage 2 laser-vs-meteor callback
  ld (laser_hit_handler), hl
  ld hl, stage2_boss_hooks        ; Register Stage 2 boss hit & scroll hooks
  ld (boss_hooks_ptr), hl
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
  ld a, STAGE2_NUM_SPRITES            ; Number of active sprites to upload (16)
  call load_sprite_attributes_rotated ; Upload SAT with slots 2..15 rotated per frame

  ; Scroll
  ld a, (scroll_dirty)            ; Did Bank 2 scroll 1 tile left?
  or a                            ; Test dirty flag
  jr z, .stage2_check_meteor      ; Not dirty -> run meteor & scoreboard updates
  call draw_scroll_bank2          ; Upload 256-byte Bank 2 shadow PNT (~1.64 ms)
  jr .stage2_vblank_trace_end     ; Stagger other VBlank writes to next frame

.stage2_check_meteor:
  ld a, (meteor_dirty)            ; Did meteor rotate to a new 45-deg frame?
  or a                            ; Test dirty flag
  jr z, .stage2_check_boss        ; Not dirty -> check Stage 2 boss VBlank updates
  call draw_meteor_pattern        ; Yes -> stream 64-byte frame to VRAM_SPT (~0.4 ms)
  jr .stage2_check_score          ; Stagger boss VRAM uploads to next VBlank

.stage2_check_boss:
  ld a, (stage2_boss_dirty)       ; Did Stage 2 boss spawn or vanish?
  or a                            ; Test dirty flag
  jr z, .stage2_check_boss_color  ; Not dirty -> check Stage 2 boss color flash
  call draw_stage2_boss           ; Yes -> draw/erase static 8x8 boss at (24, 15)
  jr .stage2_check_score          ; Stagger color upload to next VBlank if both set

.stage2_check_boss_color:
  ld a, (stage2_boss_flash_dirty) ; Did Stage 2 boss toggle normal <-> flash color?
  or a                            ; Test dirty flag
  call nz, draw_stage2_boss_color ; Yes -> update Bank 1-2 boss CT in VBlank

.stage2_check_score:
  ld a, (score_dirty)             ; Did SCORE or HISCORE change?
  or a                            ; Test dirty flag
  call nz, draw_scoreboard        ; Yes -> redraw 5-digit SCORE & HISCORE in VBlank

.stage2_vblank_trace_end:

.stage2_update_entities:
  call update_fx                  ; Advance active PSG sound effect (non-blocking)

  ; --- Boss Defeated: Hold Stage 2 Until boss_explosion_fx Fully Finishes ---
  ld a, (stage2_boss_state)       ; Has Stage 2 boss been defeated?
  cp STAGE2_BOSS_DEFEATED
  jr nz, .stage2_run_entities     ; Still playing -> normal gameplay update

  ld hl, (fx_ptr)                 ; Only leave Stage 2 once boss_explosion_fx ends
  ld a, h
  or l
  jp nz, .stage2_loop             ; FX still playing -> keep advancing VBlank & FX
  jp .stage2_won                  ; FX finished (fx_ptr == 0) -> transition to Bonus Stage 1

.stage2_run_entities:
  call update_scroll              ; Scroll Bank 2 left 1 tile / 30f in spaceship mode
  call update_meteor              ; Rotate & move Stage 2 meteors (X -= 1, per-meteor Y speed)
  call update_stage2_boss         ; Tick Stage 2 boss hit-flash countdown (if active)
  call move_player_lasers         ; Advance in-flight lasers (even during death delay)

  ; Spawn static Stage 2 boss once horizontal scroll reaches the right edge
  ld a, (stage2_boss_state)       ; Already spawned or defeated?
  or a
  jr nz, .stage2_check_defeated   ; Yes -> check if laser just defeated boss
  ld a, (scroll_col)              ; Reached end of Stage 2 [scroll 2] (col 64)?
  cp stage2_screen_scroll2_max_col
  call nc, spawn_stage2_boss      ; Yes -> show Stage 2 boss at right side of screen
  jr .stage2_check_alive

.stage2_check_defeated:
  cp STAGE2_BOSS_DEFEATED         ; Did a laser just defeat the boss on this frame?
  jp z, .stage2_loop              ; Yes -> skip collisions/fire & wait for explosion FX

.stage2_check_alive:
  ld a, (player_alive)            ; Is player still alive?
  or a                            ; 0 = dead, 1 = alive
  jr z, .stage2_player_dead       ; Dead -> skip keypad/player updates & count down

.stage2_player_controls:
  call poll_keypad                ; Snapshot hardware keys into curr_keys/prev_keys
  call move_player                ; Handle transform, walk animation, and movement
  call apply_player_gravity       ; Pull robot down when not in spaceship form
  call check_player_meteor_collision ; Did player touch any falling meteor?
  jr nz, .stage2_player_hit_meteor ; Hit -> explode meteor & kill player
  call check_player_lethal_collision ; Did player touch a lethal tile (e.g. walker)?
  jr nz, .stage2_player_hit       ; Hit -> mark dead before allowing a new shot
  call fire_player_laser          ; Fire laser on Space (only while alive)
  jp .stage2_loop                 ; Continue Stage 2

.stage2_won:
  ld a, STATE_STAGE_BONUS_1       ; Transition to Bonus Stage 1
  ld (game_state), a              ; Store next state for main_loop dispatcher
  ret                             ; Return to main_loop -> dispatches stage_bonus_1

.stage2_player_hit_meteor:
  call explode_meteor             ; Explode collided meteor A (20f + 20f)
.stage2_player_hit:
  call kill_player                ; Mark dead, switch to explosion sprite, play FX
  jp .stage2_loop                 ; Keep running Stage 2 during death delay

.stage2_player_dead:
  call update_player_death        ; Tick death countdown & swap explosion frame
  jp nz, .stage2_loop             ; Keep waiting until all 120 frames elapse
  ld a, STATE_STAGE2              ; Restart Stage 2 if spare lives remain
  jp finish_player_death          ; Consume life (or Game Over) & return to main_loop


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
  defb STAGE2_METEOR0_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR0_START_X, SPRITE_METEOR_ROT0_DARK_RED, DARK_RED   ; Sprite 6: meteor 0 dark red
  defb STAGE2_METEOR0_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR0_START_X, SPRITE_METEOR_ROT0_RED,      YELLOW     ; Sprite 7: meteor 0 yellow
  defb STAGE2_METEOR1_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR1_START_X, SPRITE_METEOR_ROT0_DARK_RED, DARK_RED   ; Sprite 8: meteor 1 dark red
  defb STAGE2_METEOR1_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR1_START_X, SPRITE_METEOR_ROT0_RED,      YELLOW     ; Sprite 9: meteor 1 yellow
  defb STAGE2_METEOR2_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR2_START_X, SPRITE_METEOR_ROT0_DARK_RED, DARK_RED   ; Sprite 10: meteor 2 dark red
  defb STAGE2_METEOR2_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR2_START_X, SPRITE_METEOR_ROT0_RED,      YELLOW     ; Sprite 11: meteor 2 yellow
  defb STAGE2_METEOR3_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR3_START_X, SPRITE_METEOR_ROT0_DARK_RED, DARK_RED   ; Sprite 12: meteor 3 dark red
  defb STAGE2_METEOR3_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR3_START_X, SPRITE_METEOR_ROT0_RED,      YELLOW     ; Sprite 13: meteor 3 yellow
  defb STAGE2_METEOR4_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR4_START_X, SPRITE_METEOR_ROT0_DARK_RED, DARK_RED   ; Sprite 14: meteor 4 dark red
  defb STAGE2_METEOR4_START_Y - SPRITE_Y_BIAS, STAGE2_METEOR4_START_X, SPRITE_METEOR_ROT0_RED,      YELLOW     ; Sprite 15: meteor 4 yellow

