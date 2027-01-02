; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 1 Boss Configuration (Data Generated in bosses.asm) ---
BOSS_START_HP:       equ 10       ; Laser hits on weak core (TILE_WEAK) to defeat boss
BOSS_SCORE_POINTS:   equ $50      ; +50 points (packed BCD) awarded on boss defeat
BOSS_ENTER_FRAMES:   equ 20       ; Slide 1 tile left every 20 frames from right edge
BOSS_PATROL_FRAMES:  equ 30       ; Move 1 tile up/down every 30 frames once on screen
BOSS_MIN_ROW:        equ 3        ; Top tile row below scoreboard HUD (Y = 24 px)
BOSS_TARGET_X:       equ SCREEN_COLS - stage1_boss_WIDTH ; Col 24 (all 8 tiles visible)
BOSS_FRAME_CLEAR:    equ $FF      ; Sentinel frame index: nothing drawn / erase boss

; --- Stage 1 Boss Hook Table (Registered in boss_hooks_ptr During Stage 1 Init) ---
stage1_boss_hooks:
  defw hit_boss                   ; BOSS_HOOK_HIT: TILE_WEAK laser hit
  defw boss_before_bank2_scroll   ; BOSS_HOOK_BEFORE_SCROLL: clear boss/beam before shift
  defw boss_after_bank2_scroll    ; BOSS_HOOK_AFTER_SCROLL: nudge & re-stamp after shift

; --- Boss States ---
BOSS_STATE_INACTIVE: equ 0        ; Not spawned yet or already defeated
BOSS_STATE_ENTERING: equ 1        ; Sliding in from right edge (invulnerable)
BOSS_STATE_ACTIVE:   equ 2        ; Fully visible, patrolling vertically, vulnerable

; --- Vertical Patrol Directions ---
BOSS_DIR_DOWN:       equ 1        ; +1 tile row per step (toward floor)
BOSS_DIR_UP:         equ $FF      ; -1 tile row per step (toward scoreboard ceiling)

; --- SCREEN 2 Bank 0, 1, and 2 Boss Tile Addresses ($80..$89) ---
BOSS_PGT_BANK0:      equ VRAM_PGT_BANK0 + stage1_boss_TILE_BASE * 8 ; Bank 0 PGT ($0400)
BOSS_PGT_BANK1:      equ VRAM_PGT_BANK1 + stage1_boss_TILE_BASE * 8 ; Bank 1 PGT ($0C00)
BOSS_PGT_BANK2:      equ VRAM_PGT_BANK2 + stage1_boss_TILE_BASE * 8 ; Bank 2 PGT ($1400)
BOSS_CT_BANK0:       equ VRAM_CT_BANK0  + stage1_boss_TILE_BASE * 8 ; Bank 0 CT  ($2400)
BOSS_CT_BANK1:       equ VRAM_CT_BANK1  + stage1_boss_TILE_BASE * 8 ; Bank 1 CT  ($2C00)
BOSS_CT_BANK2:       equ VRAM_CT_BANK2  + stage1_boss_TILE_BASE * 8 ; Bank 2 CT  ($3400)

; --- Boss Twin Laser Beam Configuration (Tile $8A, RED on BLACK in Banks 0-2) ---
BOSS_LASER_TILE:      equ stage1_boss_TILE_BASE + stage1_boss_TILE_COUNT ; $8A (right after boss hull)
BOSS_LASER_COLOR:     equ (RED << 4) | BLACK ; RED foreground, BLACK background ($61)
BOSS_LASER_PGT_BANK0: equ VRAM_PGT_BANK0 + BOSS_LASER_TILE * 8 ; Bank 0 PGT ($0450)
BOSS_LASER_PGT_BANK1: equ VRAM_PGT_BANK1 + BOSS_LASER_TILE * 8 ; Bank 1 PGT ($0C50)
BOSS_LASER_PGT_BANK2: equ VRAM_PGT_BANK2 + BOSS_LASER_TILE * 8 ; Bank 2 PGT ($1450)
BOSS_LASER_CT_BANK0:  equ VRAM_CT_BANK0  + BOSS_LASER_TILE * 8 ; Bank 0 CT  ($2450)
BOSS_LASER_CT_BANK1:  equ VRAM_CT_BANK1  + BOSS_LASER_TILE * 8 ; Bank 1 CT  ($2C50)
BOSS_LASER_CT_BANK2:  equ VRAM_CT_BANK2  + BOSS_LASER_TILE * 8 ; Bank 2 CT  ($3450)
BOSS_BEAM_TOP_OFF:    equ 1        ; Top arm row offset from boss_y (row 1: LHHHHHHR)
BOSS_BEAM_BOT_OFF:    equ 6        ; Bottom arm row offset from boss_y (row 6: LHHHHHHR)
BOSS_BEAM_COOLDOWN:   equ 60       ; Frames between twin-beam shots (~1.0 s)
BOSS_BEAM_DURATION:   equ 30       ; Frames beams stay active on screen (~0.5 s)


; ==============================================================================
; Routine:      reset_boss_state
; Description:  Resets all boss RAM variables for Stage 1 start (inactive until
;               Wave 1 space_enemy is defeated).
; Outputs:      Clears boss_hp, boss_state, dirty flags, timers, and prev_frame
; Destroys:     A
; ==============================================================================
reset_boss_state:
  xor a                           ; A = 0
  ld (boss_hp), a                 ; Inactive until spawned
  ld (boss_state), a              ; BOSS_STATE_INACTIVE (0)
  ld (boss_dirty), a              ; No Name Table redraw pending
  ld (boss_frame), a              ; Default to [frame 0]
  ld (boss_anim_timer), a         ; Reset step countdown
  ld (boss_flash_timer), a        ; Not flashing
  ld (boss_flash_dirty), a        ; No Color Table upload pending
  ld (boss_beam_active), a        ; Beams off
  ld (boss_beam_timer), a         ; Clear beam timer
  ld (boss_beam_dirty), a         ; No beam VRAM write pending
  ld a, BOSS_FRAME_CLEAR          ; No previous tiles drawn on screen yet
  ld (boss_prev_frame), a
  ret                             ; Return to caller


; ==============================================================================
; Routine:      load_boss_tiles
; Description:  Preloads stage1_boss_tiles ($80..$89) patterns and normal
;               colors into Banks 0, 1, and 2 while the display is blanked
;               during Stage 1 setup so the boss can patrol across all three
;               SCREEN 2 banks without remapping tile IDs or blanking display.
;
; [!] WARNING:  Call only with display disabled and interrupts disabled (DI).
;
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_boss_tiles:
  ld de, BOSS_PGT_BANK0           ; Upload patterns to Bank 0 PGT ($0400)
  call upload_boss_patterns
  ld de, BOSS_PGT_BANK1           ; Upload patterns to Bank 1 PGT ($0C00)
  call upload_boss_patterns
  ld de, BOSS_PGT_BANK2           ; Upload patterns to Bank 2 PGT ($1400)
  call upload_boss_patterns
  ld de, BOSS_CT_BANK0            ; Upload normal palettes to Bank 0 CT ($2400)
  call upload_boss_normal_colors
  ld de, BOSS_CT_BANK1            ; Upload normal palettes to Bank 1 CT ($2C00)
  call upload_boss_normal_colors
  ld de, BOSS_CT_BANK2            ; Upload normal palettes to Bank 2 CT ($3400)
  call upload_boss_normal_colors
  jp upload_boss_laser_tile       ; Upload boss_laser ($8A, RED/BLACK) to Banks 0-2 & return


; ==============================================================================
; Routine:      spawn_stage1_boss
; Description:  Starts Wave 2 (WAVE_BOSS) at the right edge of SCREEN 2
;               (boss_x = 31 -> 1st column visible) in BOSS_STATE_ENTERING.
;               Slides left 1 tile every 20 frames until fully visible at
;               BOSS_TARGET_X (24), then begins vertical patrol.
; Outputs:      stage1_wave = WAVE_BOSS, boss_state = BOSS_STATE_ENTERING,
;               boss_hp = 10, boss_x = 31, boss_y = anchor Y, boss_dirty = 1
; Destroys:     A, BC, DE, HL
; ==============================================================================
spawn_stage1_boss:
  ld a, WAVE_BOSS                 ; Enter Wave 2 (Stage 1 Boss)
  ld (stage1_wave), a
  ld a, BOSS_STATE_ENTERING       ; Sliding onto screen (invulnerable)
  ld (boss_state), a
  ld a, BOSS_START_HP             ; 10 laser hits to defeat once fully on screen
  ld (boss_hp), a
  ld a, SCREEN_COLS - 1           ; Col 31: reveal 1st tile column at right edge
  ld (boss_x), a
  ld a, stage1_boss_ANCHOR_Y      ; Start at anchor Y (row 5)
  ld (boss_y), a
  ld a, BOSS_DIR_DOWN             ; First patrol move will be downward to floor
  ld (boss_vy), a
  ld a, BOSS_ENTER_FRAMES         ; 20 frames before sliding next column left
  ld (boss_anim_timer), a
  xor a
  ld (boss_frame), a              ; Start on [frame 0]
  ld (boss_flash_timer), a        ; Not flashing
  ld (boss_flash_dirty), a        ; Normal colors already loaded
  ld (boss_beam_active), a        ; Beams off while entering
  ld (boss_beam_timer), a         ; Armed when boss finishes entering
  ld (boss_beam_dirty), a         ; No beam VRAM write pending
  ld a, BOSS_FRAME_CLEAR          ; Nothing previously drawn to erase
  ld (boss_prev_frame), a
  ld a, 1
  ld (boss_dirty), a              ; Queue draw_boss on next VBlank
  jp stamp_boss_collision         ; Mirror visible boss tiles into collision_map


; ==============================================================================
; Routine:      hit_boss
; Description:  Called when a player laser hits a TILE_WEAK ($03) boss cell.
;               Ignored while the boss is still entering (boss_state != ACTIVE),
;               already defeated (boss_hp == 0), or flashing from a recent hit.
;               On hits 1-9, flashes white for 10 frames; on hit 10, clears
;               collision_map, queues erase, plays explosion FX, and adds +50.
; Outputs:      Updates boss_hp, boss_state, flash/draw flags, collision_map,
;               score/hiscore
; Destroys:     A, HL (BC, DE preserved)
; ==============================================================================
hit_boss:
  ld a, (boss_state)              ; Boss can only be damaged once fully on screen
  cp BOSS_STATE_ACTIVE
  ret nz                          ; Still entering or inactive -> ignore hit
  ld a, (boss_hp)                 ; Boss already defeated?
  or a
  ret z                           ; Yes -> ignore
  ld a, (boss_flash_timer)        ; Currently flashing from a recent hit?
  or a
  ret nz                          ; Yes -> brief hit-flash invulnerability

  ld hl, boss_hp                  ; Decrement remaining HP (10 -> 0)
  dec (hl)
  jr z, .hit_boss_defeated        ; 10th hit -> boss defeated!

  ld a, stage1_boss_FLASH_FRAMES  ; Flash boss white for 10 frames
  ld (boss_flash_timer), a
  ld a, 1
  ld (boss_flash_dirty), a        ; Queue white flash palette upload in VBlank
  ret                             ; Return (BC, DE preserved)

.hit_boss_defeated:
  xor a
  ld (boss_state), a              ; BOSS_STATE_INACTIVE (0)
  ld (boss_flash_timer), a        ; Cancel any hit flash
  ld (boss_flash_dirty), a
  push bc                         ; Preserve caller's BC (player_laser loop)
  push de                         ; Preserve caller's DE
  ld a, (boss_beam_active)        ; Erase active twin beams if firing when defeated
  or a
  call nz, stop_boss_beam
  call clear_boss_collision       ; Clear boss tiles from collision_map
  pop de
  pop bc
  ld a, BOSS_FRAME_CLEAR          ; Signal draw_boss to erase previous tiles only
  ld (boss_frame), a
  ld a, 1
  ld (boss_dirty), a              ; Queue draw_boss erase in VBlank
  call boss_explosion_fx          ; Play non-blocking boss explosion FX (preserves BC, DE)
  ld a, BOSS_SCORE_POINTS         ; Award +50 points (packed BCD)
  jp add_score                    ; Update score/hiscore & return (BC, DE preserved)


; ==============================================================================
; Routine:      update_boss
; Description:  Advances active Stage 1 boss each frame:
;                 - BOSS_STATE_ENTERING: every 20 frames moves 1 tile left
;                   until boss_x == BOSS_TARGET_X (24), then switches to
;                   BOSS_STATE_ACTIVE.
;                 - BOSS_STATE_ACTIVE: ticks hit-flash countdown, and every 30
;                   frames steps 1 tile vertically (down until hitting a solid
;                   floor tile, then up until BOSS_MIN_ROW = 3 below the
;                   scoreboard) while toggling [frame 0] <-> [frame 1].
; Destroys:     A, BC, DE, HL
; ==============================================================================
update_boss:
  ld a, (boss_state)              ; Dispatch on boss_state (0/1/2)
  or a
  ret z                           ; BOSS_STATE_INACTIVE -> nothing to do
  cp BOSS_STATE_ENTERING
  jp z, .update_boss_entering     ; Still sliding in from right edge

  ; --- Active State 1: Tick Hit-Flash Countdown (10 -> 0 -> Restore Normal) ---
  ld hl, boss_flash_timer
  ld a, (hl)
  or a
  jr z, .update_boss_beam         ; Not flashing -> advance beam timer
  dec (hl)                        ; Decrement remaining flash frames
  jr nz, .update_boss_beam        ; Still flashing
  ld a, 1
  ld (boss_flash_dirty), a        ; Timer hit 0 -> restore normal CT colors

  ; --- Active State 2: Twin Arm Laser Beams (Pause While Firing) ---
.update_boss_beam:
  ld a, (boss_beam_active)        ; Currently firing twin beams?
  or a
  jr z, .update_boss_beam_cd      ; Off -> count down cooldown while patrolling

  ld hl, boss_beam_timer          ; Firing: hold position until 30 frames elapse
  dec (hl)
  ret nz                          ; Keep firing beams (no vertical move while firing)
  call stop_boss_beam             ; Turn beams off & clear collision_map
  ld a, BOSS_BEAM_COOLDOWN        ; Wait 60 frames before firing again
  ld (boss_beam_timer), a
  ret

.update_boss_beam_cd:
  ld hl, boss_beam_timer          ; Count down cooldown between beam shots
  dec (hl)
  jr nz, .update_boss_patrol      ; Still cooling down -> patrol vertically
  call start_boss_beam            ; Fire twin RED beams from top & bottom arms!
  ld a, BOSS_BEAM_DURATION        ; Hold beams active for 30 frames
  ld (boss_beam_timer), a
  jp boss_laser_fx                ; Trigger flaming boss beam SFX & return

  ; --- Active State 3: Vertical Patrol & Frame Toggle Every 30 Frames ---
.update_boss_patrol:
  ld hl, boss_anim_timer          ; Count down 30 frames per vertical tile step
  dec (hl)
  ret nz                          ; Wait until 30 frames elapse
  ld (hl), BOSS_PATROL_FRAMES     ; Reload 30-frame patrol timer

  call clear_boss_collision       ; Remove own tiles before probing candidate row

  ld a, (boss_frame)              ; Toggle animation pose [frame 0] <-> [frame 1]
  xor 1
  ld (boss_frame), a

  ld a, (boss_vy)                 ; Moving down (+1) or up ($FF)?
  cp BOSS_DIR_DOWN
  jr z, .patrol_try_down

  ; --- Moving UP: stop at BOSS_MIN_ROW (3, directly below scoreboard) ---
  ld a, (boss_y)
  cp BOSS_MIN_ROW                 ; Already at scoreboard ceiling?
  jr z, .patrol_reverse_down      ; Yes -> bounce back downward
  jr c, .patrol_reverse_down      ; Safety clamp
  dec a                           ; Candidate row = boss_y - 1
  ld c, a                         ; Save candidate row in C
  call check_boss_row_clear       ; Any solid/lethal tile blocking candidate row?
  jr nz, .patrol_reverse_down     ; Blocked -> reverse downward
  ld a, c                         ; Clear -> accept new row
  ld (boss_y), a
  jr .patrol_commit

.patrol_reverse_down:
  ld a, BOSS_DIR_DOWN             ; Reached top ceiling -> head back down
  ld (boss_vy), a
  jr .patrol_commit

  ; --- Moving DOWN: stop when hitting floor tiles or bottom of screen ---
.patrol_try_down:
  ld a, (boss_y)
  inc a                           ; Candidate row = boss_y + 1
  cp SCREEN_ROWS - stage1_boss_HEIGHT + 1 ; Would bottom exceed row 23?
  jr nc, .patrol_reverse_up       ; Yes -> hit bottom edge -> head up
  ld c, a                         ; Save candidate row in C
  call check_boss_row_clear       ; Test candidate row against collision_map
  jr nz, .patrol_reverse_up       ; Hit floor tile -> stop and reverse upward
  ld a, c                         ; Clear -> accept new row
  ld (boss_y), a
  jr .patrol_commit

.patrol_reverse_up:
  ld a, BOSS_DIR_UP               ; Hit floor -> reverse direction upward
  ld (boss_vy), a

.patrol_commit:
  call stamp_boss_collision       ; Re-stamp boss at updated (boss_x, boss_y)
  ld a, 1
  ld (boss_dirty), a              ; Queue draw_boss on next VBlank
  ret

  ; --- Entering State: Slide 1 Tile Left Every 20 Frames (Col 31 -> 24) ---
.update_boss_entering:
  ld hl, boss_anim_timer          ; Count down 20 frames per slide step
  dec (hl)
  ret nz                          ; Wait until 20 frames elapse

  call clear_boss_collision       ; Remove old visible columns from collision_map
  ld hl, boss_x                   ; Move 1 tile left
  dec (hl)
  ld a, (hl)
  cp BOSS_TARGET_X                ; Reached col 24 (all 8 tiles fully on screen)?
  jr z, .enter_finished           ; Yes -> become active and start patrol!

  ld a, BOSS_ENTER_FRAMES         ; Not fully on screen yet -> another 20 frames
  ld (boss_anim_timer), a
  jr .enter_commit

.enter_finished:
  ld a, BOSS_STATE_ACTIVE         ; Fully visible -> can now take damage!
  ld (boss_state), a
  ld a, BOSS_PATROL_FRAMES        ; First vertical step after 30 frames
  ld (boss_anim_timer), a
  ld a, BOSS_BEAM_COOLDOWN        ; First twin-beam shot after 60 frames
  ld (boss_beam_timer), a

.enter_commit:
  call stamp_boss_collision       ; Stamp new visible columns into collision_map
  ld a, 1
  ld (boss_dirty), a              ; Queue draw_boss on next VBlank
  ret


; ==============================================================================
; Routine:      boss_before_bank2_scroll
; Description:  Called by update_scroll right BEFORE shifting Bank 2's
;               collision_map left by 1 tile. Temporarily removes active boss
;               and twin-beam collision cells so shifting Bank 2 never smears
;               boss or beam hitboxes leftward.
; Destroys:     A, BC, DE, HL
; ==============================================================================
boss_before_bank2_scroll:
  ld a, (boss_state)              ; Boss active or entering?
  or a
  ret z                           ; Inactive -> nothing to clear
  ld a, (boss_beam_active)        ; Active twin beams?
  or a
  jr z, .boss_pre_scroll_hull
  ld a, (boss_beam_top_row)
  ld e, a
  ld a, (boss_beam_top_col)
  ld d, a
  call clear_beam_collision
  ld a, (boss_beam_bot_row)
  ld e, a
  ld a, (boss_beam_bot_col)
  ld d, a
  call clear_beam_collision
.boss_pre_scroll_hull:
  jp clear_boss_collision         ; Remove boss hull cells & return


; ==============================================================================
; Routine:      boss_after_bank2_scroll
; Description:  Called by update_scroll right AFTER shifting Bank 2's shadow
;               PNT and collision_map left by 1 tile. If a scrolling hill now
;               overlaps the boss, nudges boss_y upward until clear, re-stamps
;               boss (and active twin-beam) collision, and queues VBlank redraw
;               so the boss renders cleanly on top of scrolled Bank 2.
; Destroys:     A, BC, DE, HL
; ==============================================================================
boss_after_bank2_scroll:
  ld a, (boss_state)              ; Boss active or entering?
  or a
  ret z                           ; Inactive -> nothing to re-stamp

  ; If a scrolling hill moved underneath the boss, nudge boss_y up until clear
  ld a, (boss_y)
  ld c, a
.boss_post_scroll_fit:
  call check_boss_row_clear       ; Any solid/lethal tile overlapping row C?
  jr z, .boss_post_scroll_ok      ; Clear -> keep row C
  ld a, c
  cp BOSS_MIN_ROW                 ; Already at scoreboard ceiling?
  jr z, .boss_post_scroll_ok
  jr c, .boss_post_scroll_ok
  dec c                           ; Nudge 1 tile upward over scrolling terrain
  jr .boss_post_scroll_fit

.boss_post_scroll_ok:
  ld a, c
  ld (boss_y), a
  call stamp_boss_collision       ; Re-stamp boss cells into collision_map
  ld a, 1
  ld (boss_dirty), a              ; Redraw boss on top of scrolled Bank 2

  ld a, (boss_beam_active)        ; Re-scan active twin beams against new terrain
  or a
  ret z
  jp start_boss_beam              ; Re-fill beam collision & set boss_beam_dirty


; ==============================================================================
; Routine:      draw_boss
; Description:  Fast row-by-row VBlank update of VRAM_PNT for the boss (~0.8 ms):
;                 - On defeat (boss_frame == BOSS_FRAME_CLEAR): erases the
;                   previous boss rectangle to $00.
;                 - On vertical move: erases the single uncovered trailing row
;                   (top row when moving down, bottom row when moving up).
;                 - Streams each of the 8 boss rows with 1 VRAM address latch
;                   per row (mapping BOSS_EMPTY_TILE $FF to $00), clipped to
;                   screen col < 32 during entrance. Call during VBlank only.
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_boss:
  xor a
  ld (boss_dirty), a              ; Clear dirty flag

  di                              ; Protect VDP address latch during VBlank

  ld a, (boss_frame)
  cp BOSS_FRAME_CLEAR             ; Defeated -> erase whole previous box
  jr z, .draw_boss_erase_all

  ; --- 1. Erase Single Uncovered Trailing Row on Vertical Patrol Step ---
  ld a, (boss_prev_frame)
  cp BOSS_FRAME_CLEAR             ; First draw (nothing on screen yet)?
  jr z, .draw_boss_stream_new     ; Yes -> no trailing row to erase

  ld a, (boss_prev_y)
  ld e, a                         ; E = previous top row
  ld a, (boss_y)
  cp e                            ; Compare new Y vs previous Y
  jr z, .draw_boss_stream_new     ; Horizontal slide or in-place anim -> no vertical trail
  jr nc, .draw_boss_erase_trail   ; new Y > prev Y (moved down) -> erase prev top row (E)
  ld a, e                         ; new Y < prev Y (moved up) -> erase prev bottom row
  add a, stage1_boss_HEIGHT - 1
  ld e, a
.draw_boss_erase_trail:
  ld a, (boss_prev_x)
  ld d, a                         ; D = previous X column
  call vram_clear_boss_row        ; Erase 1 row (up to 8 tiles) to $00

  ; --- 2. Stream All 8 Rows of Current Boss Frame (1 Address Latch/Row) ---
.draw_boss_stream_new:
  ld a, (boss_frame)
  ld (boss_prev_frame), a         ; Save drawn frame
  call get_boss_frame_ptr         ; HL = current frame matrix
  ld a, (boss_x)
  ld (boss_prev_x), a             ; Save drawn X
  ld d, a
  ld a, (boss_y)
  ld (boss_prev_y), a             ; Save drawn Y
  ld e, a
  call vram_stream_boss           ; Stream 8 rows (mapping $FF -> $00)
  ei                              ; Re-enable interrupts
  ret

.draw_boss_erase_all:
  ld a, (boss_prev_frame)
  cp BOSS_FRAME_CLEAR             ; Nothing drawn on screen?
  jr z, .draw_boss_erase_done
  ld a, (boss_prev_x)
  ld d, a
  ld a, (boss_prev_y)
  ld e, a
  ld b, stage1_boss_HEIGHT        ; Erase all 8 rows of previous boss box
.draw_boss_erase_loop:
  push bc
  push de
  call vram_clear_boss_row
  pop de
  pop bc
  inc e                           ; Next row
  djnz .draw_boss_erase_loop
.draw_boss_erase_done:
  ld a, BOSS_FRAME_CLEAR
  ld (boss_prev_frame), a         ; Mark nothing drawn on screen
  ei                              ; Re-enable interrupts
  ret


; ==============================================================================
; Routine:      draw_boss_color
; Description:  Updates the Color Tables of Banks 0 ($2400), 1 ($2C00), and 2
;               ($3400) for boss tiles $80..$89: uploads stage1_boss_flash_color
;               while boss_flash_timer > 0, or restores each tile's normal
;               palette once the flash ends. Call during VBlank only.
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_boss_color:
  xor a
  ld (boss_flash_dirty), a        ; Clear dirty flag

  di                              ; Protect VDP address latch during VBlank
  ld a, (boss_flash_timer)        ; Flashing (> 0) or restoring normal (0)?
  or a
  jr z, .draw_boss_color_normal

  ld de, BOSS_CT_BANK0            ; Flash all 10 tiles white in Banks 0, 1, 2
  call upload_boss_flash_colors
  ld de, BOSS_CT_BANK1
  call upload_boss_flash_colors
  ld de, BOSS_CT_BANK2
  call upload_boss_flash_colors
  ei
  ret

.draw_boss_color_normal:
  ld de, BOSS_CT_BANK0            ; Restore normal palettes in Banks 0, 1, 2
  call upload_boss_normal_colors
  ld de, BOSS_CT_BANK1
  call upload_boss_normal_colors
  ld de, BOSS_CT_BANK2
  call upload_boss_normal_colors
  ei
  ret


; ==============================================================================
; Routine:      draw_boss_beam
; Description:  Draws (when boss_beam_active == 1) or erases (when 0) the two
;               horizontal boss_laser tile arrays from the top arm and bottom
;               arm in VRAM_PNT during VBlank (~0.35 ms max).
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_boss_beam:
  xor a
  ld (boss_beam_dirty), a         ; Clear dirty flag

  ld a, (boss_beam_active)        ; 1 -> fill with BOSS_LASER_TILE ($8A), 0 -> $00
  or a
  jr z, .draw_boss_beam_tile_ok
  ld a, BOSS_LASER_TILE
.draw_boss_beam_tile_ok:
  ld c, a                         ; C = tile ID to stream ($8A or $00)

  di                              ; Protect VDP address latch during VBlank
  ld a, (boss_beam_top_row)       ; Top arm beam row
  ld e, a
  ld a, (boss_beam_top_col)       ; Leftmost column of top arm beam
  ld d, a
  call vram_fill_beam_row

  ld a, (boss_beam_bot_row)       ; Bottom arm beam row
  ld e, a
  ld a, (boss_beam_bot_col)       ; Leftmost column of bottom arm beam
  ld d, a
  call vram_fill_beam_row
  ei                              ; Re-enable interrupts
  ret


; ==============================================================================
; Internal Helpers
; ==============================================================================

; Returns frame matrix pointer in HL for frame index A (0 = frame_0, 1 = frame_1).
; Destroys: HL (preserves A, BC, DE)
get_boss_frame_ptr:
  ld hl, stage1_boss_frame_0
  or a
  ret z
  ld hl, stage1_boss_frame_1
  ret

; Computes offset = (E * 32) + D in HL and visible column count in A:
;   A = min(stage1_boss_WIDTH, SCREEN_COLS - D) (0 if D >= SCREEN_COLS).
; Inputs:   D = X column (0..32), E = Y row (0..23)
; Outputs:  HL = (E * 32) + D ($0000..$02FF), A = visible columns (0..8)
; Destroys: A, HL (preserves BC, DE)
calc_boss_grid_pos:
  ld l, e                         ; HL = Y row
  ld h, 0
  add hl, hl                      ; * 2
  add hl, hl                      ; * 4
  add hl, hl                      ; * 8
  add hl, hl                      ; * 16
  add hl, hl                      ; * 32
  ld a, d                         ; Add X column (0..31; low 5 bits of L are 0)
  add a, l
  ld l, a
  jr nc, .calc_boss_pos_nc
  inc h
.calc_boss_pos_nc:
  ld a, SCREEN_COLS               ; Visible cols = min(8, 32 - D)
  sub d
  ret c                           ; Safety: if D > 32 -> caller treats <= 0
  cp stage1_boss_WIDTH
  ret c                           ; < 8 -> return (32 - D)
  ld a, stage1_boss_WIDTH         ; Clamp to full boss width (8)
  ret

; Clears one boss row (min(8, 32 - D) tiles) at screen tile (D=X, E=Y) to $00.
; Must run under DI. Destroys: A, B, DE, HL
vram_clear_boss_row:
  call calc_boss_grid_pos         ; HL = (Y*32)+X, A = visible cols (0..8)
  or a
  ret z
  ld b, a                         ; B = visible columns to clear
  ld a, h
  add a, VRAM_PNT >> 8
  ld h, a
  ex de, hl                       ; DE = VRAM_PNT address of row start
  call set_vram_write_address     ; Latch VRAM write address once for the whole row
  xor a                           ; Tile $00 (empty background)
.vram_clear_row_loop:
  out (VDP_DATA_PORT), a
  djnz .vram_clear_row_loop
  ret

; Streams all 8 rows of boss frame HL at screen tile (D=X, E=Y), clipped to
; col < 32, using 1 VRAM address latch per row (mapping $FF -> $00).
; Must run under DI. Destroys: A, BC, DE, HL
vram_stream_boss:
  push hl                         ; Save frame pointer
  call calc_boss_grid_pos         ; HL = (Y*32)+X, A = visible cols (0..8)
  or a
  jr nz, .vram_stream_ok
  pop hl
  ret
.vram_stream_ok:
  ld c, a                         ; C = visible columns per row (1..8)
  ld a, h
  add a, VRAM_PNT >> 8
  ld h, a
  ex de, hl                       ; DE = VRAM_PNT start of top-left tile
  pop hl                          ; HL = frame matrix pointer

  ld a, stage1_boss_HEIGHT        ; 8 rows
.vram_stream_row:
  push af                         ; Save remaining rows
  call set_vram_write_address     ; Latch row start in VRAM_PNT (preserves BC, DE, HL)
  ld b, c                         ; B = visible columns in this row
.vram_stream_col:
  ld a, (hl)                      ; Read boss tile ID ($80..$89 or $FF)
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty sentinel ($FF)?
  jr nz, .vram_stream_out
  xor a                           ; Map $FF -> blank tile $00
.vram_stream_out:
  out (VDP_DATA_PORT), a          ; Auto-incremented VRAM write
  djnz .vram_stream_col

  ; Skip clipped off-screen columns (stage1_boss_WIDTH - C) in frame matrix
  ld a, stage1_boss_WIDTH
  sub c
  jr z, .vram_stream_next_row
  add a, l
  ld l, a
  jr nc, .vram_stream_next_row
  inc h
.vram_stream_next_row:
  push hl                         ; Advance DE to next screen row (+32)
  ld hl, SCREEN_COLS
  add hl, de
  ex de, hl
  pop hl
  pop af                          ; Restore remaining row count
  dec a
  jr nz, .vram_stream_row
  ret

; Tests whether placing the current boss_frame at (boss_x, candidate row C)
; overlaps any non-passable tile (e.g. TILE_SOLID floor or TILE_LETHAL cannon)
; in collision_map. Only checks non-empty boss cells.
; Inputs:   C = Candidate top tile row (0..16), boss_x, boss_frame
; Outputs:  Z = clear (can move), NZ = blocked (hit floor/solid tile)
; Destroys: A, B, DE, HL (preserves C)
check_boss_row_clear:
  push bc                         ; Preserve C = candidate row
  ld a, (boss_x)
  ld d, a                         ; D = boss_x
  ld e, c                         ; E = candidate row
  call calc_boss_grid_pos         ; HL = (E*32)+D, A = visible cols (1..8)
  ld c, a                         ; C = visible columns per row
  ld a, h
  add a, collision_map >> 8       ; HL = &collision_map[E][D]
  ld h, a
  ex de, hl                       ; DE = collision_map pointer
  ld a, (boss_frame)
  call get_boss_frame_ptr         ; HL = frame matrix pointer

  ld a, stage1_boss_HEIGHT        ; 8 rows
.check_row_loop:
  push af                         ; Save remaining rows
  push de                         ; Save row start in collision_map
  ld b, c                         ; B = visible columns
.check_col_loop:
  ld a, (hl)                      ; Read boss tile ID
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty cell ($FF)?
  jr z, .check_col_next           ; Yes -> cannot collide
  ld a, (de)                      ; Read existing collision_map flag
  or a                            ; TILE_PASSABLE ($00)?
  jr nz, .check_blocked           ; Non-zero (solid/lethal) -> blocked!
.check_col_next:
  inc de
  djnz .check_col_loop

  ; Advance HL past any clipped columns
  ld a, stage1_boss_WIDTH
  sub c
  jr z, .check_next_row
  add a, l
  ld l, a
  jr nc, .check_next_row
  inc h
.check_next_row:
  pop de                          ; Advance DE to next row (+32)
  push hl
  ld hl, SCREEN_COLS
  add hl, de
  ex de, hl
  pop hl
  pop af
  dec a
  jr nz, .check_row_loop

  pop bc                          ; Restore C = candidate row
  xor a                           ; Set Z flag (all cells clear!)
  ret

.check_blocked:
  pop de                          ; Unwind row start & row count
  pop af
  pop bc                          ; Restore C = candidate row
  or 1                            ; Force NZ flag (blocked!)
  ret

; Mirrors all visible non-empty tiles of (boss_x, boss_y, boss_frame) into
; collision_map using each tile's collision flag from stage1_boss_tiles.
; Destroys: A, BC, DE, HL
stamp_boss_collision:
  ld a, (boss_x)
  ld d, a
  ld a, (boss_y)
  ld e, a
  call calc_boss_grid_pos         ; HL = (Y*32)+X, A = visible cols (1..8)
  or a
  ret z
  ld c, a                         ; C = visible columns
  ld a, h
  add a, collision_map >> 8
  ld h, a
  ex de, hl                       ; DE = &collision_map[boss_y][boss_x]
  ld a, (boss_frame)
  call get_boss_frame_ptr         ; HL = frame matrix pointer

  ld a, stage1_boss_HEIGHT        ; 8 rows
.stamp_boss_row:
  push af                         ; Save remaining rows
  push de                         ; Save row start in collision_map
  ld b, c                         ; B = visible columns
.stamp_boss_col:
  ld a, (hl)                      ; Read boss tile ID ($80..$89 or $FF)
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty cell ($FF)?
  jr z, .stamp_boss_skip          ; Yes -> leave underlying collision_map untouched
  ; Look up collision flag at stage1_boss_tiles[(tile_id - TILE_BASE) * 6 + 1]
  sub stage1_boss_TILE_BASE
  push hl
  push de
  ld e, a
  add a, a                        ; * 2
  add a, e                        ; * 3
  add a, a                        ; * 6 (BOSS_TILE_DESC_SIZE)
  inc a                           ; +1 -> collision flag byte
  ld e, a
  ld d, 0
  ld hl, stage1_boss_tiles
  add hl, de
  ld a, (hl)                      ; A = TILE_SOLID ($01) or TILE_WEAK ($03)
  pop de
  pop hl
  ld (de), a                      ; Write flag into collision_map
.stamp_boss_skip:
  inc de
  djnz .stamp_boss_col

  ; Skip any clipped columns in frame pointer
  ld a, stage1_boss_WIDTH
  sub c
  jr z, .stamp_boss_next_row
  add a, l
  ld l, a
  jr nc, .stamp_boss_next_row
  inc h
.stamp_boss_next_row:
  pop de                          ; Advance DE to next row (+32)
  push hl
  ld hl, SCREEN_COLS
  add hl, de
  ex de, hl
  pop hl
  pop af
  dec a
  jr nz, .stamp_boss_row
  ret

; Clears only the visible non-empty tiles of (boss_x, boss_y, boss_frame) from
; collision_map back to TILE_PASSABLE ($00), leaving floor/terrain intact.
; Destroys: A, BC, DE, HL
clear_boss_collision:
  ld a, (boss_x)
  ld d, a
  ld a, (boss_y)
  ld e, a
  call calc_boss_grid_pos         ; HL = (Y*32)+X, A = visible cols (1..8)
  or a
  ret z
  ld c, a                         ; C = visible columns
  ld a, h
  add a, collision_map >> 8
  ld h, a
  ex de, hl                       ; DE = &collision_map[boss_y][boss_x]
  ld a, (boss_frame)
  call get_boss_frame_ptr         ; HL = frame matrix pointer

  ld a, stage1_boss_HEIGHT        ; 8 rows
.clear_boss_row:
  push af
  push de
  ld b, c                         ; B = visible columns
.clear_boss_col:
  ld a, (hl)
  inc hl
  cp BOSS_EMPTY_TILE              ; Empty cell ($FF)?
  jr z, .clear_boss_skip          ; Yes -> do not touch underlying floor/terrain
  xor a                           ; Non-empty boss cell -> clear to TILE_PASSABLE
  ld (de), a
.clear_boss_skip:
  inc de
  djnz .clear_boss_col

  ld a, stage1_boss_WIDTH
  sub c
  jr z, .clear_boss_next_row
  add a, l
  ld l, a
  jr nc, .clear_boss_next_row
  inc h
.clear_boss_next_row:
  pop de
  push hl
  ld hl, SCREEN_COLS
  add hl, de
  ex de, hl
  pop hl
  pop af
  dec a
  jr nz, .clear_boss_row
  ret

; Uploads all stage1_boss_TILE_COUNT (10) 8-byte patterns from stage1_boss_tiles
; into contiguous VRAM starting at DE (must be called under DI).
upload_boss_patterns:
  call set_vram_write_address     ; Latch PGT destination DE
  ld hl, stage1_boss_tiles        ; Descriptor table (6 bytes/entry)
  ld a, stage1_boss_TILE_COUNT    ; 10 tiles
  ld c, VDP_DATA_PORT             ; Data port for OTIR
.upload_boss_pat_loop:
  inc hl                          ; Skip tile_id
  inc hl                          ; Skip collision flag
  ld e, (hl)                      ; Read pattern_ptr low byte
  inc hl
  ld d, (hl)                      ; Read pattern_ptr high byte
  inc hl
  inc hl                          ; Skip color_ptr (2 bytes)
  inc hl
  push hl                         ; Save pointer to next descriptor entry
  ex de, hl                       ; HL = pattern_ptr in tilesheet.asm
  ld b, 8                         ; 8 pattern rows per tile
  otir                            ; Stream 8 bytes to VDP
  pop hl                          ; Restore next descriptor entry
  dec a
  jr nz, .upload_boss_pat_loop
  ret

; Uploads each tile's normal 8-byte color palette from stage1_boss_tiles into
; contiguous Color Table VRAM starting at DE (must be called under DI).
upload_boss_normal_colors:
  call set_vram_write_address     ; Latch CT destination DE
  ld hl, stage1_boss_tiles        ; Descriptor table (6 bytes/entry)
  ld a, stage1_boss_TILE_COUNT    ; 10 tiles
  ld c, VDP_DATA_PORT             ; Data port for OTIR
.upload_boss_col_loop:
  inc hl                          ; Skip tile_id
  inc hl                          ; Skip collision flag
  inc hl                          ; Skip pattern_ptr (2 bytes)
  inc hl
  ld e, (hl)                      ; Read color_ptr low byte
  inc hl
  ld d, (hl)                      ; Read color_ptr high byte
  inc hl
  push hl                         ; Save pointer to next descriptor entry
  ex de, hl                       ; HL = 8-byte normal color block
  ld b, 8                         ; 8 color rows per tile
  otir                            ; Stream 8 bytes to VDP
  pop hl                          ; Restore next descriptor entry
  dec a
  jr nz, .upload_boss_col_loop
  ret

; Uploads stage1_boss_flash_color across all stage1_boss_TILE_COUNT (10) tiles
; into contiguous Color Table VRAM starting at DE (must be called under DI).
upload_boss_flash_colors:
  call set_vram_write_address     ; Latch CT destination DE
  ld de, stage1_boss_flash_color  ; 8-byte WHITE/BLACK flash palette
  ld a, stage1_boss_TILE_COUNT    ; 10 tiles
  ld c, VDP_DATA_PORT             ; Data port for OTIR
.upload_boss_flash_loop:
  ld h, d                         ; HL = stage1_boss_flash_color
  ld l, e
  ld b, 8                         ; 8 color rows per tile
  otir                            ; Stream 8 flash bytes to VDP
  dec a
  jr nz, .upload_boss_flash_loop
  ret

; Uploads boss_laser pattern (_boss_laser_pattern) and RED/BLACK color ($61)
; into tile slot BOSS_LASER_TILE ($8A) across Banks 0, 1, and 2 (under DI).
upload_boss_laser_tile:
  ld de, BOSS_LASER_PGT_BANK0     ; Bank 0 pattern
  call upload_one_laser_pat
  ld de, BOSS_LASER_PGT_BANK1     ; Bank 1 pattern
  call upload_one_laser_pat
  ld de, BOSS_LASER_PGT_BANK2     ; Bank 2 pattern
  call upload_one_laser_pat
  ld de, BOSS_LASER_CT_BANK0      ; Bank 0 color (RED on BLACK)
  call upload_one_laser_col
  ld de, BOSS_LASER_CT_BANK1      ; Bank 1 color (RED on BLACK)
  call upload_one_laser_col
  ld de, BOSS_LASER_CT_BANK2      ; Bank 2 color (RED on BLACK)
upload_one_laser_col:
  call set_vram_write_address
  ld a, BOSS_LASER_COLOR          ; RED foreground, BLACK background ($61)
  ld b, 8
.upload_laser_col_loop:
  out (VDP_DATA_PORT), a
  djnz .upload_laser_col_loop
  ret

upload_one_laser_pat:
  call set_vram_write_address
  ld hl, _boss_laser_pattern
  ld c, VDP_DATA_PORT
  ld b, 8
  otir
  ret

; Activates both twin arm beams (rows boss_y+1 and boss_y+6), scanning left
; from boss_x-1 to col 0 in collision_map and marking passable cells TILE_LETHAL
; until hitting any solid/lethal terrain tile so floor/cannon stay untouched.
start_boss_beam:
  ld a, 1
  ld (boss_beam_active), a
  ld (boss_beam_dirty), a

  ld a, (boss_y)
  add a, BOSS_BEAM_TOP_OFF        ; Top arm row = boss_y + 1
  ld (boss_beam_top_row), a
  call fill_beam_collision        ; A = leftmost filled column (0..24)
  ld (boss_beam_top_col), a

  ld a, (boss_y)
  add a, BOSS_BEAM_BOT_OFF        ; Bottom arm row = boss_y + 6
  ld (boss_beam_bot_row), a
  call fill_beam_collision        ; A = leftmost filled column (0..24)
  ld (boss_beam_bot_col), a
  ret

; Deactivates both twin arm beams, clearing their TILE_LETHAL cells back to
; TILE_PASSABLE in collision_map and queuing VBlank VRAM erase.
stop_boss_beam:
  xor a
  ld (boss_beam_active), a
  ld a, 1
  ld (boss_beam_dirty), a

  ld a, (boss_beam_top_row)
  ld e, a
  ld a, (boss_beam_top_col)
  ld d, a
  call clear_beam_collision

  ld a, (boss_beam_bot_row)
  ld e, a
  ld a, (boss_beam_bot_col)
  ld d, a
  jp clear_beam_collision

; Scans left in collision_map on screen row A starting at (boss_x - 1) down to
; col 0, setting each TILE_PASSABLE cell to TILE_LETHAL and stopping at the
; first solid/lethal obstacle. Returns leftmost filled column in A (0..boss_x).
fill_beam_collision:
  ld e, a                         ; E = screen row
  ld a, (boss_x)
  ld d, a                         ; D = boss_x (first column to left is boss_x - 1)
  ld l, e                         ; HL = row * 32
  ld h, 0
  add hl, hl
  add hl, hl
  add hl, hl
  add hl, hl
  add hl, hl
  ld a, h
  add a, collision_map >> 8
  ld h, a                         ; HL = &collision_map[row][0]
  ld a, d                         ; Add boss_x -> HL = &collision_map[row][boss_x]
  add a, l
  ld l, a
  jr nc, .fill_beam_loop
  inc h
.fill_beam_loop:
  ld a, d                         ; Reached left edge (col 0 already filled)?
  or a
  ret z                           ; Yes -> leftmost col = 0
  dec hl                          ; Move 1 column left
  ld a, (hl)                      ; Inspect underlying tile flag
  or a                            ; TILE_PASSABLE ($00)?
  jr nz, .fill_beam_blocked       ; Hit solid floor/cannon -> stop before it!
  ld (hl), TILE_LETHAL            ; Mark beam cell lethal to player
  dec d                           ; Leftmost filled column moved left by 1
  jr .fill_beam_loop
.fill_beam_blocked:
  ld a, d                         ; Return leftmost filled column (D)
  ret

; Clears collision_map on row E across columns [D .. boss_x - 1] back to $00.
clear_beam_collision:
  ld a, (boss_x)
  sub d                           ; Count = boss_x - start_col
  ret z                           ; 0 tiles -> nothing to clear
  ret c
  ld b, a                         ; B = tile count to clear
  call calc_boss_grid_pos         ; HL = (E * 32) + D
  ld a, h
  add a, collision_map >> 8
  ld h, a                         ; HL = &collision_map[E][D]
  xor a                           ; TILE_PASSABLE ($00)
.clear_beam_cmap_loop:
  ld (hl), a
  inc hl
  djnz .clear_beam_cmap_loop
  ret

; Streams tile ID C ($8A or $00) to VRAM_PNT on row E across columns [D .. boss_x - 1].
; Must run under DI. Destroys: A, B, DE, HL (preserves C)
vram_fill_beam_row:
  ld a, (boss_x)
  sub d                           ; Count = boss_x - start_col
  ret z                           ; 0 tiles -> nothing to write
  ret c
  ld b, a                         ; B = tile count (1..24)
  call calc_boss_grid_pos         ; HL = (E * 32) + D
  ld a, h
  add a, VRAM_PNT >> 8
  ld h, a
  ex de, hl                       ; DE = VRAM_PNT address of (row E, col D)
  call set_vram_write_address     ; Latch VRAM write address once for whole beam
  ld a, c                         ; Tile ID ($8A or $00)
.vram_fill_beam_loop:
  out (VDP_DATA_PORT), a
  djnz .vram_fill_beam_loop
  ret
