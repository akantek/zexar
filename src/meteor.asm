; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Stage 2 Meteor Configuration ---
; Reserves just 2 contiguous VRAM_SPT slots (64 bytes: DARK_RED + RED) and
; streams the active 45-degree rotation from ROM during VBlank (~0.4 ms OTIR).
METEOR_VRAM_SPT:      equ VRAM_SPT + SPRITE_METEOR_ROT0_DARK_RED * 8 ; $3E80..$3EBF
METEOR_FRAME_BYTES:   equ 64                                         ; 2 x 32-byte 16x16 layers
METEOR_ANIM_DELAY:    equ 5                                          ; VBlanks per 45-deg step (~0.67s/rev)
METEOR_ANIM_FRAMES:   equ 8                                          ; 8 rotations (0..315 deg, 45 deg apart)

; --- Stage 2 Meteor Movement & Explosion Configuration ---
METEOR_COUNT:         equ 5                     ; 5 active meteors (Sprites 6..15)
METEOR_SAT_BASE:      equ sprite6_y             ; First meteor SAT entry (2 layers = 8 bytes each)
METEOR_SAT_STRIDE:    equ SAT_ENTRY_SIZE * 2    ; 8 bytes per 2-layer meteor
METEOR_START_Y:       equ 16                    ; Spawn / respawn screen Y coordinate
METEOR_RESPAWN_Y:     equ SCREEN_HEIGHT + 31    ; 192 + 31 = 223: respawn at METEOR_START_Y
METEOR_SPEED_X:       equ 1                     ; Horizontal speed (-1 px/frame, moving left)
METEOR_SPEED_Y_SLOW:  equ 1                     ; Slow vertical speed (+1 px/frame)
METEOR_SPEED_Y_MED:   equ 2                     ; Medium vertical speed (+2 px/frame)
METEOR_SPEED_Y_FAST:  equ 3                     ; Fast vertical speed (+3 px/frame)
METEOR_SPEED_Y_SUPER: equ 4                     ; Very fast vertical speed (+4 px/frame)
METEOR_HIT_X_OFF:     equ 1                     ; Hitbox left inset inside 16x16 sprite (art is centred)
METEOR_HIT_Y_OFF:     equ 1                     ; Hitbox top inset inside 16x16 sprite (art is centred)
METEOR_HIT_W:         equ 13                    ; Meteor collision hitbox width (px, covers X+1..X+13)
METEOR_HIT_H:         equ 13                    ; Meteor collision hitbox height (px, covers Y+1..Y+13)
METEOR_EXPLODE_PHASE: equ 20                    ; Frames per explosion sprite (20f frame 0 + 20f frame 1)
METEOR_EXPLODE_TOTAL: equ METEOR_EXPLODE_PHASE * 2 ; 40 frames total explosion duration
METEOR_STOP_SCROLL_COL: equ 32                  ; Stop respawning at Stage 2 midpoint (viewport centered on col 48)

; --- meteor_table Entry Layout (4 bytes per meteor) ---
METEOR_OFF_X:         equ 0                     ; SAT X (0..255; when EC=$80, screen X = X - 32)
METEOR_OFF_EC:        equ 1                     ; 0=normal, $80=Early Clock, 1=hidden (X <= -31)
METEOR_OFF_Y:         equ 2                     ; Logical screen Y (16..223; hidden when >= 192)
METEOR_OFF_EXPLODE:   equ 3                     ; 0=falling, 1..40=explode(respawn), $81..$A8=explode(perm), $FF=dead
METEOR_ENTRY_SIZE:    equ 4                     ; Bytes per meteor_table entry
METEOR_EC_HIDDEN:     equ 1                     ; Exited past X = -31: stay hidden until Y respawns
METEOR_EXPLODE_PERM_BIT:  equ 7                 ; Bit 7 set = killed by laser (never respawn)
METEOR_EXPLODE_PERM_MASK: equ $80               ; Mask for permanent explosion countdown
METEOR_STATE_DEAD:    equ $FF                   ; Permanently destroyed (stays hidden off-screen)


; ==============================================================================
; Routine:      reset_meteor_state
; Description:  Resets the Stage 2 meteor rotation state to frame 0 (0 deg),
;               queues an initial VBlank upload so VRAM_SPT starts on rot0, and
;               initializes all METEOR_COUNT entries in meteor_table to their
;               starting positions (meteor_cfg_table[i].start_x, METEOR_START_Y)
;               with explode_timer = 0.
; Outputs:      enemy_anim_timer, meteor_frame, meteor_dirty, meteor_table
; Destroys:     A, B, DE, HL
; ==============================================================================
reset_meteor_state:
  ld a, METEOR_ANIM_DELAY         ; Frames before first 45-deg rotation step
  ld (enemy_anim_timer), a
  xor a                           ; A = 0 (rot0 = 0 deg)
  ld (meteor_frame), a
  ld a, 1                         ; Queue VBlank upload of rot0 into VRAM_SPT
  ld (meteor_dirty), a

  ld hl, meteor_table             ; Destination: per-meteor state table
  ld de, meteor_cfg_table         ; Source: (start_x, speed_y) for each meteor
  ld b, METEOR_COUNT              ; Number of meteors to initialize
.reset_meteor_loop:
  ld a, (de)                      ; Load meteor start X
  ld (hl), a                      ; METEOR_OFF_X = start_x
  inc hl
  xor a                           ; A = 0
  ld (hl), a                      ; METEOR_OFF_EC = 0 (normal X, Early Clock off)
  inc hl
  ld (hl), METEOR_START_Y         ; METEOR_OFF_Y = 16
  inc hl
  ld (hl), a                      ; METEOR_OFF_EXPLODE = 0 (falling normally)
  inc hl
  inc de                          ; Skip speed_y to next meteor's start X
  inc de
  djnz .reset_meteor_loop
  ret                             ; Return to caller


; ==============================================================================
; Routine:      update_meteor
; Description:  1) Advances the shared 8-frame (45-deg) meteor rotation timer
;                  via tick_meteor_rotation.
;               2) Updates all METEOR_COUNT meteors in meteor_table, dispatching
;                  each to update_meteor_exploding or update_meteor_falling.
; Inputs:       enemy_anim_timer, meteor_frame, meteor_table
; Outputs:      Updates meteor_frame, meteor_dirty, meteor_table, and
;               Sprites 6..15 in shadow_sat
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
update_meteor:
  call tick_meteor_rotation       ; Advance shared 8-frame 45-deg spin timer

  ld ix, meteor_table             ; IX = &meteor_table[0] (+4 bytes per meteor)
  ld hl, METEOR_SAT_BASE          ; HL = &sprite6_y (+8 bytes per 2-layer meteor)
  ld de, meteor_cfg_table         ; DE = &meteor_cfg_table[0] (start_x, speed_y)
  ld b, METEOR_COUNT              ; Loop over all active meteors

.update_meteor_loop:
  ld a, (de)                      ; Load this meteor's start X
  ld c, a                         ; Save start X in C for respawn
  inc de                          ; DE -> this meteor's speed_y

  ld a, (ix + METEOR_OFF_EXPLODE) ; 0=falling, 1..40/$81..$A8=exploding, $FF=dead
  or a
  jr z, .update_meteor_do_fall
  call update_meteor_exploding    ; Tick explosion, die, or respawn (HL += 8)
  jr .update_meteor_next

.update_meteor_do_fall:
  call update_meteor_falling      ; Step Y/X, test solid hit, sync SAT (HL += 8)

.update_meteor_next:
  inc de                          ; Advance past speed_y to next meteor's start X
  inc ix                          ; Advance IX by METEOR_ENTRY_SIZE (4 bytes)
  inc ix
  inc ix
  inc ix
  djnz .update_meteor_loop        ; Repeat for remaining meteors
  ret                             ; Return to caller


; ==============================================================================
; Internal Helper: tick_meteor_rotation
; Description:  Counts down enemy_anim_timer; when it hits 0, reloads
;               METEOR_ANIM_DELAY, advances meteor_frame (0..7), and sets
;               meteor_dirty = 1 for VBlank pattern streaming.
; Destroys:     A, HL
; ==============================================================================
tick_meteor_rotation:
  ld hl, enemy_anim_timer         ; Countdown until next 45-deg step
  dec (hl)                        ; Tick 1 VBlank
  ret nz                          ; Not time to rotate yet -> fast exit
  ld (hl), METEOR_ANIM_DELAY      ; Reload step delay

  ld a, (meteor_frame)            ; Advance rotation index 0..7
  inc a
  and METEOR_ANIM_FRAMES - 1      ; Wrap 0..7 (8 angles, 45 deg apart)
  ld (meteor_frame), a
  ld a, 1                         ; Request 64-byte VRAM_SPT upload in VBlank
  ld (meteor_dirty), a
  ret


; ==============================================================================
; Internal Helper: update_meteor_exploding
; Description:  Handles dead ($FF) and exploding (1..40 or $81..$A8) meteors:
;               ticks the 40-frame countdown, switches to explosion frame 1 at
;               20 frames left, and either hides permanently (laser kill or past
;               Stage 2 midpoint) or respawns at (C, METEOR_START_Y).
; Inputs:       A = (ix + METEOR_OFF_EXPLODE) (!= 0), C = start_x,
;               IX = meteor entry, HL = SAT Layer 0 Y, DE = &speed_y (preserved)
; Outputs:      Advances HL by +8; preserves B, DE, IX
; ==============================================================================
update_meteor_exploding:
  cp METEOR_STATE_DEAD            ; Permanently destroyed ($FF)?
  jp z, advance_meteor_sat        ; Yes -> stay hidden off-screen forever

  dec a                           ; Tick countdown while keeping bit 7 (permanent flag)
  ld (ix + METEOR_OFF_EXPLODE), a
  and $7F                         ; Extract remaining frames (39..0)
  jr z, .meteor_explode_done      ; Finished all 40 frames -> respawn or die permanently

  cp METEOR_EXPLODE_PHASE         ; Reached 20 frames left -> switch to frame 1?
  jp nz, advance_meteor_sat       ; Still in same phase -> keep SAT untouched

  ; Switch SAT patterns from explosion frame 0 to explosion frame 1
  inc hl                          ; -> Layer 0 X
  inc hl                          ; -> Layer 0 Pattern
  ld (hl), SPRITE_METEOR_EXPLOSION_1_DARK_RED
  inc hl                          ; -> Layer 0 Color
  inc hl                          ; -> Layer 1 Y
  inc hl                          ; -> Layer 1 X
  inc hl                          ; -> Layer 1 Pattern
  ld (hl), SPRITE_METEOR_EXPLOSION_1_YELLOW
  inc hl                          ; -> Layer 1 Color
  inc hl                          ; -> Next meteor's Layer 0 Y (+8 bytes total)
  ret

.meteor_explode_done:
  bit METEOR_EXPLODE_PERM_BIT, (ix + METEOR_OFF_EXPLODE) ; Killed by player laser?
  jr nz, meteor_die               ; Yes -> never reappear!
  ld a, (scroll_col)              ; Solid-tile explosion: still before Stage 2 midpoint?
  cp METEOR_STOP_SCROLL_COL
  jr c, meteor_respawn            ; Yes -> respawn at top!

; Shared tail entry (JP target from update_meteor_exploding / update_meteor_falling):
; marks the meteor permanently dead and hides its SAT pair. Inputs: IX, HL (SAT).
meteor_die:
  ld (ix + METEOR_OFF_EXPLODE), METEOR_STATE_DEAD ; Mark permanently destroyed
  jp hide_meteor_sat              ; Hide both SAT layers off-screen (192)

; Shared tail entry (JP target from update_meteor_exploding / update_meteor_falling):
; resets the meteor to (C = start_x, METEOR_START_Y) and redraws it. Inputs: C, IX, HL.
meteor_respawn:
  ld (ix + METEOR_OFF_X), c       ; Respawn at this meteor's start X
  xor a                           ; Clear Early Clock / hidden state & explode timer
  ld (ix + METEOR_OFF_EC), a
  ld (ix + METEOR_OFF_EXPLODE), a
  ld (ix + METEOR_OFF_Y), METEOR_START_Y ; Respawn at Y = 16
  jr draw_meteor_normal_sat       ; Sync SAT with normal meteor patterns


; ==============================================================================
; Internal Helper: update_meteor_falling
; Description:  Advances a falling meteor by (-1, +speed_y), checks solid-tile
;               collision (starting a respawnable 40-frame explosion on hit),
;               handles Early Clock / bottom hiding, and respawns (or dies past
;               Stage 2 midpoint) once Y >= METEOR_RESPAWN_Y.
; Inputs:       C = start_x, IX = meteor entry, HL = SAT Layer 0 Y,
;               DE = &speed_y (preserved)
; Outputs:      Advances HL by +8; preserves B, DE, IX
; ==============================================================================
update_meteor_falling:
  ld a, (de)                      ; A = per-meteor speed_y (+1..+4)
  add a, (ix + METEOR_OFF_Y)      ; Y += speed_y
  cp METEOR_RESPAWN_Y             ; Reached HEIGHT + 31 (223)?
  jr c, .meteor_y_ok              ; Still < 223 -> keep falling

  ld a, (scroll_col)              ; Still before Stage 2 midpoint?
  cp METEOR_STOP_SCROLL_COL
  jr nc, meteor_die               ; Past midpoint -> hide permanently instead of respawning
  jr meteor_respawn               ; Respawn at (start_x, METEOR_START_Y)

.meteor_y_ok:
  ld (ix + METEOR_OFF_Y), a       ; Store updated logical Y
  call step_meteor_x              ; Step X -= 1 (with Early Clock down to -31)

  ; Onscreen normal X: check if meteor hit a TILE_SOLID tile
  ld a, (ix + METEOR_OFF_EC)
  or a                            ; Early Clock or hidden?
  jr nz, draw_meteor_normal_sat   ; Skip tile collision when off left edge
  ld a, (ix + METEOR_OFF_Y)
  cp SCREEN_HEIGHT                ; Still inside visible screen?
  jr nc, draw_meteor_normal_sat   ; Off bottom -> hide without tile check

  push hl                         ; Preserve SAT pointer
  push de                         ; Preserve meteor_cfg_table pointer
  call check_meteor_solid_hit     ; NZ = hit TILE_SOLID
  pop de
  pop hl
  jr z, draw_meteor_normal_sat    ; No solid hit -> draw normal falling meteor

  ; Solid Tile Hit: start respawnable 40-frame explosion at impact (X, Y)
  ld (ix + METEOR_OFF_EXPLODE), METEOR_EXPLODE_TOTAL
  push de                         ; Preserve meteor_cfg_table pointer
  ld d, SPRITE_METEOR_EXPLOSION_0_DARK_RED
  ld e, SPRITE_METEOR_EXPLOSION_0_YELLOW
  call write_meteor_sat           ; Write impact SAT with explosion frame 0 (HL += 8)
  pop de
  ret

draw_meteor_normal_sat:
  ld a, (ix + METEOR_OFF_EC)
  cp METEOR_EC_HIDDEN             ; Hidden past X = -31?
  jr z, hide_meteor_sat
  ld a, (ix + METEOR_OFF_Y)
  cp SCREEN_HEIGHT                ; Off bottom of screen (Y >= 192)?
  jr nc, hide_meteor_sat

  push de                         ; Preserve meteor_cfg_table pointer
  ld d, SPRITE_METEOR_ROT0_DARK_RED
  ld e, SPRITE_METEOR_ROT0_RED
  call write_meteor_sat           ; Write visible meteor SAT (HL += 8)
  pop de
  ret


; ==============================================================================
; Internal Helper: step_meteor_x
; Description:  Steps meteor X left by METEOR_SPEED_X (1 px/frame), enabling
;               MSX1 Early Clock ($80) when crossing X = 0 -> -1 and setting
;               METEOR_EC_HIDDEN once X reaches -31 (SAT X <= 1).
; Inputs:       IX = meteor entry
; Destroys:     A (preserves BC, DE, HL, IX)
; ==============================================================================
step_meteor_x:
  ld a, (ix + METEOR_OFF_EC)      ; 0 = normal, $80 = Early Clock, 1 = hidden
  cp METEOR_EC_HIDDEN             ; Already reached -31?
  ret z                           ; Stay hidden until Y reaches HEIGHT + 31

  or a                            ; Early Clock already active ($80)?
  jr nz, .step_meteor_x_ec

  ld a, (ix + METEOR_OFF_X)       ; Normal X (0..255)
  or a                            ; At X = 0?
  jr z, .step_meteor_enter_ec     ; Crossing 0 -> -1: enable Early Clock
  sub METEOR_SPEED_X              ; X -= 1
  ld (ix + METEOR_OFF_X), a
  ret

.step_meteor_enter_ec:
  ld (ix + METEOR_OFF_EC), SPRITE_EC_MASK ; Early Clock ON ($80)
  ld (ix + METEOR_OFF_X), 31      ; SAT X = 31 -> screen X = 31 - 32 = -1
  ret

.step_meteor_x_ec:
  ld a, (ix + METEOR_OFF_X)
  sub METEOR_SPEED_X              ; Step left inside Early Clock
  ld (ix + METEOR_OFF_X), a
  cp 2                            ; Reached SAT X <= 1 (screen X <= -31)?
  ret nc                          ; Still >= -30 -> keep sliding off left edge
  ld (ix + METEOR_OFF_EC), METEOR_EC_HIDDEN ; Achieved -31 -> hide meteor
  ret


; ==============================================================================
; Internal Helpers: write_meteor_sat / hide_meteor_sat / advance_meteor_sat
; Description:  SAT update helpers for one 2-layer meteor entry (8 bytes).
;               Each returns with HL advanced by +METEOR_SAT_STRIDE (8) and
;               preserves B and IX.
;   write_meteor_sat:   Writes (Y-1, X, D, EC|DARK_RED) and (Y-1, X, E, EC|YELLOW)
;   hide_meteor_sat:    Writes SPRITE_OFFSCREEN_Y (192) to both layers (preserves DE)
;   advance_meteor_sat: Skips 8 bytes without modifying SAT (preserves DE)
; ==============================================================================
write_meteor_sat:
  ld a, (ix + METEOR_OFF_Y)
  sub SPRITE_Y_BIAS               ; A = SAT Y (Y - 1)
  ld c, a                         ; Save SAT Y in C
  ld (hl), c                      ; Layer 0 Y
  inc hl
  ld a, (ix + METEOR_OFF_X)
  ld (hl), a                      ; Layer 0 X
  inc hl
  ld (hl), d                      ; Layer 0 Pattern
  inc hl
  ld a, (ix + METEOR_OFF_EC)      ; 0 or $80 (Early Clock bit)
  or DARK_RED                     ; Layer 0 Color | EC
  ld (hl), a
  inc hl                          ; -> Layer 1 Y
  ld (hl), c                      ; Layer 1 Y
  inc hl
  ld a, (ix + METEOR_OFF_X)
  ld (hl), a                      ; Layer 1 X
  inc hl
  ld (hl), e                      ; Layer 1 Pattern
  inc hl
  ld a, (ix + METEOR_OFF_EC)      ; 0 or $80 (Early Clock bit)
  or YELLOW                       ; Layer 1 Color | EC
  ld (hl), a
  inc hl                          ; -> Next meteor's Layer 0 Y (+8 bytes total)
  ret

hide_meteor_sat:
  push de                         ; Preserve caller's DE
  ld (hl), SPRITE_OFFSCREEN_Y     ; Hide Layer 0 safely off-screen (192, never $D0)
  ld de, SAT_ENTRY_SIZE           ; +4 -> Layer 1 Y
  add hl, de
  ld (hl), SPRITE_OFFSCREEN_Y     ; Hide Layer 1 safely off-screen
  add hl, de                      ; +4 -> Next meteor's Layer 0 Y (+8 bytes total)
  pop de                          ; Restore caller's DE
  ret

advance_meteor_sat:
  push de                         ; Preserve caller's DE
  ld de, METEOR_SAT_STRIDE        ; +8 bytes -> next meteor's Layer 0 Y
  add hl, de
  pop de                          ; Restore caller's DE
  ret


; ==============================================================================
; Internal Helper: check_meteor_solid_hit
; Description:  Samples 3 leading points on the falling meteor at (ix+X, ix+Y)
;               against collision_map: bottom-center (X+7, Y+12), bottom-left
;               (X+3, Y+11), and mid-left (X+2, Y+7). Returns NZ if any sample
;               point lands on a TILE_SOLID cell, Z otherwise.
; Inputs:       IX = &meteor_table[i] (normal onscreen X, Y < SCREEN_HEIGHT)
; Outputs:      Z = clear, NZ = hit TILE_SOLID
; Destroys:     A, DE, HL (BC and IX preserved)
; ==============================================================================
check_meteor_solid_hit:
  ; Sample 1: bottom-center (X + 7, Y + 12)
  ld a, (ix + METEOR_OFF_X)
  add a, 7
  jr c, .meteor_chk_p2            ; Wrapped past right edge -> skip
  ld d, a
  ld a, (ix + METEOR_OFF_Y)
  add a, 12
  cp SCREEN_HEIGHT                ; Past bottom of screen -> skip
  jr nc, .meteor_chk_p2
  ld e, a
  call is_pixel_solid             ; A = collision_map flag (BC, DE preserved)
  cp TILE_SOLID
  jr z, .meteor_hit_solid

.meteor_chk_p2:
  ; Sample 2: bottom-left (X + 3, Y + 11)
  ld a, (ix + METEOR_OFF_X)
  add a, 3
  jr c, .meteor_chk_p3
  ld d, a
  ld a, (ix + METEOR_OFF_Y)
  add a, 11
  cp SCREEN_HEIGHT
  jr nc, .meteor_chk_p3
  ld e, a
  call is_pixel_solid
  cp TILE_SOLID
  jr z, .meteor_hit_solid

.meteor_chk_p3:
  ; Sample 3: mid-left (X + 2, Y + 7)
  ld a, (ix + METEOR_OFF_X)
  add a, 2
  jr c, .meteor_no_hit
  ld d, a
  ld a, (ix + METEOR_OFF_Y)
  add a, 7
  cp SCREEN_HEIGHT
  jr nc, .meteor_no_hit
  ld e, a
  call is_pixel_solid
  cp TILE_SOLID
  jr z, .meteor_hit_solid

.meteor_no_hit:
  xor a                           ; Set Z flag (clear)
  ret

.meteor_hit_solid:
  ld a, 1
  or a                            ; Clear Z flag (NZ = solid tile hit!)
  ret


; ==============================================================================
; Routine:      check_player_meteor_collision
; Description:  Tests AABB overlap between the active player hitbox (robot
;               16x16 or spaceship 16x7 via get_player_hitbox) and all
;               METEOR_COUNT active falling meteors (13x13, handling MSX1
;               Early Clock near the left edge). Skips exploding or off-screen
;               meteors.
; Outputs:      Z flag = Set (Z) if clear, Clear (NZ) if player hit a meteor
;               A      = Collided meteor index (0..METEOR_COUNT-1) when NZ; 0 when Z
; Destroys:     A, BC, DE, HL, IX
; ==============================================================================
check_player_meteor_collision:
  call get_player_hitbox          ; D = px, E = py, C = player height (16 or 7)

  ld ix, meteor_table             ; IX = &meteor_table[0] (+4 bytes per meteor)
  ld b, METEOR_COUNT              ; Number of meteors to test

.player_meteor_loop:
  ; Only active onscreen falling meteors can hurt the player
  ld a, (ix + METEOR_OFF_EXPLODE)
  or a
  jr nz, .player_meteor_next      ; Already exploding -> skip

  ld a, (ix + METEOR_OFF_EC)
  cp METEOR_EC_HIDDEN             ; Hidden past X = -31?
  jr z, .player_meteor_next       ; Yes -> skip

  ld a, (ix + METEOR_OFF_Y)
  cp SCREEN_HEIGHT                ; Hidden off bottom (Y >= 192)?
  jr nc, .player_meteor_next      ; Yes -> skip
  add a, METEOR_HIT_Y_OFF         ; A = my = hitbox top (Y + 1, max 192)

  ; Vertical Overlap Check: compare A (my) vs E (py)
  sub e                           ; A = my - py (C set if my < py, player below)
  jr c, .player_meteor_below
  cp c                            ; my >= py: overlap iff (my - py) < player height C
  jr nc, .player_meteor_next
  jr .player_meteor_check_x

.player_meteor_below:
  neg                             ; A = py - my
  cp METEOR_HIT_H                 ; Overlap iff (py - my) < METEOR_HIT_H (13)
  jr nc, .player_meteor_next

  ; Horizontal Overlap Check (handles normal X and Early Clock X < 0)
.player_meteor_check_x:
  ld a, (ix + METEOR_OFF_EC)
  or a                            ; Early Clock active ($80)?
  jr nz, .player_meteor_check_x_ec

  ld a, (ix + METEOR_OFF_X)       ; Normal meteor sprite X
  add a, METEOR_HIT_X_OFF         ; A = mx = hitbox left (X + 1)
  jr c, .player_meteor_next       ; Hitbox starts past X = 255 -> no overlap
  sub d                           ; A = mx - px (C set if mx < px, player right)
  jr c, .player_meteor_right
  cp PLAYER_HIT_W                 ; mx >= px: overlap iff (mx - px) < PLAYER_HIT_W (16)
  jr nc, .player_meteor_next
  jr .player_meteor_hit

.player_meteor_right:
  neg                             ; A = px - mx
  cp METEOR_HIT_W                 ; Overlap iff (px - mx) < METEOR_HIT_W (13)
  jr nc, .player_meteor_next
  jr .player_meteor_hit

.player_meteor_check_x_ec:
  ; Early Clock: hitbox right edge = sat_x - 32 + X_OFF + W = sat_x - 18
  ld a, (ix + METEOR_OFF_X)
  sub 32 - METEOR_HIT_X_OFF - METEOR_HIT_W ; A = visible right edge (> 0 iff no borrow & nonzero)
  jr c, .player_meteor_next       ; Fully left of X = 0 -> no overlap
  jr z, .player_meteor_next       ; Right edge at 0 -> no overlap
  cp d                            ; Overlap iff px (D) < right_edge (A) -> A > D
  jr z, .player_meteor_next       ; px == right_edge -> no overlap
  jr c, .player_meteor_next       ; right_edge < px -> no overlap

.player_meteor_hit:
  ld a, METEOR_COUNT              ; Compute collided meteor index (0..METEOR_COUNT-1)
  sub b
  ld e, a                         ; Save index across flag-setting OR
  or 1                            ; Force NZ (collision!)
  ld a, e                         ; Restore A = meteor index (NZ preserved)
  ret

.player_meteor_next:
  inc ix                          ; Advance IX by METEOR_ENTRY_SIZE (4 bytes)
  inc ix
  inc ix
  inc ix
  djnz .player_meteor_loop

  xor a                           ; No collision -> set Z flag
  ret


; ==============================================================================
; Routine:      check_laser_meteor_collision
; Description:  Tests AABB overlap between a 5x2 player laser at (D=X, E=SAT_Y)
;               and all METEOR_COUNT active falling meteors (13x13, handling
;               MSX1 Early Clock). Skips exploding and dead meteors.
; Inputs:       D = Laser X coordinate (0..255)
;               E = Laser SAT Y coordinate (actual_y - 1)
; Outputs:      Z flag = Set (Z) if clear, Clear (NZ) if laser hit a meteor
;               A      = Hit meteor index (0..METEOR_COUNT-1) when NZ; 0 when Z
; Destroys:     A, E, HL, IX (BC and D preserved)
; ==============================================================================
check_laser_meteor_collision:
  push bc                         ; Preserve caller's BC (move_player_lasers loop)
  inc e                           ; Convert laser SAT Y to screen Y (0..191)
  ld ix, meteor_table             ; IX = &meteor_table[0] (+4 bytes per meteor)
  ld b, METEOR_COUNT              ; Remaining meteors to test
  ld c, 0                         ; C = current meteor index (0..METEOR_COUNT-1)

.laser_meteor_loop:
  ld a, (ix + METEOR_OFF_EXPLODE)
  or a
  jr nz, .laser_meteor_next       ; Exploding or dead ($FF) -> skip

  ld a, (ix + METEOR_OFF_EC)
  cp METEOR_EC_HIDDEN             ; Hidden past X = -31?
  jr z, .laser_meteor_next

  ld a, (ix + METEOR_OFF_Y)
  cp SCREEN_HEIGHT                ; Hidden off bottom (Y >= 192)?
  jr nc, .laser_meteor_next
  add a, METEOR_HIT_Y_OFF         ; A = my = hitbox top (Y + 1, max 192)

  ; Vertical Overlap Check: compare A (my) vs E (ly)
  sub e                           ; A = my - ly (C set if my < ly, laser below)
  jr c, .laser_meteor_below
  cp LASER_HIT_H                  ; my >= ly: overlap iff (my - ly) < 2
  jr nc, .laser_meteor_next
  jr .laser_meteor_check_x

.laser_meteor_below:
  neg                             ; A = ly - my
  cp METEOR_HIT_H                 ; Overlap iff (ly - my) < METEOR_HIT_H (13)
  jr nc, .laser_meteor_next

  ; Horizontal Overlap Check (normal X or Early Clock X < 0)
.laser_meteor_check_x:
  ld a, (ix + METEOR_OFF_EC)
  or a                            ; Early Clock active ($80)?
  jr nz, .laser_meteor_check_x_ec

  ld a, (ix + METEOR_OFF_X)       ; Normal meteor sprite X
  add a, METEOR_HIT_X_OFF         ; A = mx = hitbox left (X + 1)
  jr c, .laser_meteor_next        ; Hitbox starts past X = 255 -> no overlap
  sub d                           ; A = mx - lx (C set if mx < lx, laser right)
  jr c, .laser_meteor_right
  cp LASER_HIT_W                  ; mx >= lx: overlap iff (mx - lx) < 5
  jr nc, .laser_meteor_next
  jr .laser_meteor_hit

.laser_meteor_right:
  neg                             ; A = lx - mx
  cp METEOR_HIT_W                 ; Overlap iff (lx - mx) < METEOR_HIT_W (13)
  jr nc, .laser_meteor_next
  jr .laser_meteor_hit

.laser_meteor_check_x_ec:
  ; Early Clock: hitbox right edge = sat_x - 32 + X_OFF + W = sat_x - 18
  ld a, (ix + METEOR_OFF_X)
  sub 32 - METEOR_HIT_X_OFF - METEOR_HIT_W ; Visible right edge (> 0 iff no borrow & nonzero)
  jr c, .laser_meteor_next
  jr z, .laser_meteor_next
  cp d                            ; Overlap iff lx (D) < right_edge (A) -> A > D
  jr z, .laser_meteor_next
  jr c, .laser_meteor_next

.laser_meteor_hit:
  ld a, c                         ; A = hit meteor index (0..METEOR_COUNT-1)
  or 1                            ; Force NZ (collision!)
  ld a, c                         ; Restore A = meteor index (NZ preserved)
  pop bc                          ; Restore caller's BC (flags preserved)
  ret

.laser_meteor_next:
  inc ix                          ; Advance IX by METEOR_ENTRY_SIZE (4 bytes)
  inc ix
  inc ix
  inc ix
  inc c                           ; Next meteor index
  djnz .laser_meteor_loop

  xor a                           ; No hit -> set Z flag
  pop bc                          ; Restore caller's BC (Z flag preserved)
  ret


; ==============================================================================
; Routine:      hit_meteor
; Description:  Called when a player laser hits meteor index A: triggers the
;               40-frame 2-phase permanent explosion (bit 7 set so the meteor
;               never respawns) and awards SCORE_METEOR_POINTS (+20 BCD pts).
; Inputs:       A = Meteor index (0..METEOR_COUNT-1)
; Outputs:      Starts permanent explosion on meteor A & adds +20 to score
; Destroys:     A, DE, HL (BC preserved)
; ==============================================================================
hit_meteor:
  ld e, METEOR_EXPLODE_TOTAL | METEOR_EXPLODE_PERM_MASK ; Permanent (never respawn)
  call start_meteor_explosion     ; Start 20+20f explosion (preserves BC)
  ld a, SCORE_METEOR_POINTS       ; +20 points (packed BCD)
  jp add_score                    ; Update score/hiscore & return (BC preserved)


; ==============================================================================
; Routine:      check_stage2_laser_hit
; Description:  Per-stage laser sprite-hit callback for Stage 2 (registered in
;               laser_hit_handler). Tests laser (D=X, E=SAT Y) against active
;               falling meteors; on hit, permanently explodes the meteor
;               (+20 pts) and returns NZ so move_player_lasers despawns the bolt.
; Inputs:       D = Laser X coordinate (0..255)
;               E = Laser SAT Y coordinate (actual_y - 1)
; Outputs:      Z flag = Set (Z) if miss, Clear (NZ) if meteor hit
; Destroys:     A, DE, HL, IX (BC preserved)
; ==============================================================================
check_stage2_laser_hit:
  call check_laser_meteor_collision ; Hit any meteor? (preserves BC; A = idx if NZ)
  ret z                             ; No hit -> return Z
  call hit_meteor                   ; Permanent explosion & +20 pts (preserves BC)
  or 1                              ; Force NZ so caller despawns the laser
  ret                               ; Return NZ


; ==============================================================================
; Routine:      explode_meteor
; Description:  Triggers the 40-frame 2-phase explosion (20f frame 0 + 20f
;               frame 1) on meteor index A (0..METEOR_COUNT-1), setting its
;               explode_timer and switching its 2-layer SAT patterns to
;               meteor_explosion_0 at its current position.
; Inputs:       A = Meteor index (0..METEOR_COUNT-1)
; Outputs:      Updates meteor_table[A].explode_timer and SAT patterns
; Destroys:     A, DE, HL (BC preserved)
; ==============================================================================
explode_meteor:
  ld e, METEOR_EXPLODE_TOTAL      ; Respawnable explosion (bit 7 = 0)
start_meteor_explosion:
  push bc                         ; Preserve BC for move_player_lasers callers
  ; Point HL to &meteor_table[A].explode_timer (offset = A * 4 + 3)
  ld b, e                         ; Save initial explode_timer byte in B
  add a, a                        ; * 2
  add a, a                        ; * 4 (METEOR_ENTRY_SIZE)
  ld c, a                         ; Save idx * 4 in C
  add a, METEOR_OFF_EXPLODE       ; + 3 -> explode_timer offset
  ld l, a
  ld h, 0
  ld de, meteor_table
  add hl, de
  ld (hl), b                      ; Store 40 (respawnable) or $A8 (permanent)

  ; Point HL to meteor A's SAT pair: METEOR_SAT_BASE + (idx * 8)
  ld a, c                         ; A = idx * 4
  add a, a                        ; A = idx * 8 (METEOR_SAT_STRIDE)
  ld e, a
  ld d, 0
  ld hl, METEOR_SAT_BASE
  add hl, de                      ; HL = &layer0_y
  inc hl                          ; -> layer0_x
  inc hl                          ; -> layer0_pat
  ld (hl), SPRITE_METEOR_EXPLOSION_0_DARK_RED
  inc hl                          ; -> layer0_color
  inc hl                          ; -> layer1_y
  inc hl                          ; -> layer1_x
  inc hl                          ; -> layer1_pat
  ld (hl), SPRITE_METEOR_EXPLOSION_0_YELLOW
  pop bc                          ; Restore caller's BC
  ret


; ==============================================================================
; Routine:      draw_meteor_pattern
; Description:  Streams the 64-byte (DARK_RED + RED) 16x16 sprite pattern pair
;               for meteor_frame from ROM (meteor_sprites.asm) into
;               METEOR_VRAM_SPT ($3E80) via one flat OTIR (~0.4 ms).
;               Call during VBlank only.
; Inputs:       meteor_frame (0..7)
; Outputs:      Clears meteor_dirty; updates 2 sprite slots in VRAM_SPT
; Destroys:     A, BC, DE, HL
; ==============================================================================
draw_meteor_pattern:
  xor a
  ld (meteor_dirty), a            ; Clear dirty flag

  ld a, (meteor_frame)            ; Look up ROM pattern pointer for frame 0..7
  add a, a                        ; A = frame * 2 (2 bytes per table pointer)
  ld e, a
  ld d, 0
  ld hl, meteor_pattern_table
  add hl, de                      ; HL = &meteor_pattern_table[meteor_frame]
  ld e, (hl)                      ; Low byte of ROM pattern address
  inc hl
  ld d, (hl)                      ; High byte of ROM pattern address
  ex de, hl                       ; HL = source 64-byte pattern block in ROM

  ld de, METEOR_VRAM_SPT          ; Destination: 2 meteor slots in VRAM_SPT ($3E80)
  ld b, METEOR_FRAME_BYTES        ; 64 bytes (32B dark_red + 32B red)
  ld c, VDP_DATA_PORT             ; VDP data port ($98)

  di                              ; Protect VDP address latch & OTIR burst
  call set_vram_write_address     ; Latch METEOR_VRAM_SPT (preserves BC, DE, HL)
  otir                            ; Stream 64 bytes ROM -> VRAM (~0.4 ms)
  ei                              ; Re-enable interrupts
  ret                             ; Return to caller


; Per-meteor config table: (start_x, speed_y) — 2 slow (+1), 1 med (+2), 1 fast (+3), 1 super (+4)
meteor_cfg_table:
  defb STAGE2_METEOR0_START_X, METEOR_SPEED_Y_SUPER ; Meteor 0: X = 200, Y += 4/frame
  defb STAGE2_METEOR1_START_X, METEOR_SPEED_Y_FAST  ; Meteor 1: X = 150, Y += 3/frame
  defb STAGE2_METEOR2_START_X, METEOR_SPEED_Y_SLOW  ; Meteor 2: X = 115, Y += 1/frame
  defb STAGE2_METEOR3_START_X, METEOR_SPEED_Y_SLOW  ; Meteor 3: X = 240, Y += 1/frame
  defb STAGE2_METEOR4_START_X, METEOR_SPEED_Y_MED   ; Meteor 4: X = 95,  Y += 2/frame

; 8-frame (45 deg CCW) ROM pattern table; each entry is 64 contiguous bytes (dark_red + red)
meteor_pattern_table:
  defw _meteor_stream_rot0_dark_red_pattern ;   0 deg
  defw _meteor_stream_rot1_dark_red_pattern ;  45 deg
  defw _meteor_stream_rot2_dark_red_pattern ;  90 deg
  defw _meteor_stream_rot3_dark_red_pattern ; 135 deg
  defw _meteor_stream_rot4_dark_red_pattern ; 180 deg
  defw _meteor_stream_rot5_dark_red_pattern ; 225 deg
  defw _meteor_stream_rot6_dark_red_pattern ; 270 deg
  defw _meteor_stream_rot7_dark_red_pattern ; 315 deg
