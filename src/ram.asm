; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; ==============================================================================
; RAM VARIABLES
; ==============================================================================

; --- System & Main Loop ---
old_htimi:              equ $C000                       ; 5 Bytes ($C000-$C004; $C005-$C009 reserved)
vsync_flag:             equ $C00A                       ; 1 Byte
frame_count:            equ vsync_flag + 1              ; 1 Byte
game_state:             equ frame_count + 1             ; 1 Byte (0=INTRO, 1=GAME_OVER, 2=STAGE1, 3=WON, 4=STAGE2)

; --- Player & Intro State ---
player_anim_frame:      equ game_state + 1              ; 1 Byte (walk counter 0..47; /8 selects ZEXAR1,2,3,4,3,2)
player_state:           equ player_anim_frame + 1       ; 1 Byte (0=robot, 1=to_ship, 2=spaceship, 3=to_robot)
player_transform_timer: equ player_state + 1            ; 1 Byte (frame counter during transformation)
prev_keys:              equ player_transform_timer + 1  ; 1 Byte (previous frame keypad state for edge detect)

; --- Intro Screen ---
push_fire_timer:        equ prev_keys + 1               ; 1 Byte (frames since last "PUSH FIRE" blink toggle)
push_fire_visible:      equ push_fire_timer + 1         ; 1 Byte (0 = hidden, 1 = shown)
push_fire_dirty:        equ push_fire_visible + 1       ; 1 Byte (1 = redraw text during next VBlank)
push_fire_blink_rate:   equ push_fire_dirty + 1         ; 1 Byte (blink period: 90 idle, 10 after Space)
intro_exit_timer:       equ push_fire_blink_rate + 1    ; 1 Byte (countdown frames after Space before stage1)
title_shimmer_pos:      equ intro_exit_timer + 1        ; 1 Byte (diagonal glint step: 0..11 sweep, 12..47 pause)
title_shimmer_timer:    equ title_shimmer_pos + 1       ; 1 Byte (frame divider for title shimmer speed)
title_shimmer_dirty:    equ title_shimmer_timer + 1     ; 1 Byte (bit 0 = update Bank 0, bit 1 = update Bank 1)

; --- Player Input, Lasers, Jump & Audio ---
player_min_y:           equ title_shimmer_dirty + 1     ; 1 Byte (top screen Y clamp for move_player)
curr_keys:              equ player_min_y + 1            ; 1 Byte (current frame keypad state from poll_keypad)
player_laser_active:    equ curr_keys + 1               ; 4 Bytes: laser 0..3 state (0=idle, 1=right, 2=left)
player_laser_cooldown:  equ player_laser_active + 4     ; 1 Byte (frames left before next shot while a laser is visible)
laser_hit_handler:      equ player_laser_cooldown + 1   ; 2 Bytes: per-stage laser sprite-hit callback (0 = none)
boss_hooks_ptr:         equ laser_hit_handler + 2       ; 2 Bytes: active boss hook table (0 = none)
sat_rotate_idx:         equ boss_hooks_ptr + 2          ; 1 Byte (start offset in rotating SAT pool 2..N-1)
player_facing:          equ sat_rotate_idx + 1          ; 1 Byte (0 = right, 1 = left; used for robot/transform lasers)
player_jump_idx:        equ player_facing + 1           ; 1 Byte (0 = not jumping, 1..23 = index into jump arc table)
player_jump_vx:         equ player_jump_idx + 1         ; 1 Byte (committed jump horizontal velocity: -1, 0, +1)
fx_ptr:                 equ player_jump_vx + 1          ; 2 Bytes: active FX stream pointer (0 = idle)

; --- Enemies, Player Life & Stage 1 Cannons ---
enemy_anim_timer:       equ fx_ptr + 2                  ; 1 Byte: shared anim counter (Stage 1 enemies OR Stage 2 meteors; never both in one stage)
player_alive:           equ enemy_anim_timer + 1        ; 1 Byte (1 = alive, 0 = dead)
player_death_timer:     equ player_alive + 1            ; 1 Byte (frames left after death before restart/Game Over)
enemy_state:            equ player_death_timer + 1      ; 5 Bytes: enemy 0..4 state (0=dead, 1=alive, 2=exploding)
enemy_explode_timer:    equ enemy_state + 5             ; 5 Bytes: enemy 0..4 explosion countdown frames
cannon_count:           equ enemy_explode_timer + 5     ; 1 Byte: active stage cannon count (0..CANNON_MAX)
cannon_dirty:           equ cannon_count + 1            ; 1 Byte: 1 = redraw dirty cannon tiles in VBlank
cannon_flash_active:    equ cannon_dirty + 1            ; 1 Byte: 1 = any cannon currently flashing white
cannon_flash_dirty:     equ cannon_flash_active + 1     ; 1 Byte: 1 = upload cannon CT palette in VBlank
cannon_table:           equ cannon_flash_dirty + 1      ; 24 Bytes: 4 cannons x 6B (wcol, row, dir, hp, timer, dirty)

; --- Scoreboard & Reserve Lives ---
score:                  equ cannon_table + 24           ; 3 Bytes: packed BCD score (lo=00..99, mid=00..99, hi=00..09)
hiscore:                equ score + 3                   ; 3 Bytes: packed BCD high score (persists across runs)
score_dirty:            equ hiscore + 3                 ; 1 Byte (1 = redraw SCORE/HISCORE on next VBlank)
enemy_shot_active:      equ score_dirty + 1             ; 1 Byte (ENEMY_SHOT_MAX: 0=idle, 1=right, 2=left)
player_lives:           equ enemy_shot_active + 1       ; 1 Byte: packed BCD reserve lives (REST 02..00)

; --- Stage 1 Waves & Boss ---
stage1_wave:            equ player_lives + 1            ; 1 Byte: 0 = 5 spin enemies, 1 = space_enemy, 2 = boss
boss_hp:                equ stage1_wave + 1             ; 1 Byte: boss hits left (10..0)
boss_dirty:             equ boss_hp + 1                 ; 1 Byte: 1 = redraw/clear boss tiles in VBlank
boss_frame:             equ boss_dirty + 1              ; 1 Byte: 0/1 = boss frame, $FF = clear boss
boss_anim_timer:        equ boss_frame + 1              ; 1 Byte: boss animation frame counter (0..29)
boss_flash_timer:       equ boss_anim_timer + 1         ; 1 Byte: boss hit-flash frames left (10..0)
boss_flash_dirty:       equ boss_flash_timer + 1        ; 1 Byte: 1 = update boss CT colors in VBlank
boss_state:             equ boss_flash_dirty + 1        ; 1 Byte: 0=inactive, 1=entering, 2=active
boss_x:                 equ boss_state + 1              ; 1 Byte: boss left tile column (31..24)
boss_y:                 equ boss_x + 1                  ; 1 Byte: boss top tile row (3..15)
boss_vy:                equ boss_y + 1                  ; 1 Byte: patrol dir (+1=down, $FF=up)
boss_prev_x:            equ boss_vy + 1                 ; 1 Byte: last drawn tile column (for erase)
boss_prev_y:            equ boss_prev_x + 1             ; 1 Byte: last drawn tile row (for erase)
boss_prev_frame:        equ boss_prev_y + 1             ; 1 Byte: last drawn frame ($FF = none yet)
boss_beam_active:       equ boss_prev_frame + 1         ; 1 Byte: 0=off, 1=firing twin boss_laser beams
boss_beam_timer:        equ boss_beam_active + 1        ; 1 Byte: frames until fire / stop beams
boss_beam_dirty:        equ boss_beam_timer + 1         ; 1 Byte: 1=draw or erase beams in VBlank
boss_beam_top_row:      equ boss_beam_dirty + 1         ; 1 Byte: screen row of top arm beam
boss_beam_top_col:      equ boss_beam_top_row + 1       ; 1 Byte: leftmost col of top arm beam (0..24)
boss_beam_bot_row:      equ boss_beam_top_col + 1       ; 1 Byte: screen row of bottom arm beam
boss_beam_bot_col:      equ boss_beam_bot_row + 1       ; 1 Byte: leftmost col of bottom arm beam (0..24)

; --- Bank 2 Horizontal Scroll ---
scroll_col:             equ boss_beam_bot_col + 1       ; 1 Byte: current Bank 2 scroll offset (0..max_col)
scroll_timer:           equ scroll_col + 1              ; 1 Byte: frames left until next 1-tile scroll step
scroll_dirty:           equ scroll_timer + 1            ; 1 Byte: 1 = upload scroll_bank2_pnt in VBlank
scroll_src_ptr:         equ scroll_dirty + 1            ; 2 Bytes: pointer to next 8-byte incoming column
scroll_max_col:         equ scroll_src_ptr + 2          ; 1 Byte: max scroll_col for active stage

; --- Stage 2 Meteors ---
meteor_frame:           equ scroll_max_col + 1          ; 1 Byte: current meteor rotation index (0..7)
meteor_dirty:           equ meteor_frame + 1            ; 1 Byte: 1 = stream 64-byte meteor frame to VRAM_SPT
meteor_table:           equ meteor_dirty + 1            ; 20 Bytes: 5 meteors x 4B (sat_x, ec_state, logical_y, explode_timer)

; --- Stage 2 Boss ---
stage2_boss_state:       equ meteor_table + 20           ; 1 Byte: 0=inactive, 1=active, 2=defeated
stage2_boss_hp:          equ stage2_boss_state + 1       ; 1 Byte: laser hits left on TILE_WEAK
stage2_boss_dirty:       equ stage2_boss_hp + 1          ; 1 Byte: 1 = draw/erase Stage 2 boss in VBlank
stage2_boss_flash_timer: equ stage2_boss_dirty + 1       ; 1 Byte: hit-flash frames left (10..0)
stage2_boss_flash_dirty: equ stage2_boss_flash_timer + 1 ; 1 Byte: 1 = update Stage 2 boss CT in VBlank

shadow_sat:      equ $C120

; --- Fixed Player Sprites (Slots 0..1: Armor + Trim) ---
; Sprite 0 (Player Layer 0: Armor)
sprite0_y:       equ $C120   ; Byte 0: Y Coordinate
sprite0_x:       equ $C121   ; Byte 1: X Coordinate
sprite0_pat:     equ $C122   ; Byte 2: Pattern Number
sprite0_color:   equ $C123   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 1
sprite1_y:       equ $C124   ; Byte 0: Y Coordinate
sprite1_x:       equ $C125   ; Byte 1: X Coordinate
sprite1_pat:     equ $C126   ; Byte 2: Pattern Number
sprite1_color:   equ $C127   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; --- Player Lasers (Slots 2..5 in Stage 1; Intro Stars in Intro) ---
; Sprite 2
sprite2_y:       equ $C128   ; Byte 0: Y Coordinate
sprite2_x:       equ $C129   ; Byte 1: X Coordinate
sprite2_pat:     equ $C12A   ; Byte 2: Pattern Number
sprite2_color:   equ $C12B   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 3
sprite3_y:       equ $C12C   ; Byte 0: Y Coordinate
sprite3_x:       equ $C12D   ; Byte 1: X Coordinate
sprite3_pat:     equ $C12E   ; Byte 2: Pattern Number
sprite3_color:   equ $C12F   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 4
sprite4_y:       equ $C130   ; Byte 0: Y Coordinate
sprite4_x:       equ $C131   ; Byte 1: X Coordinate
sprite4_pat:     equ $C132   ; Byte 2: Pattern Number
sprite4_color:   equ $C133   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 5
sprite5_y:       equ $C134   ; Byte 0: Y Coordinate
sprite5_x:       equ $C135   ; Byte 1: X Coordinate
sprite5_pat:     equ $C136   ; Byte 2: Pattern Number
sprite5_color:   equ $C137   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; --- Stage 1 Enemies (Slots 6..15: 5 Enemies x 2 Layers; Slot 6..7 Reused by space_enemy) ---
; Sprite 6
sprite6_y:       equ $C138   ; Byte 0: Y Coordinate
sprite6_x:       equ $C139   ; Byte 1: X Coordinate
sprite6_pat:     equ $C13A   ; Byte 2: Pattern Number
sprite6_color:   equ $C13B   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 7
sprite7_y:       equ $C13C   ; Byte 0: Y Coordinate
sprite7_x:       equ $C13D   ; Byte 1: X Coordinate
sprite7_pat:     equ $C13E   ; Byte 2: Pattern Number
sprite7_color:   equ $C13F   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 8
sprite8_y:       equ $C140   ; Byte 0: Y Coordinate
sprite8_x:       equ $C141   ; Byte 1: X Coordinate
sprite8_pat:     equ $C142   ; Byte 2: Pattern Number
sprite8_color:   equ $C143   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 9
sprite9_y:       equ $C144   ; Byte 0: Y Coordinate
sprite9_x:       equ $C145   ; Byte 1: X Coordinate
sprite9_pat:     equ $C146   ; Byte 2: Pattern Number
sprite9_color:   equ $C147   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 10
sprite10_y:      equ $C148   ; Byte 0: Y Coordinate
sprite10_x:      equ $C149   ; Byte 1: X Coordinate
sprite10_pat:    equ $C14A   ; Byte 2: Pattern Number
sprite10_color:  equ $C14B   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 11
sprite11_y:      equ $C14C   ; Byte 0: Y Coordinate
sprite11_x:      equ $C14D   ; Byte 1: X Coordinate
sprite11_pat:    equ $C14E   ; Byte 2: Pattern Number
sprite11_color:  equ $C14F   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 12
sprite12_y:      equ $C150   ; Byte 0: Y Coordinate
sprite12_x:      equ $C151   ; Byte 1: X Coordinate
sprite12_pat:    equ $C152   ; Byte 2: Pattern Number
sprite12_color:  equ $C153   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 13
sprite13_y:      equ $C154   ; Byte 0: Y Coordinate
sprite13_x:      equ $C155   ; Byte 1: X Coordinate
sprite13_pat:    equ $C156   ; Byte 2: Pattern Number
sprite13_color:  equ $C157   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 14
sprite14_y:      equ $C158   ; Byte 0: Y Coordinate
sprite14_x:      equ $C159   ; Byte 1: X Coordinate
sprite14_pat:    equ $C15A   ; Byte 2: Pattern Number
sprite14_color:  equ $C15B   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 15
sprite15_y:      equ $C15C   ; Byte 0: Y Coordinate
sprite15_x:      equ $C15D   ; Byte 1: X Coordinate
sprite15_pat:    equ $C15E   ; Byte 2: Pattern Number
sprite15_color:  equ $C15F   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; --- Stage 1 Cannon Shot (Slot 16) ---
; Sprite 16
sprite16_y:      equ $C160   ; Byte 0: Y Coordinate
sprite16_x:      equ $C161   ; Byte 1: X Coordinate
sprite16_pat:    equ $C162   ; Byte 2: Pattern Number
sprite16_color:  equ $C163   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; --- Spare SAT Slots (Slots 17..31: Unused / Reserved) ---
; Sprite 17
sprite17_y:      equ $C164   ; Byte 0: Y Coordinate
sprite17_x:      equ $C165   ; Byte 1: X Coordinate
sprite17_pat:    equ $C166   ; Byte 2: Pattern Number
sprite17_color:  equ $C167   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 18
sprite18_y:      equ $C168   ; Byte 0: Y Coordinate
sprite18_x:      equ $C169   ; Byte 1: X Coordinate
sprite18_pat:    equ $C16A   ; Byte 2: Pattern Number
sprite18_color:  equ $C16B   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 19
sprite19_y:      equ $C16C   ; Byte 0: Y Coordinate
sprite19_x:      equ $C16D   ; Byte 1: X Coordinate
sprite19_pat:    equ $C16E   ; Byte 2: Pattern Number
sprite19_color:  equ $C16F   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 20
sprite20_y:      equ $C170   ; Byte 0: Y Coordinate
sprite20_x:      equ $C171   ; Byte 1: X Coordinate
sprite20_pat:    equ $C172   ; Byte 2: Pattern Number
sprite20_color:  equ $C173   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 21
sprite21_y:      equ $C174   ; Byte 0: Y Coordinate
sprite21_x:      equ $C175   ; Byte 1: X Coordinate
sprite21_pat:    equ $C176   ; Byte 2: Pattern Number
sprite21_color:  equ $C177   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 22
sprite22_y:      equ $C178   ; Byte 0: Y Coordinate
sprite22_x:      equ $C179   ; Byte 1: X Coordinate
sprite22_pat:    equ $C17A   ; Byte 2: Pattern Number
sprite22_color:  equ $C17B   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 23
sprite23_y:      equ $C17C   ; Byte 0: Y Coordinate
sprite23_x:      equ $C17D   ; Byte 1: X Coordinate
sprite23_pat:    equ $C17E   ; Byte 2: Pattern Number
sprite23_color:  equ $C17F   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 24
sprite24_y:      equ $C180   ; Byte 0: Y Coordinate
sprite24_x:      equ $C181   ; Byte 1: X Coordinate
sprite24_pat:    equ $C182   ; Byte 2: Pattern Number
sprite24_color:  equ $C183   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 25
sprite25_y:      equ $C184   ; Byte 0: Y Coordinate
sprite25_x:      equ $C185   ; Byte 1: X Coordinate
sprite25_pat:    equ $C186   ; Byte 2: Pattern Number
sprite25_color:  equ $C187   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 26
sprite26_y:      equ $C188   ; Byte 0: Y Coordinate
sprite26_x:      equ $C189   ; Byte 1: X Coordinate
sprite26_pat:    equ $C18A   ; Byte 2: Pattern Number
sprite26_color:  equ $C18B   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 27
sprite27_y:      equ $C18C   ; Byte 0: Y Coordinate
sprite27_x:      equ $C18D   ; Byte 1: X Coordinate
sprite27_pat:    equ $C18E   ; Byte 2: Pattern Number
sprite27_color:  equ $C18F   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 28
sprite28_y:      equ $C190   ; Byte 0: Y Coordinate
sprite28_x:      equ $C191   ; Byte 1: X Coordinate
sprite28_pat:    equ $C192   ; Byte 2: Pattern Number
sprite28_color:  equ $C193   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 29
sprite29_y:      equ $C194   ; Byte 0: Y Coordinate
sprite29_x:      equ $C195   ; Byte 1: X Coordinate
sprite29_pat:    equ $C196   ; Byte 2: Pattern Number
sprite29_color:  equ $C197   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 30
sprite30_y:      equ $C198   ; Byte 0: Y Coordinate
sprite30_x:      equ $C199   ; Byte 1: X Coordinate
sprite30_pat:    equ $C19A   ; Byte 2: Pattern Number
sprite30_color:  equ $C19B   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; Sprite 31
sprite31_y:      equ $C19C   ; Byte 0: Y Coordinate
sprite31_x:      equ $C19D   ; Byte 1: X Coordinate
sprite31_pat:    equ $C19E   ; Byte 2: Pattern Number
sprite31_color:  equ $C19F   ; Byte 3: Color (Bits 0-3) & Early Clock (Bit 7)

; --- Screen Collision Map (Page-Aligned) ---
collision_map:    equ $C200  ; 768 Bytes ($C200-$C4FF): 32x24 grid (0=passable, 1=solid)
bank_flag_lut:    equ $C500  ; 768 Bytes ($C500-$C7FF): 3x256 LUT (Bank 0/1/2 tile flags)
scroll_bank2_pnt: equ $C800  ; 256 Bytes ($C800-$C8FF): shadow Bank 2 Name Table for scrolling
