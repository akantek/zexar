; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; ==============================================================================
; RAM VARIABLES
; ==============================================================================
OLD_HTIMI:   equ $C000  ; 5 Bytes ($C000-$C004)
vsync_flag:  equ $C00A  ; 1 Byte
frame_count: equ $C00B  ; 1 Byte

