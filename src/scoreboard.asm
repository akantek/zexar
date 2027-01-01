; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Scoreboard Configuration (Bank 0, Row 2) ---
SCORE_ENEMY_POINTS:  equ $10      ; +10 points per killed enemy (packed BCD)
SCORE_METEOR_POINTS: equ $20      ; +20 points per shot meteor (packed BCD)
PLAYER_START_LIVES:  equ $02      ; 3 total lives = 1 active + 2 reserve (REST 02)
SCORE_ROW:          equ 2         ; HUD values row (Bank 0: rows 0-7)
SCORE_COL:          equ 2         ; First digit column of 5-digit SCORE (cols 2..6)
HISCORE_COL:        equ 11        ; First digit column of 5-digit HISCORE (cols 11..15)
REST_COL:           equ 28        ; First digit column of 2-digit REST (cols 28..29)
SCORE_VRAM:         equ VRAM_PNT + SCORE_ROW * SCREEN_COLS + SCORE_COL
HISCORE_VRAM:       equ VRAM_PNT + SCORE_ROW * SCREEN_COLS + HISCORE_COL
REST_VRAM:          equ VRAM_PNT + SCORE_ROW * SCREEN_COLS + REST_COL


; ==============================================================================
; Routine:      init_scoreboard
; Description:  One-time boot initialization: clears hiscore, score, and
;               score_dirty to 0. Subsequent runs call reset_score instead so
;               hiscore persists across games.
; Outputs:      hiscore = 00000, score = 00000, score_dirty = 0
; Destroys:     A
; ==============================================================================
init_scoreboard:
  xor a                           ; A = 0
  ld (hiscore), a                 ; Clear high score (tens/ones)
  ld (hiscore + 1), a             ; Clear high score (thousands/hundreds)
  ld (hiscore + 2), a             ; Clear high score (ten-thousands)
  ; Fall through into reset_score to clear score and score_dirty


; ==============================================================================
; Routine:      reset_score
; Description:  Resets the current run's 5-digit packed BCD score and dirty
;               flag to 0 while preserving hiscore across runs.
; Outputs:      score = 00000, score_dirty = 0
; Destroys:     A
; ==============================================================================
reset_score:
  xor a                           ; A = 0
  ld (score), a                   ; Clear tens/ones
  ld (score + 1), a               ; Clear thousands/hundreds
  ld (score + 2), a               ; Clear ten-thousands
  ld (score_dirty), a             ; No pending redraw
  ret                             ; Return to caller


; ==============================================================================
; Routine:      reset_lives
; Description:  Resets reserve lives to PLAYER_START_LIVES ($02 -> REST 02,
;               giving 3 total lives on a new game).
; Outputs:      player_lives = PLAYER_START_LIVES
; Destroys:     A
; ==============================================================================
reset_lives:
  ld a, PLAYER_START_LIVES        ; 2 reserve lives (REST 02 = 3 lives total)
  ld (player_lives), a            ; Store in RAM
  ret                             ; Return to caller


; ==============================================================================
; Routine:      add_score
; Description:  Adds packed BCD points in A ($00..$99, e.g. $10 = +10 points)
;               to the 5-digit packed BCD score, clamping at 99999 ($09,$99,$99)
;               on overflow. Updates hiscore whenever score > hiscore and sets
;               score_dirty = 1 so the scoreboard redraws on the next VBlank.
; Inputs:       A = Packed BCD points to add (e.g. SCORE_ENEMY_POINTS = $10)
; Outputs:      Updates score, hiscore (if beaten), and score_dirty
; Destroys:     A, HL (BC, DE preserved)
; ==============================================================================
add_score:
  ld hl, score                    ; HL = &score[0] (tens/ones)
  add a, (hl)                     ; Add BCD points to low byte
  daa                             ; Decimal adjust (C = carry >= 100)
  ld (hl), a                      ; Store updated score[0]
  inc hl                          ; HL = &score[1] (thousands/hundreds)
  ld a, (hl)                      ; Load score[1]
  adc a, 0                        ; Add decimal carry
  daa                             ; Decimal adjust (C = carry >= 10,000)
  ld (hl), a                      ; Store updated score[1]
  inc hl                          ; HL = &score[2] (ten-thousands: 00..09)
  ld a, (hl)                      ; Load score[2]
  adc a, 0                        ; Add carry into ten-thousands digit
  cp 10                           ; Overflowed past 99,999?
  jr c, .add_score_store_hi       ; < 10 -> store score[2]
  ld a, $99                       ; Clamp score at 99999 ($09, $99, $99)
  ld (score), a                   ; score[0] = $99
  ld (score + 1), a               ; score[1] = $99
  ld a, $09                       ; score[2] = $09
.add_score_store_hi:
  ld (hl), a                      ; Store score[2] (A still holds score[2])

  ; --- Update HISCORE If score > hiscore (Lexicographical BCD Compare) ---
  ld hl, hiscore + 2              ; Compare ten-thousands byte first
  cp (hl)                         ; score[2] vs hiscore[2]
  jr c, .add_score_dirty          ; score[2] < hiscore[2] -> keep hiscore
  jr nz, .add_score_new_hi        ; score[2] > hiscore[2] -> new high score!

  ld a, (score + 1)               ; Compare thousands/hundreds byte
  dec hl                          ; HL = &hiscore[1]
  cp (hl)                         ; score[1] vs hiscore[1]
  jr c, .add_score_dirty          ; score[1] < hiscore[1] -> keep hiscore
  jr nz, .add_score_new_hi        ; score[1] > hiscore[1] -> new high score!

  ld a, (score)                   ; Compare tens/ones byte
  dec hl                          ; HL = &hiscore[0]
  cp (hl)                         ; score[0] vs hiscore[0]
  jr c, .add_score_dirty          ; score[0] < hiscore[0] -> keep hiscore
  jr z, .add_score_dirty          ; score[0] == hiscore[0] -> unchanged

.add_score_new_hi:
  ld hl, (score)                  ; Copy score[0..1] to hiscore[0..1]
  ld (hiscore), hl
  ld a, (score + 2)               ; Copy score[2] to hiscore[2]
  ld (hiscore + 2), a

.add_score_dirty:
  ld a, 1                         ; Queue VBlank redraw
  ld (score_dirty), a             ; Set dirty flag
  ret                             ; Return (BC, DE preserved)


; ==============================================================================
; Routine:      load_scoreboard
; Description:  Stage setup helper: uploads digits 0-9 into Bank 0 at ASCII
;               48..57 and draws the live SCORE, HISCORE, and REST values on
;               HUD row 2.
;
; [!] WARNING:  Call only with display blanked and interrupts disabled (DI).
;
; Destroys:     A, BC, DE, HL
; ==============================================================================
load_scoreboard:
  ld de, VRAM_PGT_BANK0           ; HUD row 2 lives in Bank 0 (rows 0-7)
  call load_digits_font           ; Load 0-9 at ASCII 48..57 for SCORE/HISCORE/REST
  jp draw_scoreboard_raw          ; Draw SCORE, HISCORE & REST (under DI) & return


; ==============================================================================
; Routine:      draw_scoreboard
; Description:  VBlank-safe wrapper around draw_scoreboard_raw that disables
;               interrupts around the 10 VRAM writes and re-enables them after.
;               Requires Bank 0 digits 0-9 loaded at ASCII 48..57.
; Destroys:     A, DE, HL
; ==============================================================================
draw_scoreboard:
  di                              ; Protect VDP address latch during VBlank
  call draw_scoreboard_raw        ; Write SCORE and HISCORE digits to VRAM_PNT
  ei                              ; Re-enable interrupts
  ret                             ; Return to caller


; ==============================================================================
; Routine:      draw_scoreboard_raw
; Description:  Writes 5-digit SCORE (row 2 col 2), 5-digit HISCORE (row 2
;               col 11), and 2-digit REST (row 2 col 28) straight to VRAM_PNT
;               as ASCII digit tiles ('0'..'9') and clears score_dirty.
;
; [!] WARNING:  Call only with interrupts disabled (DI) while the display is
;               blanked or inside VBlank.
;
; Destroys:     A, DE, HL
; ==============================================================================
draw_scoreboard_raw:
  xor a                           ; A = 0
  ld (score_dirty), a             ; Clear dirty flag

  ld hl, score                    ; Source: 3-byte packed BCD score
  ld de, SCORE_VRAM               ; Destination: row 2, column 2
  call .write_bcd_5               ; Write 5 SCORE digits

  ld hl, hiscore                  ; Source: 3-byte packed BCD hiscore
  ld de, HISCORE_VRAM             ; Destination: row 2, column 11
  call .write_bcd_5               ; Write 5 HISCORE digits

  ld de, REST_VRAM                ; Destination: row 2, column 28
  call set_vram_write_address     ; Latch VRAM write address DE
  ld a, (player_lives)            ; Load packed BCD reserve lives (00..99)
  jp .write_bcd_2                 ; Write 2 REST digits and return

; Internal helper: writes 3-byte packed BCD at (HL) as 5 ASCII digits to VRAM DE.
.write_bcd_5:
  call set_vram_write_address     ; Latch VRAM write address DE
  inc hl                          ; Point to score[1]
  inc hl                          ; Point to score[2] (ten-thousands: 0..9)
  ld a, (hl)                      ; Load ten-thousands digit
  add a, ASCII_0                  ; Convert to ASCII tile ID ('0'..'9')
  out (VDP_DATA_PORT), a          ; Write ten-thousands digit
  dec hl                          ; Point to score[1] (thousands & hundreds)
  ld a, (hl)                      ; Load thousands/hundreds byte
  call .write_bcd_2               ; Write thousands & hundreds digits
  dec hl                          ; Point to score[0] (tens & ones)
  ld a, (hl)                      ; Load tens/ones byte
  ; Fall through into .write_bcd_2 to write tens & ones digits

; Internal helper: outputs high nibble then low nibble of A as ASCII '0'-'9'.
.write_bcd_2:
  push af                         ; Preserve low nibble
  rrca                            ; Shift high nibble into bits 0..3
  rrca
  rrca
  rrca
  and $0F                         ; Isolate high digit (0..9)
  add a, ASCII_0                  ; Convert to ASCII tile ID ('0'..'9')
  out (VDP_DATA_PORT), a          ; Write digit to Name Table
  pop af                          ; Restore original byte
  and $0F                         ; Isolate low digit (0..9)
  add a, ASCII_0                  ; Convert to ASCII tile ID ('0'..'9')
  out (VDP_DATA_PORT), a          ; Write digit to Name Table
  ret                             ; Return to caller
