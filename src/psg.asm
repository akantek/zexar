; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- AY-3-8910 PSG Register Numbers (Same as MSX BASIC "SOUND reg, value") ---
PSG_TONE_A_FINE:     equ 0      ; Channel A tone period, low 8 bits
PSG_TONE_A_COARSE:   equ 1      ; Channel A tone period, high 4 bits
PSG_TONE_B_FINE:     equ 2      ; Channel B tone period, low 8 bits
PSG_TONE_B_COARSE:   equ 3      ; Channel B tone period, high 4 bits
PSG_TONE_C_FINE:     equ 4      ; Channel C tone period, low 8 bits
PSG_TONE_C_COARSE:   equ 5      ; Channel C tone period, high 4 bits
PSG_NOISE_PERIOD:    equ 6      ; Noise period (0-31, lower = brighter)
PSG_MIXER:           equ 7      ; Tone/noise enable (0 = ON), bits 7-6 must be %10 on MSX
PSG_VOLUME_A:        equ 8      ; Channel A volume (0-15, or 16 = use envelope)
PSG_VOLUME_B:        equ 9      ; Channel B volume (0-15, or 16 = use envelope)
PSG_VOLUME_C:        equ 10     ; Channel C volume (0-15, or 16 = use envelope)
PSG_ENV_FINE:        equ 11     ; Envelope period, low 8 bits
PSG_ENV_COARSE:      equ 12     ; Envelope period, high 8 bits
PSG_ENV_SHAPE:       equ 13     ; Envelope shape (writing it restarts the envelope)

PSG_VOLUME_ENVELOPE: equ 16     ; Volume value that hands the channel to the envelope


; ==============================================================================
; Routine:      init_psg
; Description:  Silences all three PSG channels (clearing any active hardware
;               envelope) and pre-configures default tone coarse bytes, bright
;               noise period (1), and mixer (%10011100: Tone A+B + Noise C) so
;               the PSG is idle and ready for FX or music at any time.
;
; [!] WARNING:  Call only with interrupts disabled (DI).
;
; Destroys:     A, B, HL
; ==============================================================================
init_psg:
  ld hl, .init_psg_table
  ld b, (.init_psg_table_end - .init_psg_table) / 2
.init_psg_loop:
  ld a, (hl)                      ; PSG register number
  inc hl
  out (PSG_REG_PORT), a
  ld a, (hl)                      ; Register initial value
  inc hl
  out (PSG_DATA_PORT), a
  djnz .init_psg_loop             ; Write all default PSG registers
  ret

.init_psg_table:
  defb PSG_VOLUME_A,      0       ; Mute Ch A first (clears hardware envelope)
  defb PSG_VOLUME_B,      0       ; Mute Ch B
  defb PSG_VOLUME_C,      0       ; Mute Ch C
  defb PSG_TONE_A_FINE,   0
  defb PSG_TONE_A_COARSE, 0
  defb PSG_TONE_B_FINE,   0
  defb PSG_TONE_B_COARSE, 0
  defb PSG_NOISE_PERIOD,  1
  defb PSG_MIXER,         %10011100 ; Pre-arm Tone A+B ON, Noise ON Ch C
.init_psg_table_end:
