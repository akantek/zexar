; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 1 Sprite Configuration ---
STAGE1_NUM_SPRITES:    equ 17     ; 2 player + 4 laser + 10 enemy + 1 enemy shot
STAGE1_PLAYER_START_X: equ 20     ; Player start X coordinate
STAGE1_PLAYER_START_Y: equ 168    ; Player start Y coordinate (spans rows 168..183)
STAGE1_ENEMY0_START_X: equ 200    ; Enemy 0 start X coordinate
STAGE1_ENEMY0_START_Y: equ 80     ; Enemy 0 start Y coordinate
STAGE1_ENEMY1_START_X: equ 180    ; Enemy 1 start X coordinate
STAGE1_ENEMY1_START_Y: equ 50     ; Enemy 1 start Y coordinate
STAGE1_ENEMY2_START_X: equ 190    ; Enemy 2 start X coordinate
STAGE1_ENEMY2_START_Y: equ 100    ; Enemy 2 start Y coordinate
STAGE1_ENEMY3_START_X: equ 215    ; Enemy 3 start X coordinate
STAGE1_ENEMY3_START_Y: equ 30     ; Enemy 3 start Y coordinate
STAGE1_ENEMY4_START_X: equ 230    ; Enemy 4 start X coordinate
STAGE1_ENEMY4_START_Y: equ 120    ; Enemy 4 start Y coordinate
STAGE1_PLAYER_MIN_Y:   equ 20     ; Top playfield ceiling (below scoreboard)
STAGE1_TITLE_FRAMES:   equ 120    ; "STAGE 1" title card duration (2 seconds at 60 Hz)
STAGE1_TITLE_ROW:      equ 11     ; Title row (Bank 1: rows 8-15)
STAGE1_TITLE_COL:      equ 12     ; Title column (centers the 7-char string)
STAGE1_TITLE_VRAM:     equ VRAM_PNT + STAGE1_TITLE_ROW * SCREEN_COLS + STAGE1_TITLE_COL


; ==============================================================================
; Routine:      stage1
; Description:  Shows the "STAGE 1" title card for 2 seconds, then disables
;               display, draws stage1_screen, initializes Stage 1 sprites
;               (player at (20, 168), 4 hidden lasers, 5 Wave 0 enemies, and
;               1 cannon shot slot), resets player/enemy/boss/cannon/scroll
;               state, turns the display back on, and runs the VBlank-synced
;               Stage 1 gameplay loop (Wave 0 -> space_enemy -> Stage 1 Boss).
;
; Control Flow: Called from main_loop via dispatch_state. Exits via RET after
;               setting game_state to STATE_STAGE1 (if REST > 0 on player death),
;               STATE_GAME_OVER (if REST == 0 on player death), or STATE_STAGE2
;               (once boss_explosion_fx finishes playing after boss defeat).
; ==============================================================================
stage1:
  ; --- 0. Show "STAGE 1" Title Card for 2 Seconds (120 Frames) ---
  call print_stage1               ; Clear screen, print "STAGE 1", wait 120 frames

  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call disable_display            ; Blank screen via DISSCR and leave DI set

  ; --- 2. Load & Draw Stage 1 Screen Map + Bank 0 Scoreboard + Boss Tiles ---
  ld hl, stage1_screen            ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT
  call load_boss_tiles            ; Preload boss & beam tiles ($80..$8A) into Banks 0-2
  call load_scoreboard            ; Load Bank 0 HUD digits & draw SCORE/HISCORE/REST

  ; --- 3. Initialize Hardware Sprites for Stage 1 ---
  ld hl, stage1_sprites_attributes_data ; Stage 1 sprite table (player, lasers, enemy)
  ld a, STAGE1_NUM_SPRITES        ; Number of active stage 1 sprites
  call init_sprite_attributes     ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 4. Reset Stage 1 Player/Enemy State & Re-enable Display ---
  call reset_player_state         ; Reset robot form, walk/jump/lasers, alive = 1
  call reset_enemy_state          ; Reset enemy anim timer & set all enemies alive
  call reset_boss_state           ; Reset Stage 1 boss state (spawns in Wave 2)
  call reset_cannon_state         ; Reset cannon facing (left) & clear dirty flag
  call reset_enemy_shots          ; Clear all enemy projectile slots
  call reset_scroll_state         ; Initialize Bank 2 shadow buffer & scroll timer
  xor a                           ; A = 0
  ld (sat_rotate_idx), a          ; Start SAT priority rotation at offset 0
  ld a, STAGE1_PLAYER_MIN_Y       ; Top screen Y limit so player stays below HUD
  ld (player_min_y), a            ; Store active ceiling for move_player
  ld a, KEYS_ALL_RELEASED         ; Active-low idle state ($FF = no keys pressed)
  ld (curr_keys), a               ; Initialize current key state for edge detection
  ld (prev_keys), a               ; Initialize previous key state for edge detection
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank

.stage1_loop:
  call wait_vsync                 ; Spin until next VBlank interrupt fires
.stage1_vblank_trace_start:
  ; ==========================================================================
  ; Phase: Render (VBlank-Only VRAM Updates)
  ; ==========================================================================
  ld a, STAGE1_NUM_SPRITES        ; Number of active sprites to upload (17)
  call load_sprite_attributes_rotated ; Upload SAT with slots 2..16 rotated per frame

  ld a, (scroll_dirty)            ; Did Bank 2 scroll 1 tile left?
  or a                            ; Test dirty flag
  jr z, .stage1_check_cannon      ; Not dirty -> run cannon/boss VBlank updates
  call draw_scroll_bank2          ; Upload 256-byte Bank 2 shadow PNT (~1.64 ms)
  jr .stage1_check_score_only     ; Stagger cannon/boss/beam writes to next frame

.stage1_check_cannon:
  ld a, (cannon_dirty)            ; Did any cannon change facing or explode?
  or a                            ; Test dirty flag
  call nz, draw_cannon            ; Yes -> update dirty 2x2 cannon tiles in VRAM_PNT

  ld a, (cannon_flash_dirty)      ; Did the cannon switch normal <-> flash color?
  or a                            ; Test dirty flag
  call nz, draw_cannon_color      ; Yes -> update Bank 2 cannon Color Table in VBlank

  ld a, (boss_dirty)              ; Did the boss spawn, move, animate, or vanish?
  or a                            ; Test dirty flag
  jr z, .stage1_check_boss_color  ; Not dirty -> check boss color table flash
  call draw_boss                  ; Update boss Name Table in VBlank (~0.9 ms)
  jr .stage1_check_score          ; Stagger color upload to next VBlank if both set

.stage1_check_boss_color:
  ld a, (boss_flash_dirty)        ; Did the boss switch normal <-> flash color?
  or a                            ; Test dirty flag
  call nz, draw_boss_color        ; Yes -> update Banks 0-2 boss CT in VBlank

.stage1_check_score:
  ld a, (boss_beam_dirty)         ; Did the boss turn twin laser beams on/off?
  or a                            ; Test dirty flag
  call nz, draw_boss_beam         ; Yes -> draw/erase boss_laser rows in VBlank

.stage1_check_score_only:
  ld a, (score_dirty)             ; Did SCORE or HISCORE change?
  or a                            ; Test dirty flag
  call nz, draw_scoreboard        ; Yes -> redraw 5-digit SCORE & HISCORE in VBlank

.stage1_vblank_trace_end:
  ; ==========================================================================
  ; Phase: Input & Update
  ; ==========================================================================
  call update_fx                  ; Advance active PSG sound effect (non-blocking)

  ; --- Boss Defeated: Hold Stage 1 Until boss_explosion_fx Fully Finishes ---
  ld a, (stage1_wave)             ; In Wave 2 (Stage 1 Boss)?
  cp WAVE_BOSS
  jr nz, .stage1_update_entities  ; Not in boss wave -> normal gameplay update
  ld a, (boss_hp)                 ; Has boss been defeated (0 HP)?
  or a
  jr nz, .stage1_update_entities  ; Boss still alive -> normal gameplay update

  ld hl, (fx_ptr)                 ; Only leave Stage 1 once boss_explosion_fx ends
  ld a, h
  or l
  jp nz, .stage1_loop             ; FX still playing -> keep advancing VBlank & FX
  jp .stage1_won                  ; FX finished (fx_ptr == 0) -> transition to Won

.stage1_update_entities:
  call update_scroll              ; Scroll Bank 2 left 1 tile / 30f in spaceship mode
  call update_enemies             ; Move/animate live enemies or tick explosions
  call update_boss                ; Tick boss hit-flash and 2-frame animation
  call update_cannon              ; Track player, fire, & tick flash timer before laser hits
  call move_player_lasers         ; Advance in-flight lasers (even during death delay)
  call move_enemy_shots           ; Advance in-flight enemy projectiles

  ld a, (player_alive)            ; Is player still alive?
  or a                            ; 0 = dead, 1 = alive
  jr z, .stage1_player_dead       ; Dead -> skip keypad/player updates & count down

  ld a, (stage1_wave)             ; Wave 0 = 5 enemies, Wave 1 = space_enemy, Wave 2 = boss
  cp WAVE_BOSS                    ; Currently fighting Stage 1 boss?
  jr nz, .stage1_check_wave_clear ; Wave 0/1 -> check if all enemies finished exploding
  ld a, (boss_hp)                 ; Did a laser just defeat the boss on this frame?
  or a
  jp z, .stage1_loop              ; Yes -> skip collisions/fire & wait for explosion FX
  jr .stage1_player_controls      ; Boss still alive -> continue fighting

.stage1_check_wave_clear:
  call check_all_enemies_dead     ; Did all active wave enemies finish exploding?
  jr nz, .stage1_player_controls  ; Any enemy alive or exploding -> keep playing
  ld a, (stage1_wave)             ; Wave 0 or Wave 1 just cleared?
  cp WAVE_SPACE_ENEMY
  jr z, .stage1_spawn_boss        ; Wave 1 dead -> spawn boss once scroll finishes
  call spawn_space_enemy          ; Wave 0 (5 enemies) dead -> spawn space_enemy
  jr .stage1_player_controls      ; Keep playing Stage 1

.stage1_spawn_boss:
  ld a, (scroll_col)              ; Has Bank 2 finished scrolling all the way right?
  cp stage1_screen_scroll2_max_col
  jr c, .stage1_player_controls   ; Still scrolling -> wait before spawning boss
  call spawn_stage1_boss          ; Wave 1 cleared & scroll done -> spawn boss (10 HP)

.stage1_player_controls:
  call poll_keypad                ; Snapshot hardware keys into curr_keys/prev_keys
  call move_player                ; Handle transform, walk animation, and movement
  call apply_player_gravity       ; Pull robot down when not in spaceship form
  call check_player_enemy_collision ; Did player touch any enemy?
  jr nz, .stage1_player_hit_enemy ; Hit -> explode enemy (+10 pts) & kill player
  call check_player_lethal_collision ; Did player touch a lethal tile (e.g. cannon)?
  jr nz, .stage1_player_hit       ; Hit -> mark dead before allowing a new shot
  call check_player_enemy_shot_collision ; Did an enemy shot hit the player?
  jr nz, .stage1_player_hit       ; Hit -> mark dead before allowing a new shot
  call fire_player_laser          ; Fire laser on Space (only while alive)
  jp .stage1_loop                 ; Continue Stage 1

.stage1_won:
  ld a, STATE_STAGE2              ; Transition to Stage 2
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return to main_loop -> dispatches stage2

.stage1_player_hit_enemy:
  call explode_enemy              ; Explode collided enemy A & award +10 points
.stage1_player_hit:
  call kill_player                ; Mark dead, switch to explosion sprite, play FX
  jp .stage1_loop                 ; Keep running Stage 1 during death delay

.stage1_player_dead:
  call update_player_death        ; Tick death countdown & swap explosion frame
  jp nz, .stage1_loop             ; Keep waiting until all 120 frames elapse

  ld hl, player_lives             ; Remaining spare lives (REST 02 -> 01 -> 00)
  ld a, (hl)                      ; Load current reserve lives count
  or a                            ; Any spare lives left?
  jr z, .stage1_game_over         ; 00 left -> Game Over screen -> Intro
  sub 1                           ; Consume 1 reserve life (BCD-safe: 02 -> 01 -> 00)
  daa                             ; Keep valid packed BCD
  ld (hl), a                      ; Store updated REST count
  ld a, STATE_STAGE1              ; Restart Stage 1 (shows "STAGE 1" card again)
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return to main_loop -> dispatches stage1

.stage1_game_over:
  ld a, STATE_GAME_OVER           ; Transition to Game Over screen
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return to main_loop -> dispatches game_over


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
  call prepare_text_screen        ; Blank display, clear screen/sprites, load Bank 1 font
  ld hl, stage1_title_text        ; Source: "STAGE 1" string
  ld de, STAGE1_TITLE_VRAM        ; Destination: row 11, column 12
  call print_text                 ; Write string to the Name Table
  call enable_display_sync        ; Turn display on, enable IRQ, clear stale VBlank
  ld b, STAGE1_TITLE_FRAMES       ; Wait 2 seconds (120 frames at 60 Hz)
  jp wait_frames                  ; Wait and return to stage1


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
  defb STAGE1_ENEMY1_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY1_START_X, SPRITE_ENEMY_GRAY,         GRAY       ; Sprite 8: enemy 1 gray
  defb STAGE1_ENEMY1_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY1_START_X, SPRITE_ENEMY_WHITE,        WHITE      ; Sprite 9: enemy 1 white
  defb STAGE1_ENEMY2_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY2_START_X, SPRITE_ENEMY_GRAY,         GRAY       ; Sprite 10: enemy 2 gray
  defb STAGE1_ENEMY2_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY2_START_X, SPRITE_ENEMY_WHITE,        WHITE      ; Sprite 11: enemy 2 white
  defb STAGE1_ENEMY3_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY3_START_X, SPRITE_ENEMY_GRAY,         GRAY       ; Sprite 12: enemy 3 gray
  defb STAGE1_ENEMY3_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY3_START_X, SPRITE_ENEMY_WHITE,        WHITE      ; Sprite 13: enemy 3 white
  defb STAGE1_ENEMY4_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY4_START_X, SPRITE_ENEMY_GRAY,         GRAY       ; Sprite 14: enemy 4 gray
  defb STAGE1_ENEMY4_START_Y - SPRITE_Y_BIAS, STAGE1_ENEMY4_START_X, SPRITE_ENEMY_WHITE,        WHITE      ; Sprite 15: enemy 4 white
  defb SPRITE_OFFSCREEN_Y,                    0,                     SPRITE_CANNON_SHOOT,       RED        ; Sprite 16: cannon shot (hidden)
