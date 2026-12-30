; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

stage2:
.stage1_loop:
.stage1_vblank_trace_start:
.stage1_vblank_trace_end:
  jp .stage1_loop                 ; Keep running Stage 2 during death delay
.stage1_player_dead:
.stage1_game_over:
  ret                             ; Return to main_loop -> dispatches game_over

