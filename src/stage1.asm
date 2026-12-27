; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 1 Sprite Configuration ---
STAGE1_NUM_SPRITES:    equ 12     ; 2 player + 4 laser + 6 enemy sprite layers (3 enemies)
STAGE1_PLAYER_START_X: equ 20     ; Player start X coordinate
STAGE1_PLAYER_START_Y: equ 168    ; Player start Y coordinate (spans rows 168..183)
STAGE1_ENEMY0_START_X: equ 200    ; Enemy 0 start X coordinate
STAGE1_ENEMY0_START_Y: equ 80     ; Enemy 0 start Y coordinate
STAGE1_ENEMY1_START_X: equ 180    ; Enemy 1 start X coordinate
STAGE1_ENEMY1_START_Y: equ 50     ; Enemy 1 start Y coordinate
STAGE1_ENEMY2_START_X: equ 190    ; Enemy 2 start X coordinate
STAGE1_ENEMY2_START_Y: equ 100    ; Enemy 2 start Y coordinate
STAGE1_PLAYER_MIN_Y:   equ 20     ; Top playfield ceiling (below scoreboard)
STAGE1_TITLE_FRAMES:   equ 120    ; "STAGE 1" title card duration (2 seconds at 60 Hz)
STAGE1_DEATH_FRAMES:   equ 120    ; Post-death freeze before Game Over (2 seconds at 60 Hz)
STAGE1_WIN_FRAMES:     equ 30     ; Post-victory delay before Won screen (0.5 seconds at 60 Hz)
STAGE1_TITLE_ROW:      equ 11     ; Title row (Bank 1: rows 8-15)
STAGE1_TITLE_COL:      equ 12     ; Title column (centers the 7-char string)
STAGE1_TITLE_VRAM:     equ VRAM_PNT + STAGE1_TITLE_ROW * SCREEN_COLS + STAGE1_TITLE_COL

; --- Stage 1 Non-Mobile Cannon Configuration (Bank 2: Rows 17-18, Cols 15-16) ---
STAGE1_CANNON_ROW:     equ 17     ; Top tile row of 2x2 cannon (Bank 2 row 1)
STAGE1_CANNON_COL:     equ 15     ; Left tile column of 2x2 cannon
STAGE1_CANNON_X:       equ STAGE1_CANNON_COL * 8 ; Screen X of cannon (120)
STAGE1_CANNON_VRAM1:   equ VRAM_PNT + STAGE1_CANNON_ROW * SCREEN_COLS + STAGE1_CANNON_COL
STAGE1_CANNON_VRAM2:   equ STAGE1_CANNON_VRAM1 + SCREEN_COLS
CANNON_DIR_RIGHT:      equ 0      ; cannon0_* (player X >= cannon X)
CANNON_DIR_LEFT:       equ 1      ; cannon1_* (player X <  cannon X)


; ==============================================================================
; Routine:      stage1
; Description:  Shows the "STAGE 1" title card for 2 seconds, then disables
;               display, draws stage1_screen, initializes Stage 1 sprites
;               (player at (20, 168), 4 hidden lasers, enemies at (200, 80),
;               (180, 50), and (190, 100)), resets player/enemy state, turns the display
;               back on, and runs the Stage 1 VBlank-synced gameplay loop.
;
; Control Flow: Called from main_loop via dispatch_state. Exits via RET after
;               setting game_state to STATE_GAME_OVER (120 frames after player
;               death) or STATE_WON (30 frames after all enemies finish exploding).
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
  ld hl, stage1_sprites_attributes_data ; Stage 1 sprite table (player, lasers, enemy)
  ld a, STAGE1_NUM_SPRITES        ; Number of active stage 1 sprites
  call init_sprite_attributes     ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 4. Reset Stage 1 Player/Enemy State & Re-enable Display ---
  call reset_player_state         ; Reset robot form, walk/jump/lasers, alive = 1
  call reset_enemy_state          ; Reset enemy anim timer & set all enemies alive
  xor a                           ; A = 0
  ld (sat_rotate_idx), a          ; Start SAT priority rotation at offset 0
  ld (stage1_cannon_dirty), a     ; Screenmap already starts with cannon1 (left)
  ld a, CANNON_DIR_LEFT           ; Player starts at X=20 < 120 -> facing left
  ld (stage1_cannon_dir), a       ; Track current cannon direction
  ld a, STAGE1_WIN_FRAMES         ; 30 frames (0.5s) delay after all enemies die
  ld (stage1_win_timer), a        ; Preload post-victory countdown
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
  ld a, STAGE1_NUM_SPRITES        ; Number of active sprites to upload (12)
  call load_sprite_attributes_rotated ; Upload SAT with slots 2..11 rotated per frame

  ld a, (stage1_cannon_dirty)     ; Did the cannon change facing?
  or a                            ; Test dirty flag
  call nz, draw_stage1_cannon     ; Yes -> swap 2x2 cannon tiles via print_text

.stage1_vblank_trace_end:
  ; ==========================================================================
  ; Phase: Input & Update
  ; ==========================================================================
  call update_fx                  ; Advance active PSG sound effect (non-blocking)
  call update_enemies             ; Move/animate live enemies or tick explosions
  call move_player_lasers         ; Advance in-flight lasers (even during death delay)
  call update_stage1_cannon       ; Point cannon left (X < 120) or right (X >= 120)

  ld a, (player_alive)            ; Is player still alive?
  or a                            ; 0 = dead, 1 = alive
  jr z, .stage1_player_dead       ; Dead -> skip keypad/player updates & count down

  call check_all_enemies_dead     ; Did all enemies finish exploding?
  jr nz, .stage1_player_controls  ; Any enemy alive or exploding -> keep playing
  ld hl, stage1_win_timer         ; All enemies dead -> count down 30 frames (0.5s)
  dec (hl)                        ; Decrement remaining victory delay frames
  jr z, .stage1_won               ; 30 frames elapsed -> transition to Won screen

.stage1_player_controls:
  call poll_keypad                ; Snapshot hardware keys into curr_keys/prev_keys
  call move_player                ; Handle transform, walk animation, and movement
  call apply_player_gravity       ; Pull robot down when not in spaceship form
  call check_player_enemy_collision ; Did player touch any enemy?
  jr nz, .stage1_player_hit       ; Hit -> mark dead before allowing a new shot
  call fire_player_laser          ; Fire laser on Space (only while alive)
  jr .stage1_loop                 ; Continue Stage 1

.stage1_won:
  ld a, STATE_WON                 ; Transition to Victory screen
  ld (game_state), a              ; Store next state for main_loop
  ret                             ; Return to main_loop -> dispatches won

.stage1_player_hit:
  xor a                           ; A = 0 (dead)
  ld (player_alive), a            ; Mark player dead
  ld a, STAGE1_DEATH_FRAMES       ; 120 frames (2 seconds at 60 Hz)
  ld (player_death_timer), a      ; Start post-death delay before Game Over
  ld a, SPRITE_PLAYER_EXPLOSION_RED    ; Switch Sprite 0 to explosion red layer
  ld (sprite0_pat), a
  ld a, RED                       ; Set Sprite 0 color to RED
  ld (sprite0_color), a
  ld a, SPRITE_PLAYER_EXPLOSION_YELLOW ; Switch Sprite 1 to explosion yellow layer
  ld (sprite1_pat), a
  ld a, YELLOW                    ; Set Sprite 1 color to YELLOW
  ld (sprite1_color), a
  call player_explosion_fx        ; Trigger non-blocking explosion SFX (via update_fx)
  jr .stage1_loop                 ; Keep running Stage 1 during death delay

.stage1_player_dead:
  ld hl, player_death_timer       ; Point to post-death frame counter
  dec (hl)                        ; Count down 1 frame
  jr nz, .stage1_loop             ; Keep waiting until all 120 frames elapse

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


; ==============================================================================
; Routine:      update_stage1_cannon
; Description:  Chooses cannon1 (left) when player X < STAGE1_CANNON_X (120) or
;               cannon0 (right) when player X >= STAGE1_CANNON_X. Sets
;               stage1_cannon_dirty only when the facing changes so VBlank
;               redraws the 2x2 Name Table tiles via print_text.
; Destroys:     A, B
; ==============================================================================
update_stage1_cannon:
  ld a, (sprite0_x)               ; Load player screen X coordinate
  cp STAGE1_CANNON_X              ; Is player X < cannon X (120)?
  ld b, CANNON_DIR_RIGHT          ; Default: player X >= cannon X -> cannon0 (right)
  jr nc, .update_cannon_compare   ; X >= 120 -> keep right
  ld b, CANNON_DIR_LEFT           ; X < 120 -> cannon1 (left)
.update_cannon_compare:
  ld a, (stage1_cannon_dir)       ; Compare with current cannon direction
  cp b                            ; Unchanged?
  ret z                           ; Yes -> no VRAM update needed
  ld a, b                         ; Store new direction
  ld (stage1_cannon_dir), a       ; Save active cannon direction
  ld a, 1                         ; Mark dirty for next VBlank redraw
  ld (stage1_cannon_dirty), a     ; Queue draw_stage1_cannon
  ret                             ; Return to stage1 loop


; ==============================================================================
; Routine:      draw_stage1_cannon
; Description:  Swaps the 2x2 cannon tiles in VRAM_PNT (rows 17-18, cols 15-16)
;               using print_text from text.asm. Call during VBlank only.
; Destroys:     A, DE, HL
; ==============================================================================
draw_stage1_cannon:
  xor a                           ; A = 0
  ld (stage1_cannon_dirty), a     ; Clear dirty flag

  ld a, (stage1_cannon_dir)       ; 0 = right (cannon0), 1 = left (cannon1)
  or a                            ; Facing right?
  ld hl, stage1_cannon0_tiles     ; Default: cannon0 (right) tile strings
  jr z, .draw_stage1_cannon_write ; Yes -> draw cannon0
  ld hl, stage1_cannon1_tiles     ; No -> draw cannon1 (left) tile strings

.draw_stage1_cannon_write:
  di                              ; Protect VDP address latch during VBlank
  ld de, STAGE1_CANNON_VRAM1      ; Top row of 2x2 cannon (row 17, col 15)
  call print_text                 ; Write 2 top tiles (HL now points at 0)
  inc hl                          ; Advance HL to bottom-row 2-tile string
  ld de, STAGE1_CANNON_VRAM2      ; Bottom row of 2x2 cannon (row 18, col 15)
  call print_text                 ; Write 2 bottom tiles
  ei                              ; Re-enable interrupts
  ret                             ; Return to stage1 render phase


; Zero-terminated Bank 2 tile-ID pairs for print_text (pinned in screenmaps.txt)
stage1_cannon0_tiles:
  defb $04, $05, 0                ; cannon0_up_left, cannon0_up_right
  defb $06, $07, 0                ; cannon0_down_left, cannon0_down_right

stage1_cannon1_tiles:
  defb $08, $09, 0                ; cannon1_up_left, cannon1_up_right
  defb $0A, $0B, 0                ; cannon1_down_left, cannon1_down_right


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
