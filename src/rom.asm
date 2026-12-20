; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

include "header.asm"

org $8000

header:
  db "AB"
  dw main
  dw 0, 0, 0
  dw 0, 0, 0

include "main.asm"
include "intro.asm"
include "keypad.asm"
include "collision.asm"
include "assets.asm"
include "vdp.asm"
include "vblank.asm"
include "ram.asm"
include "tilesheet.asm"
include "spritesheet.asm"
include "screenmaps.asm"
  ds $C000 - $, 0
