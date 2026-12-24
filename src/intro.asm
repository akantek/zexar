; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Intro Player Configuration ---
INTRO_NUM_SPRITES:          equ 2   ; Player armor + trim layers
INTRO_PLAYER_START_X:       equ 0   ; Intro robot starts at left edge (EC = 0)
INTRO_PLAYER_START_Y:       equ 145 ; Screen Y (16x16 sprite spans rows 145..160)
INTRO_WRAP_EC_START_X:      equ 16  ; SAT X = 16 with EC = 1 -> screen X = -16
INTRO_WRAP_EC_END_X:        equ 32  ; SAT X = 32 with EC = 1 -> screen X = 0
INTRO_TRANSFORM_TO_SHIP_X:  equ 40  ; Screen X where robot transforms to spaceship
INTRO_TRANSFORM_TO_ROBOT_X: equ 180 ; Screen X where spaceship transforms to robot

; --- Blinking Prompt Configuration ("_ PUSH FIRE TO START _") ---
ASCII_SPACE:                equ 32  ; Tile ID for space glyph
ASCII_A:                    equ 65  ; Tile ID for letter A
ASCII_UNDERSCORE:           equ 95  ; Tile ID for underscore glyph
PUSH_FIRE_ROW:              equ 15  ; Screen tile row (must stay in Bank 1: 8..15)
PUSH_FIRE_COL:              equ 5   ; Screen tile column
PUSH_FIRE_VRAM:             equ VRAM_PNT + PUSH_FIRE_ROW * SCREEN_COLS + PUSH_FIRE_COL
PUSH_FIRE_BLINK_SLOW:       equ 90  ; Idle blink interval in frames (~1.5s at 60 Hz)
PUSH_FIRE_BLINK_FAST:       equ 10  ; Fast blink interval after Space (~0.17s at 60 Hz)
INTRO_START_DELAY_FRAMES:   equ 120 ; Fast-blink duration after Space (~2s at 60 Hz)
PUSH_FIRE_EMPTY_TILE:       equ 0   ; Bank 1 '.' (empty) is the first mapped tile


; ==============================================================================
; Routine:      intro
; Description:  Draws the compiled intro_screen map (per-bank tile patterns,
;               8-row colors, and 32x24 Name Table), uploads the Bank 1 prompt
;               font, initializes the intro sprites, and runs the VBlank-synced
;               intro loop.
; ==============================================================================
intro:
  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call DISSCR                     ; BIOS ($0041): Disable display (enables EI)
  di                              ; Re-disable interrupts before VDP port access

  ; --- 2. Load & Draw Intro Screen Map ---
  ld hl, intro_screen             ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT

  ; --- 3. Load Bank 1 Prompt Font & Draw Initial "_ PUSH FIRE TO START _" ---
  call load_push_fire_font        ; Load A-Z, space, and '_' into Bank 1
  ld a, 1                         ; A = 1 (visible)
  ld (push_fire_visible), a       ; Prompt starts visible on first frame
  call draw_push_fire             ; Draw prompt now (clears dirty flag, ends with EI)
  di                              ; Re-disable interrupts for SAT initialization

  ; --- 4. Initialize Hardware Sprites for Intro ---
  ld hl, intro_sprites_attributes_data ; Intro sprite table (starts at X = 0)
  ld a, INTRO_NUM_SPRITES         ; Number of active intro sprites
  call init_sprite_attributes     ; Populate shadow_sat and upload to VRAM_SAT

  ; --- 5. Reset Intro State & Turn Display On ---
  xor a                           ; A = 0
  ld (vsync_flag), a              ; Clear any stale VBlank flag before loop
  ld (push_fire_timer), a         ; Start 90-frame visible phase from frame 0
  ld (player_anim_frame), a       ; Start robot walk cycle on frame 0 (ZEXAR1)
  ld (player_state), a            ; Start in PLAYER_STATE_ROBOT (0)
  ld (player_transform_timer), a  ; Clear transformation frame timer
  ld (intro_exit_timer), a        ; Not exiting intro yet (0 = idle)
  ld a, PUSH_FIRE_BLINK_SLOW      ; Start at slow idle blink speed (90 frames)
  ld (push_fire_blink_rate), a    ; Store active blink interval in RAM
  ld a, $FF                       ; $FF = all keys released (active-low keypad)
  ld (prev_keys), a               ; Initialize previous key state for edge detection
  call ENASCR                     ; BIOS ($0044): Turn display on (enables EI)
  ei                              ; Ensure interrupts are enabled for wait_vsync

.intro_loop:
  call wait_vsync                 ; Spin until next VBlank interrupt fires
.intro_vblank_trace_start:
  ; ==========================================================================
  ; Phase: Render (VBlank-Only VRAM Updates)
  ; ==========================================================================
  ld a, INTRO_NUM_SPRITES         ; Number of active sprites to upload
  call load_sprite_attributes     ; Copy active shadow_sat entries to VRAM_SAT

  ld a, (push_fire_dirty)         ; Did the prompt blink state change?
  or a                            ; Test dirty flag
  call nz, draw_push_fire         ; Yes -> show or hide the prompt

.intro_vblank_trace_end:
  ; ==========================================================================
  ; Phase: Input & Update
  ; ==========================================================================
  call intro_player               ; Advance attract-mode robot/spaceship across screen
  call check_intro_start          ; Handle Space press + 2s countdown (Z = leave intro)
  jr z, .intro_exit               ; Countdown finished -> switch state and return
  call update_push_fire_blink     ; Tick active blink timer (90 or 10 frames)
  jr .intro_loop                  ; Loop on intro screen

.intro_exit:
  ld a, STATE_GAME_OVER           ; Next state after intro (later: STATE_STAGE1)
  ld (game_state), a              ; Store next state for main_loop dispatcher
  ret                             ; Return cleanly to main_loop


; ==============================================================================
; Routine:      load_push_fire_font
; Description:  Uploads font glyphs A-Z, space, and underscore ('_') into Bank 1
;               (screen rows 8-15) at their ASCII tile IDs (32, 65-90, 95), so
;               push_fire_text can be written straight to the Name Table.
;               Bank 1 screenmap tiles use low IDs (0..13), so these slots are
;               free.
;
; [!] WARNING:  Call with display disabled and interrupts disabled (DI).
;
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_push_fire_font:
  ; --- 1. Patterns: A-Z (Contiguous in fonts.asm), Space, and Underscore ---
  ld hl, _font_A_pattern          ; Source: first letter glyph in ROM
  ld de, VRAM_PGT_BANK1 + ASCII_A * 8 ; Destination: Bank 1 PGT slot 65
  ld bc, 26 * 8                   ; 26 letters * 8 bytes
  call write_vram_large           ; Copy A-Z patterns

  ld hl, _font_space_pattern      ; Source: space glyph in ROM
  ld de, VRAM_PGT_BANK1 + ASCII_SPACE * 8 ; Destination: Bank 1 PGT slot 32
  ld bc, 8                        ; 1 glyph * 8 bytes
  call write_vram_large           ; Copy space pattern

  ld hl, _font___pattern          ; Source: underscore glyph in ROM ('-- _')
  ld de, VRAM_PGT_BANK1 + ASCII_UNDERSCORE * 8 ; Destination: Bank 1 PGT slot 95
  ld bc, 8                        ; 1 glyph * 8 bytes
  call write_vram_large           ; Copy underscore pattern

  ; --- 2. Colors: Same 8-Row Gradient for Every Glyph ---
  ld de, VRAM_CT_BANK1 + ASCII_A * 8 ; Destination: Bank 1 CT slot 65
  ld b, 26                        ; 26 letters
  call .load_push_fire_font_colors ; Write colors for A-Z

  ld de, VRAM_CT_BANK1 + ASCII_UNDERSCORE * 8 ; Destination: Bank 1 CT slot 95
  ld b, 1                         ; 1 glyph
  call .load_push_fire_font_colors ; Write colors for underscore

  ld de, VRAM_CT_BANK1 + ASCII_SPACE * 8 ; Destination: Bank 1 CT slot 32
  ld b, 1                         ; 1 glyph
  call .load_push_fire_font_colors ; Write colors for space
  ret                             ; Return to caller

; Internal helper: writes push_fire_color to B consecutive glyphs at VRAM DE.
.load_push_fire_font_colors:
  ld a, e                         ; Low byte of VRAM address
  out (VDP_CONTROL_PORT), a       ; Send low address byte
  ld a, d                         ; High byte of VRAM address
  and $3F                         ; Mask to 14-bit VRAM address
  or $40                          ; Set VRAM write mode
  out (VDP_CONTROL_PORT), a       ; Latch VRAM write address
.load_push_fire_font_glyph:
  push bc                         ; Save remaining glyph count
  ld hl, push_fire_color          ; Source: 8-byte color gradient
  ld b, 8                         ; 8 color rows per glyph
  ld c, VDP_DATA_PORT             ; VDP data port for OTIR
  otir                            ; Write 8 color bytes
  pop bc                          ; Restore glyph count
  djnz .load_push_fire_font_glyph ; Repeat for each glyph
  ret                             ; Return to caller


; ==============================================================================
; Routine:      check_intro_start
; Description:  Scans the keypad for Space (fire). On the first press, switches
;               push_fire_blink_rate from PUSH_FIRE_BLINK_SLOW (90) to
;               PUSH_FIRE_BLINK_FAST (10) and starts the 2-second countdown in
;               intro_exit_timer (120 frames). While counting down, decrements
;               intro_exit_timer each frame.
; Outputs:      Z flag set (Z) when countdown finishes (caller exits to main_loop);
;               NZ while staying on the intro screen.
; Destroys:     A, BC
; ==============================================================================
check_intro_start:
  ld a, (intro_exit_timer)        ; Check if exit countdown is already running
  or a                            ; Non-zero -> Space was already pressed
  jr nz, .check_intro_start_tick  ; Yes -> tick countdown toward 0

  call scan_keypad                ; Read keypad into A (0 = pressed, 1 = released)
  bit KEY_SPACE_BIT, a            ; Is Space pressed (Z = pressed)?
  ret nz                          ; Not pressed -> return NZ (stay on intro)

  ld a, PUSH_FIRE_BLINK_FAST      ; Switch to fast blink (10 frames)
  ld (push_fire_blink_rate), a    ; Save new blink rate in RAM
  dec a                           ; A = 9 -> update_push_fire_blink hits 10 this frame
  ld (push_fire_timer), a         ; Triggers immediate toggle + exact 10-frame cadence
  ld a, INTRO_START_DELAY_FRAMES  ; Start 2-second (120-frame) exit countdown
  ld (intro_exit_timer), a        ; Save countdown in RAM
  or a                            ; Ensure NZ (120 != 0 -> stay on intro while blinking)
  ret                             ; Return NZ to intro loop

.check_intro_start_tick:
  dec a                           ; Decrement remaining exit frames (sets Z at 0)
  ld (intro_exit_timer), a        ; Store updated countdown in RAM
  ret                             ; Return Z if countdown reached 0, else NZ


; ==============================================================================
; Routine:      update_push_fire_blink
; Description:  Advances push_fire_timer by 1 frame. When it reaches
;               push_fire_blink_rate (90 idle, 20 after Space), flips
;               push_fire_visible and sets push_fire_dirty for the next VBlank.
; Destroys:     A, B, HL
; ==============================================================================
update_push_fire_blink:
  ld a, (push_fire_blink_rate)    ; Load active blink period (90 or 20 frames)
  ld b, a                         ; Save period in B for compare
  ld hl, push_fire_timer          ; Point HL to blink timer in RAM
  inc (hl)                        ; push_fire_timer++
  ld a, (hl)                      ; Load updated timer into A
  cp b                            ; Reached active blink interval (>= B)?
  ret c                           ; Still < B -> keep current state

  ld (hl), 0                      ; Reset blink timer
  ld a, (push_fire_visible)       ; Load current visibility (0 or 1)
  xor 1                           ; Flip shown <-> hidden
  ld (push_fire_visible), a       ; Store new visibility
  ld a, 1                         ; A = 1
  ld (push_fire_dirty), a         ; Request redraw during next VBlank
  ret                             ; Return to intro loop


; ==============================================================================
; Routine:      draw_push_fire
; Description:  Shows or hides "_ PUSH FIRE TO START _" at row 15, column 5
;               based on push_fire_visible, and clears push_fire_dirty.
;               Call during VBlank (or while display is disabled) only.
; Destroys:     A, BC, HL
; ==============================================================================
draw_push_fire:
  xor a                           ; A = 0
  ld (push_fire_dirty), a         ; Clear dirty flag

  di                              ; Protect VDP address latch
  ld a, PUSH_FIRE_VRAM & $FF      ; Low byte of Name Table address
  out (VDP_CONTROL_PORT), a       ; Send low address byte
  ld a, $40 | ((PUSH_FIRE_VRAM >> 8) & $3F) ; High byte + write flag
  out (VDP_CONTROL_PORT), a       ; Latch VRAM write address

  ld b, PUSH_FIRE_LEN             ; Number of characters to write
  ld a, (push_fire_visible)       ; Load visibility flag
  or a                            ; Hidden?
  jr z, .draw_push_fire_hide      ; Yes -> write empty tiles

  ld hl, push_fire_text           ; Source: ASCII string (ASCII = tile ID)
  ld c, VDP_DATA_PORT             ; VDP data port for OTIR
  otir                            ; Write text tiles to Name Table
  ei                              ; Re-enable interrupts
  ret                             ; Return to caller

.draw_push_fire_hide:
  ld a, PUSH_FIRE_EMPTY_TILE      ; Bank 1 empty tile ID ('.' in screenmaps.txt)
.draw_push_fire_hide_loop:
  out (VDP_DATA_PORT), a          ; Write empty tile
  djnz .draw_push_fire_hide_loop  ; Repeat for every character
  ei                              ; Re-enable interrupts
  ret                             ; Return to caller


; ==============================================================================
; Routine:      intro_player
; Description:  Intro attract mode: starts at screen X = 0 as a walking robot
;               with no keypad input or collision checks. At X = 40 it
;               transforms into the spaceship (8+8 frames) and flies right at
;               2 px/frame; at X = 180 it transforms back into the robot (4+4
;               frames) and walks off the right edge, wrapping smoothly to
;               screen X = -16 via the Early Clock bit to repeat forever.
;
; Negative X on MSX1 (Early Clock bit):
;   Bit 7 of the SAT color byte (EC) shifts that sprite 32 pixels left, so
;   screen_x = SAT_X - 32 * EC.
;     Screen X     EC   SAT X   On screen
;     -16..-1      1    16..31  hidden -> sliding in from the left edge
;       0..255     0     0..255 visible -> sliding out past the right edge
;
; Inputs:       None
; Outputs:      Updates player_state/timers and sprite0/sprite1 in shadow_sat
; Destroys:     A, B, DE, HL
; ==============================================================================
intro_player:
  ; --- 1. Update Form, Transformation Triggers (X=40, X=180), & Walk Anim ---
  ld a, (player_state)            ; Load current player state (0..3)
  cp PLAYER_STATE_ROBOT           ; Walking as robot?
  jr z, .intro_player_state_robot ; Yes -> check X = 40 trigger or step walk anim
  cp PLAYER_STATE_SPACESHIP       ; Flying as spaceship?
  jr z, .intro_player_state_ship  ; Yes -> check X >= 180 trigger
  call tick_player_transform      ; Mid-transform -> advance active frame timer
  jr .intro_player_move           ; Proceed to advance screen X

.intro_player_state_robot:
  ld a, (sprite0_color)           ; Check if EC is active (negative screen X)
  bit SPRITE_EC_BIT, a            ; EC = 1 -> cannot be at screen X = 40
  jr nz, .intro_player_walk       ; Skip trigger while sliding in from -16..-1
  ld a, (sprite0_x)               ; Load current screen X (EC = 0)
  cp INTRO_TRANSFORM_TO_SHIP_X    ; Reached X = 40?
  jr nz, .intro_player_walk       ; Not yet -> keep walking
  call start_player_to_ship       ; Begin 8+8 frame robot -> spaceship transform
  jr .intro_player_move           ; Proceed to advance screen X

.intro_player_walk:
  ld hl, player_right_anim_table  ; Point to right-facing 6-step ping-pong table
  call step_player_walk_anim      ; Advance 8-frame counter & update patterns
  jr .intro_player_move           ; Proceed to advance screen X

.intro_player_state_ship:
  ld a, (sprite0_color)           ; Check if EC is active (negative screen X)
  bit SPRITE_EC_BIT, a            ; EC = 1 -> cannot be at screen X >= 180
  jr nz, .intro_player_move       ; Skip trigger while sliding in
  ld a, (sprite0_x)               ; Load current screen X (EC = 0)
  cp INTRO_TRANSFORM_TO_ROBOT_X   ; Reached X >= 180?
  call nc, start_player_to_robot  ; Yes -> begin 4+4 frame ship -> robot transform

.intro_player_move:
  ; --- 2. Advance Screen X (+1 px robot/transforming, +2 px spaceship) ---
  call get_player_speed           ; B = 1 (robot/transforming) or 2 (spaceship)
.intro_player_move_loop:
  call .intro_player_step_right   ; Move +1 pixel right with smooth -16 EC wrap
  djnz .intro_player_move_loop    ; Repeat for remaining pixels this frame
  ret                             ; Return to intro loop

; Internal helper: advances both stacked sprites +1 pixel right using Early Clock.
; Destroys: A (preserves B)
.intro_player_step_right:
  ld a, (sprite0_color)           ; Read color + EC byte of armor sprite
  bit SPRITE_EC_BIT, a            ; Is Early Clock active (screen X in -16..-1)?
  jr nz, .intro_player_ec_on      ; Yes -> advance within EC=1 range (16..31)

  ; EC = 0: advance SAT X (0..255); wrap 255 -> 0 enters EC = 1 at SAT X = 16
  ld a, (sprite0_x)               ; Load current SAT X (0..255)
  inc a                           ; Step +1 pixel right (255 -> 0 sets Z)
  jr nz, .intro_player_set_x      ; Still on screen -> store updated X

  ld a, (sprite0_color)           ; Wrapped off right edge -> enable EC on armor
  or SPRITE_EC_MASK               ; Set EC bit (bit 7 = -32 px offset)
  ld (sprite0_color), a           ; Store updated armor color + EC
  ld a, (sprite1_color)           ; Enable EC on trim sprite too
  or SPRITE_EC_MASK               ; Set EC bit
  ld (sprite1_color), a           ; Store updated trim color + EC
  ld a, INTRO_WRAP_EC_START_X     ; SAT X = 16 with EC = 1 -> screen X = -16
  jr .intro_player_set_x          ; Store wrapped X for both sprites

.intro_player_ec_on:
  ; EC = 1: advance SAT X (16..31); reaching 32 switches to EC = 0 at SAT X = 0
  ld a, (sprite0_x)               ; Load current SAT X (16..31)
  inc a                           ; Step +1 pixel right
  cp INTRO_WRAP_EC_END_X          ; Reached SAT X = 32 (screen X = 0)?
  jr nz, .intro_player_set_x      ; Still sliding in -> store updated X

  ld a, (sprite0_color)           ; Reached X = 0 -> clear EC on armor sprite
  and SPRITE_COLOR_MASK           ; Clear EC bit while preserving color nibble
  ld (sprite0_color), a           ; Store updated armor color
  ld a, (sprite1_color)           ; Clear EC on trim sprite too
  and SPRITE_COLOR_MASK           ; Clear EC bit while preserving color nibble
  ld (sprite1_color), a           ; Store updated trim color
  xor a                           ; A = 0 (SAT X = 0 with EC = 0 -> screen X = 0)

.intro_player_set_x:
  ld (sprite0_x), a               ; Update armor sprite X in shadow_sat
  ld (sprite1_x), a               ; Update trim sprite X in shadow_sat
  ret                             ; Return to move loop


; ==============================================================================
; Intro Data Tables
; ==============================================================================
push_fire_text:
  defb "_ PUSH FIRE TO START _"
push_fire_text_end:

; [!] Must stay BELOW push_fire_text_end: Pasmo is two-pass, so an equ that is
;     used before it is defined must only depend on symbols defined above it,
;     or the instruction gets the stale pass-1 value (0).
PUSH_FIRE_LEN: equ push_fire_text_end - push_fire_text

push_fire_color:                  ; Gray/white gradient on black (matches font_color)
  defb (GRAY << 4) | BLACK, (GRAY << 4) | BLACK
  defb (WHITE << 4) | BLACK, (WHITE << 4) | BLACK
  defb (WHITE << 4) | BLACK, (WHITE << 4) | BLACK
  defb (GRAY << 4) | BLACK, (GRAY << 4) | BLACK

; Initial Intro Sprite Attributes (SAT Y, X, Pattern Index, Color)
intro_sprites_attributes_data:
  defb INTRO_PLAYER_START_Y - SPRITE_Y_BIAS, INTRO_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_ARMOR, GRAY      ; Sprite 0: armor
  defb INTRO_PLAYER_START_Y - SPRITE_Y_BIAS, INTRO_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_TRIM,  DARK_BLUE ; Sprite 1: trim
