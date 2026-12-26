; SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
; Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

; --- PSG Register Numbers (Same as MSX BASIC "SOUND reg, value") ---
PSG_TONE_A_FINE:     equ 0      ; Channel A tone period, low 8 bits
PSG_TONE_A_COARSE:   equ 1      ; Channel A tone period, high 4 bits
PSG_TONE_B_FINE:     equ 2      ; Channel B tone period, low 8 bits
PSG_TONE_B_COARSE:   equ 3      ; Channel B tone period, high 4 bits
PSG_NOISE_PERIOD:    equ 6      ; Noise period (0-31, lower = brighter)
PSG_MIXER:           equ 7      ; Tone/noise enable (0 = ON), bits 7-6 must be %10 on MSX
PSG_VOLUME_A:        equ 8      ; Channel A volume (0-15, or 16 = use envelope)
PSG_VOLUME_B:        equ 9      ; Channel B volume (0-15, or 16 = use envelope)
PSG_VOLUME_C:        equ 10     ; Channel C volume (0-15, or 16 = use envelope)
PSG_ENV_FINE:        equ 11     ; Envelope period, low 8 bits
PSG_ENV_COARSE:      equ 12     ; Envelope period, high 8 bits
PSG_ENV_SHAPE:       equ 13     ; Envelope shape (writing it restarts the envelope)

PSG_VOLUME_ENVELOPE: equ 16     ; Volume value that hands the channel to the envelope

; --- Frame-Driven FX Stream Control Tokens ---
FX_WAIT:             equ $FE    ; End of current frame's PSG writes (resume next frame)
FX_END:              equ $FF    ; End of FX stream (clear fx_ptr to idle)


; ==============================================================================
; Routine:      play_start_fx
; Description:  Starts the non-blocking "Blade Shing" start sound (translated
;               from experimental/fx/start3.bas.txt). Plays Frame 0 right away;
;               subsequent frames advance inside update_fx with 0 dropped frames.
; Destroys:     A, E, HL
; ==============================================================================
play_start_fx:
  ld hl, fx_start_data            ; "Blade Shing" frame-scripted PSG stream
  ; Fall through into play_fx

; ==============================================================================
; Routine:      play_fx
; Description:  Queues a frame-scripted PSG sound effect stream and immediately
;               executes its first frame so there is no 1-frame trigger lag.
; Inputs:       HL = Pointer to FX stream (pairs of reg/val, FX_WAIT, FX_END)
; Outputs:      Updates fx_ptr and writes Frame 0 registers to PSG
; Destroys:     A, E, HL
; ==============================================================================
play_fx:
  ld (fx_ptr), hl                 ; Store active FX stream cursor in RAM
  ; Fall through into update_fx to run Frame 0 immediately

; ==============================================================================
; Routine:      update_fx
; Description:  Advances the active non-blocking PSG sound effect by 1 frame.
;               Call once per frame in the game loop BEFORE any routines that
;               trigger new SFX (so a newly triggered FX holds Frame 0 for a
;               full frame before advancing to Frame 1 on the next loop).
;               No-op (~25 T-states) when fx_ptr == 0.
;
; [!] NOTE:     Call with interrupts enabled; write_psg briefly disables them
;               around each register write and re-enables them afterwards.
;
; Inputs:       fx_ptr (0 = idle, non-zero = cursor into active FX stream)
; Outputs:      Writes current frame's PSG registers and updates fx_ptr
; Destroys:     A, E, HL
; ==============================================================================
update_fx:
  ld hl, (fx_ptr)                 ; Load active FX stream cursor
  ld a, h                         ; Check if HL == 0 (idle)
  or l                            ;
  ret z                           ; Idle -> nothing to play

.update_fx_loop:
  ld a, (hl)                      ; Read PSG register number or control token
  inc hl                          ; Advance stream cursor
  cp FX_WAIT                      ; Finished this frame's writes ($FE)?
  jr z, .update_fx_save           ; Yes -> save cursor for next frame
  cp FX_END                       ; Reached end of FX stream ($FF)?
  jr z, .update_fx_stop           ; Yes -> mark FX idle

  ld e, (hl)                      ; Read register value byte
  inc hl                          ; Advance stream cursor
  call write_psg                  ; Write value E to PSG register A
  jr .update_fx_loop              ; Process next register pair in this frame

.update_fx_save:
  ld (fx_ptr), hl                 ; Save stream cursor for next frame
  ret                             ; Done for this frame

.update_fx_stop:
  ld hl, 0                        ; HL = 0 (idle)
  ld (fx_ptr), hl                 ; Clear active FX pointer in RAM
  ret                             ; Done


; ==============================================================================
; Routine:      write_psg
; Description:  Writes one value to one PSG register.
; Inputs:       A = PSG register number (0-15)
;               E = Value to write
; Destroys:     A (BC, DE, HL preserved)
; ==============================================================================
write_psg:
  di                              ; Keep select + write together (BIOS ISR may use PSG)
  out (PSG_REG_PORT), a           ; Select PSG register
  ld a, e                         ; A = value
  out (PSG_DATA_PORT), a          ; Write value to selected register
  ei                              ; Re-enable interrupts
  ret                             ; Return to caller


; ==============================================================================
; FX Streams (Each Frame = (Register, Value) Pairs Ending with FX_WAIT / FX_END)
; ==============================================================================

; --- Start FX: "Blade Shing" (from experimental/fx/start3.bas.txt) ---
; 6-frame rising hiss crossfade (~100 ms at 60 Hz) followed by a detuned
; hardware-envelope metallic ring-out (~0.3 s, fades to silence in PSG hardware).
fx_start_data:
  ; Frame 0: Tone A ring (quiet) + noise hiss on Channel C
  defb PSG_MIXER,         %10011110 ; Tone A ON, Noise ON Channel C
  defb PSG_TONE_A_FINE,   40        ; Channel A ~2.8 kHz ring
  defb PSG_TONE_A_COARSE, 0
  defb PSG_NOISE_PERIOD,  10        ; Hiss pitch starts at 10
  defb PSG_VOLUME_C,      15        ; Hiss starts at full volume
  defb PSG_VOLUME_A,      4         ; Ring starts quiet
  defb FX_WAIT

  ; Frames 1-5: Hiss rises (10 -> 1) & fades out while ring fades in
  defb PSG_NOISE_PERIOD,  8,  PSG_VOLUME_C, 13, PSG_VOLUME_A,  6, FX_WAIT
  defb PSG_NOISE_PERIOD,  6,  PSG_VOLUME_C, 11, PSG_VOLUME_A,  8, FX_WAIT
  defb PSG_NOISE_PERIOD,  4,  PSG_VOLUME_C,  9, PSG_VOLUME_A, 10, FX_WAIT
  defb PSG_NOISE_PERIOD,  2,  PSG_VOLUME_C,  7, PSG_VOLUME_A, 12, FX_WAIT
  defb PSG_NOISE_PERIOD,  1,  PSG_VOLUME_C,  6, PSG_VOLUME_A, 13, FX_WAIT

  ; Frame 6: Ring-out — detuned A+B tones on PSG hardware single decay (\)
  defb PSG_VOLUME_C,      0                   ; Hiss gone
  defb PSG_MIXER,         %10111100           ; Tone A+B ON, Noise OFF
  defb PSG_TONE_B_FINE,   43                  ; Channel B just off A -> metallic beat
  defb PSG_TONE_B_COARSE, 0
  defb PSG_VOLUME_A,      PSG_VOLUME_ENVELOPE ; Ch A follows hardware envelope
  defb PSG_VOLUME_B,      PSG_VOLUME_ENVELOPE ; Ch B follows hardware envelope
  defb PSG_ENV_FINE,      0                   ; Envelope period (~0.3 s decay)
  defb PSG_ENV_COARSE,    8
  defb PSG_ENV_SHAPE,     0                   ; Single decay (\), trigger
  defb FX_END
