; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- Declarations (equ only, emit no bytes) ---
include "header.asm"
include "ram.asm"

org $4000

header:
  defb "AB"
  defw main
  defw 0, 0, 0
  defw 0, 0, 0

; --- Code ---
include "main.asm"
include "intro.asm"
include "gameover.asm"
include "won.asm"
include "stage1.asm"
include "stage2.asm"
include "stage_bonus_1.asm"
include "scroll.asm"
include "player.asm"
include "player_laser.asm"
include "enemy.asm"
include "meteor.asm"
include "stage1_boss.asm"
include "stage2_boss.asm"
include "cannon.asm"
include "enemy_shot.asm"
include "keypad.asm"
include "collision.asm"
include "assets.asm"
include "vdp.asm"
include "text.asm"
include "scoreboard.asm"
include "sin.asm"
include "psg.asm"
include "fx.asm"
include "vblank.asm"

; --- Generated Data (tools/*.sh) ---
include "tilesheet.asm"
include "fonts.asm"
include "spritesheet.asm"
include "meteor_sprites.asm"
include "screenmaps.asm"
include "bosses.asm"

  ds $C000 - $, 0
