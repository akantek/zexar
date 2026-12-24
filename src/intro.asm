; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Intro Player & Parallax Starfield Configuration ---
INTRO_NUM_SPRITES:          equ 8   ; 2 player layers + 6 parallax star sprites
INTRO_PLAYER_START_X:       equ 0   ; Intro robot starts at left edge (EC = 0)
INTRO_PLAYER_START_Y:       equ 145 ; Screen Y (16x16 sprite spans rows 145..160)
INTRO_WRAP_EC_START_X:      equ 16  ; SAT X = 16 with EC = 1 -> screen X = -16
INTRO_WRAP_EC_END_X:        equ 32  ; SAT X = 32 with EC = 1 -> screen X = 0
INTRO_TRANSFORM_TO_SHIP_X:  equ 40  ; Screen X where robot transforms to spaceship
INTRO_TRANSFORM_TO_ROBOT_X: equ 180 ; Screen X where spaceship transforms to robot
INTRO_STAR_NEAR_SPEED:      equ 2   ; Near star drift left (2 px/frame)
INTRO_STAR_MID_SPEED:       equ 1   ; Mid star drift left (1 px/frame)

; --- ZEXAR Title Shimmer Configuration (Idea 2: Diagonal Glint Across 9 Bands) ---
TITLE_LETTER_FIRST_ID:      equ 4   ; Tile IDs 4..10 = 7 ZEXAR letter shapes (Banks 0 & 1)
TITLE_LETTER_COUNT:         equ 7   ; '#', ']', '[', '}', '{', '<', '>'
TITLE_FIRST_ROW:            equ 6   ; First screen row of ZEXAR letters (rows 6..10)
TITLE_NUM_ROWS:             equ 5   ; ZEXAR letter height in tile rows
TITLE_FIRST_COL:            equ 1   ; First screen column of ZEXAR letters (cols 1..30)
TITLE_NUM_COLS:             equ 30  ; ZEXAR letter width in tile columns
SHIMMER_BASE_TILE:          equ 64  ; First shimmer clone tile ID (64..126 in Banks 0 & 1)
SHIMMER_NUM_BANDS:          equ 9   ; 9 diagonal shimmer bands (0..8)
SHIMMER_STEP_FRAMES:        equ 3   ; Advance shimmer band every 3 frames (~0.6s sweep)
SHIMMER_SWEEP_END:          equ 12  ; Steps 0..11 sweep across bands 0..8
SHIMMER_CYCLE_LEN:          equ 48  ; Total steps per cycle (~2.4s between sweeps)

; --- Blinking Prompt Configuration ("_ PUSH FIRE TO START _") ---
ASCII_SPACE:                equ 32  ; Tile ID for space glyph
ASCII_A:                    equ 65  ; Tile ID for letter A
ASCII_UNDERSCORE:           equ 95  ; Tile ID for underscore glyph
PUSH_FIRE_ROW:              equ 16  ; Screen tile row (must stay in Bank 2: 16..23)
PUSH_FIRE_COL:              equ 5   ; Screen tile column
PUSH_FIRE_VRAM:             equ VRAM_PNT + PUSH_FIRE_ROW * SCREEN_COLS + PUSH_FIRE_COL
PUSH_FIRE_BLINK_SLOW:       equ 90  ; Idle blink interval in frames (~1.5s at 60 Hz)
PUSH_FIRE_BLINK_FAST:       equ 10  ; Fast blink interval after Space (~0.17s at 60 Hz)
INTRO_START_DELAY_FRAMES:   equ 120 ; Fast-blink duration after Space (~2s at 60 Hz)
PUSH_FIRE_EMPTY_TILE:       equ 0   ; Bank 2 '.' (empty) is the first mapped tile


; ==============================================================================
; Routine:      intro
; Description:  Draws the compiled intro_screen map (per-bank tile patterns,
;               8-row colors, and 32x24 Name Table), uploads the Bank 2 prompt
;               font, initializes the intro sprites, and runs the VBlank-synced
;               intro loop.
; ==============================================================================
intro:
  ; --- 1. Blank Display & Disable Interrupts for Fast VRAM Writes ---
  call DISSCR                     ; BIOS ($0041): Disable display (enables EI)
  di                              ; Re-disable interrupts before VDP port access

  ; --- 2. Load & Draw Intro Screen Map + Set Up Diagonal Shimmer Bands ---
  ld hl, intro_screen             ; Address of compiled screenmap descriptor
  call draw_screen_map            ; Load Bank 0-2 patterns, colors, and VRAM_PNT
  call init_title_shimmer         ; Clone ZEXAR tiles into 9 diagonal bands (64..126)

  ; --- 3. Load Bank 2 Prompt Font & Draw Initial "_ PUSH FIRE TO START _" ---
  call load_push_fire_font        ; Load A-Z, space, and '_' into Bank 2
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
  ld (title_shimmer_timer), a     ; Reset title shimmer frame divider
  ld (title_shimmer_dirty), a     ; No shimmer VBlank write pending yet
  ld a, SHIMMER_SWEEP_END         ; Brief pause before first shimmer sweeps across ZEXAR
  ld (title_shimmer_pos), a       ; Start in pause phase (sweeps after ~1.8s)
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

  ld a, (title_shimmer_dirty)     ; Does ZEXAR title shimmer need a Color Table update?
  or a                            ; Bit 0 = Bank 0, Bit 1 = Bank 1
  call nz, draw_title_shimmer     ; Yes -> update one bank during VBlank

.intro_vblank_trace_end:
  ; ==========================================================================
  ; Phase: Input & Update
  ; ==========================================================================
  call intro_player               ; Advance attract-mode robot/spaceship across screen
  call update_intro_stars         ; Scroll 6 parallax background star sprites left
  call update_title_shimmer       ; Tick diagonal metallic glint across ZEXAR letters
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
; Description:  Uploads font glyphs A-Z, space, and underscore ('_') into Bank 2
;               (screen rows 16-23) at their ASCII tile IDs (32, 65-90, 95), so
;               push_fire_text can be written straight to the Name Table.
;               Bank 2 screenmap tiles use low IDs (0..11), so these slots are
;               free.
;
; [!] WARNING:  Call with display disabled and interrupts disabled (DI).
;
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_push_fire_font:
  ; --- 1. Patterns: A-Z (Contiguous in fonts.asm), Space, and Underscore ---
  ld hl, _font_A_pattern          ; Source: first letter glyph in ROM
  ld de, VRAM_PGT_BANK2 + ASCII_A * 8 ; Destination: Bank 2 PGT slot 65
  ld bc, 26 * 8                   ; 26 letters * 8 bytes
  call write_vram_large           ; Copy A-Z patterns

  ld hl, _font_space_pattern      ; Source: space glyph in ROM
  ld de, VRAM_PGT_BANK2 + ASCII_SPACE * 8 ; Destination: Bank 2 PGT slot 32
  ld bc, 8                        ; 1 glyph * 8 bytes
  call write_vram_large           ; Copy space pattern

  ld hl, _font___pattern          ; Source: underscore glyph in ROM ('-- _')
  ld de, VRAM_PGT_BANK2 + ASCII_UNDERSCORE * 8 ; Destination: Bank 2 PGT slot 95
  ld bc, 8                        ; 1 glyph * 8 bytes
  call write_vram_large           ; Copy underscore pattern

  ; --- 2. Colors: Same 8-Row Gradient for Every Glyph ---
  ld de, VRAM_CT_BANK2 + ASCII_A * 8 ; Destination: Bank 2 CT slot 65
  ld b, 26                        ; 26 letters
  call .load_push_fire_font_colors ; Write colors for A-Z

  ld de, VRAM_CT_BANK2 + ASCII_UNDERSCORE * 8 ; Destination: Bank 2 CT slot 95
  ld b, 1                         ; 1 glyph
  call .load_push_fire_font_colors ; Write colors for underscore

  ld de, VRAM_CT_BANK2 + ASCII_SPACE * 8 ; Destination: Bank 2 CT slot 32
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
; Description:  Shows or hides "_ PUSH FIRE TO START _" at row 16, column 5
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
  ld a, PUSH_FIRE_EMPTY_TILE      ; Bank 2 empty tile ID ('.' in screenmaps.txt)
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
; Routine:      update_intro_stars
; Description:  Drifts the 6 intro parallax star sprites (slots 2-7) left across
;               the screen: slots 2, 4, 6 (near) move at 2 px/frame; slots
;               3, 5, 7 (mid) move at 1 px/frame. Each star sits on its own
;               vertical band so no scanline exceeds 2 sprites (TMS9918A max 4).
; Destroys:     A
; ==============================================================================
update_intro_stars:
  ; --- Near Stars (2 px/frame left: slots 2, 4, 6) ---
  ld a, (sprite2_x)               ; Star 0 X
  sub INTRO_STAR_NEAR_SPEED       ; Drift 2 px left (wraps 0 -> 254)
  ld (sprite2_x), a               ; Store updated X in shadow_sat

  ld a, (sprite4_x)               ; Star 2 X
  sub INTRO_STAR_NEAR_SPEED       ; Drift 2 px left
  ld (sprite4_x), a               ; Store updated X in shadow_sat

  ld a, (sprite6_x)               ; Star 4 X
  sub INTRO_STAR_NEAR_SPEED       ; Drift 2 px left
  ld (sprite6_x), a               ; Store updated X in shadow_sat

  ; --- Mid Stars (1 px/frame left: slots 3, 5, 7) ---
  ld a, (sprite3_x)               ; Star 1 X
  sub INTRO_STAR_MID_SPEED        ; Drift 1 px left (wraps 0 -> 255)
  ld (sprite3_x), a               ; Store updated X in shadow_sat

  ld a, (sprite5_x)               ; Star 3 X
  sub INTRO_STAR_MID_SPEED        ; Drift 1 px left
  ld (sprite5_x), a               ; Store updated X in shadow_sat

  ld a, (sprite7_x)               ; Star 5 X
  sub INTRO_STAR_MID_SPEED        ; Drift 1 px left
  ld (sprite7_x), a               ; Store updated X in shadow_sat
  ret                             ; Return to intro loop


; ==============================================================================
; Routine:      init_title_shimmer
; Description:  Sets up 9 diagonal color bands across the ZEXAR title (rows
;               6..10, cols 1..30) by cloning the 7 ZEXAR letter patterns into
;               free tile IDs 64..126 in Bank 0 and Bank 1, initializing their
;               Color Tables to the cool LIGHT_BLUE/GRAY base stripes, and
;               remapping letter cells in VRAM_PNT to their diagonal band IDs.
;
; [!] WARNING:  Call while display is disabled (DISSCR) and interrupts are
;               disabled (DI).
;
; Destroys:     A, BC, DE, HL
; ==============================================================================
init_title_shimmer:
  ; --- 1. Upload 9 Copies of the 7 ZEXAR Patterns to Bank 0 & Bank 1 PGT ---
  ld de, VRAM_PGT_BANK0 + SHIMMER_BASE_TILE * 8 ; Bank 0 clone patterns ($0200)
  call .init_shimmer_bank_pgt     ; Copy 9 x 7 patterns to Bank 0
  ld de, VRAM_PGT_BANK1 + SHIMMER_BASE_TILE * 8 ; Bank 1 clone patterns ($0A00)
  call .init_shimmer_bank_pgt     ; Copy 9 x 7 patterns to Bank 1

  ; --- 2. Initialize Bank 0 & Bank 1 Clone Color Tables to Base Stripes ---
  ld de, VRAM_CT_BANK0 + SHIMMER_BASE_TILE * 8  ; Bank 0 clone colors ($2200)
  call .init_shimmer_bank_ct      ; Fill 63 tiles with LIGHT_BLUE/GRAY stripes
  ld de, VRAM_CT_BANK1 + SHIMMER_BASE_TILE * 8  ; Bank 1 clone colors ($2A00)
  call .init_shimmer_bank_ct      ; Fill 63 tiles with LIGHT_BLUE/GRAY stripes

  ; --- 3. Remap ZEXAR Letter Cells (Rows 6..10, Cols 1..30) in VRAM_PNT ---
  ld hl, VRAM_PNT + TITLE_FIRST_ROW * SCREEN_COLS + TITLE_FIRST_COL
  ld b, 0                         ; B = row offset r (0..4)

.init_shimmer_row_loop:
  ld c, 0                         ; C = col offset c (0..29)

.init_shimmer_col_loop:
  ; Read existing Name Table tile ID at VRAM address HL
  ld a, l                         ; Low byte of VRAM_PNT address
  out (VDP_CONTROL_PORT), a       ; Send low address byte
  ld a, h                         ; High byte of VRAM_PNT address
  and $3F                         ; Bit 6 = 0 -> VDP VRAM read mode
  out (VDP_CONTROL_PORT), a       ; Latch VRAM read address
  nop                             ; Wait for VDP read prefetch (~29 T-states)
  nop                             ;   (safe on MSX1 while display is blanked)
  in a, (VDP_DATA_PORT)           ; A = current tile ID at (row, col)

  ; Remap only ZEXAR letter tile IDs (4..10); leave background/border alone
  sub TITLE_LETTER_FIRST_ID       ; Shape index = tile_id - 4
  jr c, .init_shimmer_next_col    ; < 4 -> empty, stars, or plain cyan background
  cp TITLE_LETTER_COUNT           ; >= 7?
  jr nc, .init_shimmer_next_col   ; Yes -> border tile, leave untouched

  ; Compute diagonal band = (col_offset + row_offset) / 4 (0..8)
  ld e, a                         ; Save shape index (0..6) in E
  ld a, c                         ; A = col offset (0..29)
  add a, b                        ; A = col + row (0..33 -> 45-degree diagonal)
  srl a                           ; / 2
  srl a                           ; / 4 -> band (0..8)
  ld d, a                         ; Save band in D
  add a, a                        ; 2 * band
  add a, a                        ; 4 * band
  add a, a                        ; 8 * band
  sub d                           ; 7 * band (0..56)
  add a, SHIMMER_BASE_TILE        ; 64 + 7 * band
  add a, e                        ; new_id = 64 + 7 * band + shape_idx (64..126)
  ld d, a                         ; Save new tile ID in D

  ; Write remapped tile ID back to VRAM_PNT address HL
  ld a, l                         ; Low byte of VRAM_PNT address
  out (VDP_CONTROL_PORT), a       ; Send low address byte
  ld a, h                         ; High byte of VRAM_PNT address
  and $3F                         ; Mask to 14-bit VRAM range
  or $40                          ; Bit 6 = 1 -> VDP VRAM write mode
  out (VDP_CONTROL_PORT), a       ; Latch VRAM write address
  ld a, d                         ; Restore remapped tile ID
  out (VDP_DATA_PORT), a          ; Write remapped tile ID to VRAM_PNT

.init_shimmer_next_col:
  inc hl                          ; Advance to next column in VRAM_PNT
  inc c                           ; c++
  ld a, c                         ; Check if all 30 columns done
  cp TITLE_NUM_COLS               ; c == 30?
  jr nz, .init_shimmer_col_loop   ; Repeat for remaining columns in row

  inc hl                          ; Skip right border (col 31)
  inc hl                          ; Skip left border of next row (col 0)
  inc b                           ; r++
  ld a, b                         ; Check if all 5 title rows done
  cp TITLE_NUM_ROWS               ; r == 5?
  jr nz, .init_shimmer_row_loop   ; Repeat for remaining title rows
  ret                             ; Return to intro

; Internal helper: latches DE and writes 9 copies of the 7 ZEXAR patterns.
.init_shimmer_bank_pgt:
  ld a, e                         ; Low byte of PGT address
  out (VDP_CONTROL_PORT), a       ; Send low address byte
  ld a, d                         ; High byte of PGT address
  and $3F                         ; Mask to 14-bit VRAM range
  or $40                          ; Enable VDP write mode
  out (VDP_CONTROL_PORT), a       ; Latch VRAM write address

  ld d, SHIMMER_NUM_BANDS         ; 9 bands to populate
.init_shimmer_pgt_band:
  ld hl, title_shimmer_patterns   ; Pointer table of the 7 ZEXAR shapes
  ld e, TITLE_LETTER_COUNT        ; 7 shapes per band
.init_shimmer_pgt_shape:
  ld a, (hl)                      ; Read low byte of shape pattern pointer
  inc hl                          ; Advance to high byte
  push hl                         ; Save pointer-table cursor
  ld h, (hl)                      ; Read high byte of shape pattern pointer
  ld l, a                         ; HL = ROM pattern address (8 bytes)
  ld b, 8                         ; 8 pattern rows per tile
  ld c, VDP_DATA_PORT             ; VDP data port for OTIR
  otir                            ; Stream 8 pattern bytes to VRAM
  pop hl                          ; Restore pointer-table cursor
  inc hl                          ; Advance to next pointer-table entry
  dec e                           ; Remaining shapes in band
  jr nz, .init_shimmer_pgt_shape  ; Repeat for all 7 shapes
  dec d                           ; Remaining bands
  jr nz, .init_shimmer_pgt_band   ; Repeat for all 9 bands
  ret                             ; Return to init_title_shimmer

; Internal helper: fills 63 consecutive CT tiles at DE with base stripes.
.init_shimmer_bank_ct:
  ld a, e                         ; Low byte of CT address
  out (VDP_CONTROL_PORT), a       ; Send low address byte
  ld a, d                         ; High byte of CT address
  and $3F                         ; Mask to 14-bit VRAM range
  or $40                          ; Enable VDP write mode
  out (VDP_CONTROL_PORT), a       ; Latch VRAM write address

  ld d, SHIMMER_NUM_BANDS * TITLE_LETTER_COUNT ; 63 tiles total
.init_shimmer_ct_tile:
  ld hl, title_shimmer_base_color ; 8-byte LIGHT_BLUE/GRAY striped palette
  ld b, 8                         ; 8 color rows per tile
  ld c, VDP_DATA_PORT             ; VDP data port for OTIR
  otir                            ; Write 8 color bytes
  dec d                           ; Remaining tiles
  jr nz, .init_shimmer_ct_tile    ; Repeat for all 63 tiles
  ret                             ; Return to init_title_shimmer


; ==============================================================================
; Routine:      update_title_shimmer
; Description:  Advances the diagonal shimmer wave across ZEXAR every
;               SHIMMER_STEP_FRAMES (3 frames). Sets title_shimmer_dirty = 3
;               (Bank 0 + Bank 1) during active sweep steps 0..11, then pauses
;               during steps 12..47 before starting the next sweep.
; Destroys:     A, HL
; ==============================================================================
update_title_shimmer:
  ld hl, title_shimmer_timer      ; Point HL to shimmer frame divider
  inc (hl)                        ; timer++
  ld a, (hl)                      ; Load updated timer
  cp SHIMMER_STEP_FRAMES          ; Reached 3 frames?
  ret c                           ; Not yet -> wait

  ld (hl), 0                      ; Reset frame divider
  ld a, (title_shimmer_pos)       ; Load current sweep step (0..47)
  inc a                           ; Advance step
  cp SHIMMER_CYCLE_LEN            ; End of pause cycle?
  jr c, .update_shimmer_store     ; Still < 48 -> keep value
  xor a                           ; Wrap back to step 0 (start new sweep)
.update_shimmer_store:
  ld (title_shimmer_pos), a       ; Save updated sweep step
  cp SHIMMER_SWEEP_END            ; Inside active sweep (0..11)?
  ret nc                          ; No (pause phase 12..47) -> no VRAM work needed
  ld a, 3                         ; Queue Bank 0 (bit 0) then Bank 1 (bit 1)
  ld (title_shimmer_dirty), a     ; Draw during next two VBlanks
  ret                             ; Return to intro loop


; ==============================================================================
; Routine:      draw_title_shimmer
; Description:  Updates the Color Table of the 1..4 diagonal bands touched by
;               title_shimmer_pos for one bank per VBlank (Bank 0 on bit 0,
;               Bank 1 on bit 1) to stay well within the NTSC VBlank window.
;               Call during VBlank only.
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_title_shimmer:
  ld a, (title_shimmer_dirty)     ; Check which bank is pending
  bit 0, a                        ; Bank 0 pending?
  jr z, .draw_shimmer_bank1       ; No -> must be Bank 1 (bit 1)
  res 0, a                        ; Clear Bank 0 pending flag
  ld (title_shimmer_dirty), a     ; Leave Bank 1 queued for next VBlank
  ld de, VRAM_CT_BANK0 + SHIMMER_BASE_TILE * 8 ; Bank 0 clone Color Table
  jr .draw_shimmer_apply          ; Paint active shimmer bands in Bank 0

.draw_shimmer_bank1:
  xor a                           ; Clear remaining dirty flag
  ld (title_shimmer_dirty), a     ; Both banks now up to date
  ld de, VRAM_CT_BANK1 + SHIMMER_BASE_TILE * 8 ; Bank 1 clone Color Table

.draw_shimmer_apply:
  di                              ; Protect VDP port transfers during VBlank
  ld a, (title_shimmer_pos)       ; A = active sweep step p (0..11)

  ; Band p: leading WHITE halo
  push af                         ; Save p
  ld hl, title_shimmer_white_color
  call .paint_shimmer_band        ; Paint band p if 0 <= p < 9
  pop af                          ; Restore p

  ; Band p - 1: bright LIGHT_YELLOW core
  dec a                           ; A = p - 1
  push af                         ; Save p - 1
  ld hl, title_shimmer_glint_color
  call .paint_shimmer_band        ; Paint band p - 1 if 0 <= p - 1 < 9
  pop af                          ; Restore p - 1

  ; Band p - 2: trailing WHITE halo
  dec a                           ; A = p - 2
  push af                         ; Save p - 2
  ld hl, title_shimmer_white_color
  call .paint_shimmer_band        ; Paint band p - 2 if 0 <= p - 2 < 9
  pop af                          ; Restore p - 2

  ; Band p - 3: restore cool LIGHT_BLUE/GRAY base stripes
  dec a                           ; A = p - 3
  ld hl, title_shimmer_base_color
  call .paint_shimmer_band        ; Paint band p - 3 if 0 <= p - 3 < 9

  ei                              ; Re-enable interrupts after VDP writes
  ret                             ; Return to intro render phase

; Internal helper: writes 8-byte palette at HL to all 7 tiles of band A
; (if 0 <= A < 9) inside bank Color Table base DE. Preserves DE.
.paint_shimmer_band:
  cp SHIMMER_NUM_BANDS            ; Band out of range (< 0 wraps to >= 253, >= 9)?
  ret nc                          ; Out of range -> skip

  push de                         ; Preserve bank CT base in DE
  push hl                         ; Save palette pointer in ROM

  ; Compute VRAM address = DE + (band * 56) = DE + ((band * 7) << 3)
  ld l, a                         ; L = band (0..8)
  add a, a                        ; 2 * band
  add a, a                        ; 4 * band
  add a, a                        ; 8 * band
  sub l                           ; A = 7 * band (0..56)
  ld l, a                         ; HL = 7 * band
  ld h, 0                         ; Zero-extend
  add hl, hl                      ; * 2
  add hl, hl                      ; * 4
  add hl, hl                      ; HL = 56 * band ($0000..$01C0)
  add hl, de                      ; HL = VRAM CT destination for this band

  ; Latch VRAM write address
  ld a, l                         ; Low byte
  out (VDP_CONTROL_PORT), a       ; Send low address byte
  ld a, h                         ; High byte
  and $3F                         ; Mask to 14-bit VRAM range
  or $40                          ; Enable VDP write mode
  out (VDP_CONTROL_PORT), a       ; Latch VRAM write address

  pop de                          ; DE = 8-byte palette pointer in ROM
  ld a, TITLE_LETTER_COUNT        ; 7 tiles in this band
.paint_shimmer_tile:
  ex af, af'                      ; Save remaining tile count in A'
  ld h, d                         ; HL = start of 8-byte palette
  ld l, e                         ;
  ld b, 8                         ; 8 color rows per tile
  ld c, VDP_DATA_PORT             ; VDP data port for OTIR
  otir                            ; Write 8 color bytes
  ex af, af'                      ; Restore remaining tile count
  dec a                           ; Next tile in band
  jr nz, .paint_shimmer_tile      ; Repeat for all 7 tiles

  pop de                          ; Restore bank CT base in DE
  ret                             ; Return to draw_title_shimmer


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

; ZEXAR Title Shimmer Pattern Table (Order matches Tile IDs 4..10 in Banks 0 & 1)
title_shimmer_patterns:
  defw _title_flat_pattern
  defw _title_background_left_pattern
  defw _title_background_right_pattern
  defw _title_background_x_left_pattern
  defw _title_background_x_right_pattern
  defw _title_background_right_down_pattern
  defw _title_background_left_down_pattern

; ZEXAR Title Shimmer 8-Row Palettes (Idea 2 colors on CYAN plate)
title_shimmer_base_color:         ; Cool alternating LIGHT_BLUE / GRAY stripes
  defb (LIGHT_BLUE << 4) | CYAN, (GRAY << 4) | CYAN
  defb (LIGHT_BLUE << 4) | CYAN, (GRAY << 4) | CYAN
  defb (LIGHT_BLUE << 4) | CYAN, (GRAY << 4) | CYAN
  defb (LIGHT_BLUE << 4) | CYAN, (GRAY << 4) | CYAN

title_shimmer_white_color:        ; Outer shimmer halo (WHITE on CYAN)
  defb (WHITE << 4) | CYAN, (WHITE << 4) | CYAN
  defb (WHITE << 4) | CYAN, (WHITE << 4) | CYAN
  defb (WHITE << 4) | CYAN, (WHITE << 4) | CYAN
  defb (WHITE << 4) | CYAN, (WHITE << 4) | CYAN

title_shimmer_glint_color:        ; Bright shimmer core (LIGHT_YELLOW on CYAN)
  defb (LIGHT_YELLOW << 4) | CYAN, (LIGHT_YELLOW << 4) | CYAN
  defb (LIGHT_YELLOW << 4) | CYAN, (LIGHT_YELLOW << 4) | CYAN
  defb (LIGHT_YELLOW << 4) | CYAN, (LIGHT_YELLOW << 4) | CYAN
  defb (LIGHT_YELLOW << 4) | CYAN, (LIGHT_YELLOW << 4) | CYAN

; Initial Intro Sprite Attributes (SAT Y, X, Pattern Index, Color)
; Star Y coordinates are staggered outside the player's band (Y=145..160) so
; no horizontal scanline ever exceeds 2 sprites.
intro_sprites_attributes_data:
  defb INTRO_PLAYER_START_Y - SPRITE_Y_BIAS, INTRO_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_ARMOR, GRAY       ; Sprite 0: armor
  defb INTRO_PLAYER_START_Y - SPRITE_Y_BIAS, INTRO_PLAYER_START_X, SPRITE_ZEXAR1_RIGHT_TRIM,  DARK_BLUE  ; Sprite 1: trim
  defb 6   - SPRITE_Y_BIAS,  44, SPRITE_STAR_NEAR, WHITE      ; Sprite 2: near star (top)
  defb 23  - SPRITE_Y_BIAS, 172, SPRITE_STAR_MID,  LIGHT_BLUE ; Sprite 3: mid star (upper)
  defb 99  - SPRITE_Y_BIAS, 210, SPRITE_STAR_NEAR, WHITE      ; Sprite 4: near star (above subtitle)
  defb 120 - SPRITE_Y_BIAS,  88, SPRITE_STAR_MID,  GRAY       ; Sprite 5: mid star (above prompt)
  defb 163 - SPRITE_Y_BIAS, 152, SPRITE_STAR_NEAR, WHITE      ; Sprite 6: near star (below player)
  defb 180 - SPRITE_Y_BIAS,  28, SPRITE_STAR_MID,  LIGHT_BLUE ; Sprite 7: mid star (bottom)
