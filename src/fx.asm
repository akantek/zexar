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
; Routine:      init_psg
; Description:  Silences all three PSG channels (clearing any active hardware
;               envelope) and pre-configures default tone coarse bytes, bright
;               noise period (1), and mixer (%10011100: Tone A+B + Noise C) so
;               the PSG is idle and ready for FX triggers at any time.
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


; ==============================================================================
; Routine:      player_explosion_fx
; Description:  Starts the non-blocking "Crumbling Fireball" player explosion
;               sound (translated from experimental/fx/explosion3.bas.txt).
;               Runs over 112 frames (~1.87 s at 60 Hz) via update_fx with 0
;               dropped frames and silences all three channels at the end.
; Destroys:     A, HL
; ==============================================================================
player_explosion_fx:
  ld hl, fx_player_explosion_data ; "Crumbling Fireball" frame-scripted PSG stream
  jr play_fx                      ; Queue stream & execute Frame 0 immediately


; ==============================================================================
; Routine:      play_start_fx
; Description:  Starts the non-blocking "Blade Shing" start sound (translated
;               from experimental/fx/start3.bas.txt). Plays Frame 0 right away;
;               subsequent frames advance inside update_fx with 0 dropped frames.
; Destroys:     A, HL
; ==============================================================================
play_start_fx:
  ld hl, fx_start_data            ; "Blade Shing" frame-scripted PSG stream
  jr play_fx                      ; Queue stream & execute Frame 0 immediately


; ==============================================================================
; Routine:      cannon_shoot_fx
; Description:  Starts the non-blocking "Razor Shing" cannon shot sound
;               (translated from experimental/fx/laser11.bas.txt). Plays
;               over 3 active frames (~50 ms at 60 Hz) via update_fx and
;               silences all three channels cleanly on Frame 3.
; Destroys:     A, HL
; ==============================================================================
cannon_shoot_fx:
  ld hl, fx_cannon_shoot_data     ; "Razor Shing" frame-scripted PSG stream
  jr play_fx                      ; Queue stream & execute Frame 0 immediately


; ==============================================================================
; Routine:      boss_laser_fx
; Description:  Starts the non-blocking "Ignite & Blaze" boss laser sound
;               (translated from experimental/fx/boss_laser2.bas.txt). Plays
;               over 22 active frames (~0.37 s at 60 Hz) via update_fx and
;               silences all three channels cleanly on Frame 22.
; Destroys:     A, HL (BC, DE preserved)
; ==============================================================================
boss_laser_fx:
  ld hl, fx_boss_laser_data       ; "Ignite & Blaze" frame-scripted PSG stream
  jr play_fx                      ; Queue stream & execute Frame 0 immediately


; ==============================================================================
; Routine:      boss_explosion_fx
; Description:  Starts the non-blocking "Tremor Apocalypse" boss explosion
;               sound (translated from experimental/fx/boss_explosion5.bas.txt).
;               Runs over 153 active frames (~2.55 s at 60 Hz, 3 VBlanks/step)
;               via update_fx and silences all three channels cleanly at FX_END.
; Destroys:     A, HL (BC, DE preserved)
; ==============================================================================
boss_explosion_fx:
  ld hl, fx_boss_explosion_data   ; "Tremor Apocalypse" frame-scripted PSG stream
  jr play_fx                      ; Queue stream & execute Frame 0 immediately


; ==============================================================================
; Routine:      cannon_explosion_fx
; Description:  Starts the non-blocking "Dry Thump" cannon explosion sound
;               (translated from experimental/fx/cannon_explosion15.bas.txt).
;               Plays over 8 active frames (~135 ms at 60 Hz) via update_fx
;               and silences all channels cleanly on Frame 8.
; Destroys:     A, HL (BC, DE preserved)
; ==============================================================================
cannon_explosion_fx:
  ld hl, fx_cannon_explosion_data ; "Dry Thump" frame-scripted PSG stream
  ; Fall through into play_fx

; ==============================================================================
; Routine:      play_fx
; Description:  Queues a frame-scripted PSG sound effect stream and immediately
;               executes its first frame so there is no 1-frame trigger lag.
; Inputs:       HL = Pointer to FX stream (pairs of reg/val, FX_WAIT, FX_END)
; Outputs:      Updates fx_ptr and writes Frame 0 registers to PSG
; Destroys:     A, HL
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
; [!] NOTE:     Call with interrupts enabled; disables interrupts once across
;               the PSG write loop and re-enables them before returning.
;
; Inputs:       fx_ptr (0 = idle, non-zero = cursor into active FX stream)
; Outputs:      Writes current frame's PSG registers and updates fx_ptr
; Destroys:     A, HL
; ==============================================================================
update_fx:
  ld hl, (fx_ptr)                 ; Load active FX stream cursor
  ld a, h                         ; Check if HL == 0 (idle)
  or l                            ;
  ret z                           ; Idle -> nothing to play

  di                              ; Keep all PSG register writes atomic vs BIOS ISR
.update_fx_loop:
  ld a, (hl)                      ; Read PSG register number or control token
  inc hl                          ; Advance stream cursor
  cp FX_WAIT                      ; Finished this frame's writes ($FE)?
  jr z, .update_fx_save           ; Yes -> save cursor for next frame
  cp FX_END                       ; Reached end of FX stream ($FF)?
  jr z, .update_fx_stop           ; Yes -> mark FX idle

  out (PSG_REG_PORT), a           ; Select PSG register
  ld a, (hl)                      ; Read register value byte
  inc hl                          ; Advance stream cursor
  out (PSG_DATA_PORT), a          ; Write value to selected PSG register
  jr .update_fx_loop              ; Process next register pair in this frame

.update_fx_save:
  ei                              ; Re-enable interrupts after PSG writes
  ld (fx_ptr), hl                 ; Save stream cursor for next frame
  ret                             ; Done for this frame

.update_fx_stop:
  ei                              ; Re-enable interrupts after PSG writes
  ld hl, 0                        ; HL = 0 (idle)
  ld (fx_ptr), hl                 ; Clear active FX pointer in RAM
  ret                             ; Done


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

; --- Cannon Shoot FX: "Razor Shing" (from experimental/fx/laser11.bas.txt) ---
; 3-frame sharp metallic clang (P=18 -> 34 -> 62, Q=P+3) with a 1-frame
; bright noise snap (reg 6 = 1), silencing all channels at end (~50 ms at 60 Hz).
fx_cannon_shoot_data:
  ; Frame 0 (I=0): P=18, Q=21, Vol A=15, Vol B=14, Noise=1 Vol C=14 (latch pitches before mixer)
  defb PSG_TONE_A_FINE,   18, PSG_TONE_A_COARSE, 0
  defb PSG_TONE_B_FINE,   21, PSG_TONE_B_COARSE, 0
  defb PSG_NOISE_PERIOD,  1
  defb PSG_VOLUME_A,      15, PSG_VOLUME_B, 14, PSG_VOLUME_C, 14
  defb PSG_MIXER,         %10011100 ; Tone A+B ON, Noise ON Ch C
  defb FX_WAIT

  ; Frame 1 (I=1): P=34, Q=37, Vol A=11, Vol B=10, Vol C=0
  defb PSG_TONE_A_FINE,   34, PSG_TONE_B_FINE, 37
  defb PSG_VOLUME_A,      11, PSG_VOLUME_B, 10, PSG_VOLUME_C, 0
  defb FX_WAIT

  ; Frame 2 (I=2): P=62, Q=65, Vol A=7, Vol B=6
  defb PSG_TONE_A_FINE,   62, PSG_TONE_B_FINE, 65
  defb PSG_VOLUME_A,      7,  PSG_VOLUME_B, 6
  defb FX_WAIT

  ; Frame 3: Instant cutoff
  defb PSG_VOLUME_A,      0,  PSG_VOLUME_B, 0, PSG_VOLUME_C, 0
  defb FX_END

; --- Cannon Explosion FX: "Dry Thump" (experimental/fx/cannon_explosion15.bas.txt) ---
; 8-frame snare+kick punch (N=7..28, P=110..880, V=15..1) with instant Frame 8
; cutoff (~135 ms at 60 Hz).
fx_cannon_explosion_data:
  ; Frame 0 (I=0): N=7, P=110 (0,110), V=15; mute Ch B & latch pitches before mixer
  defb PSG_VOLUME_B,      0
  defb PSG_NOISE_PERIOD,  7
  defb PSG_TONE_A_FINE,   110, PSG_TONE_A_COARSE, 0
  defb PSG_VOLUME_A,      15,  PSG_VOLUME_C, 15
  defb PSG_MIXER,         %10011110 ; Tone A ON, Noise ON Ch C
  defb FX_WAIT

  ; Frames 1-7 (I=1..7): N=7+I*3, P=110+I*110, V=15-I*2
  defb PSG_NOISE_PERIOD, 10, PSG_TONE_A_FINE, 220,                       PSG_VOLUME_A, 13, PSG_VOLUME_C, 13, FX_WAIT ; I=1 (P=220)
  defb PSG_NOISE_PERIOD, 13, PSG_TONE_A_FINE,  74, PSG_TONE_A_COARSE, 1, PSG_VOLUME_A, 11, PSG_VOLUME_C, 11, FX_WAIT ; I=2 (P=330)
  defb PSG_NOISE_PERIOD, 16, PSG_TONE_A_FINE, 184,                       PSG_VOLUME_A,  9, PSG_VOLUME_C,  9, FX_WAIT ; I=3 (P=440)
  defb PSG_NOISE_PERIOD, 19, PSG_TONE_A_FINE,  38, PSG_TONE_A_COARSE, 2, PSG_VOLUME_A,  7, PSG_VOLUME_C,  7, FX_WAIT ; I=4 (P=550)
  defb PSG_NOISE_PERIOD, 22, PSG_TONE_A_FINE, 148,                       PSG_VOLUME_A,  5, PSG_VOLUME_C,  5, FX_WAIT ; I=5 (P=660)
  defb PSG_NOISE_PERIOD, 25, PSG_TONE_A_FINE,   2, PSG_TONE_A_COARSE, 3, PSG_VOLUME_A,  3, PSG_VOLUME_C,  3, FX_WAIT ; I=6 (P=770)
  defb PSG_NOISE_PERIOD, 28, PSG_TONE_A_FINE, 112,                       PSG_VOLUME_A,  1, PSG_VOLUME_C,  1, FX_WAIT ; I=7 (P=880)

  ; Frame 8: Instant cutoff
  defb PSG_VOLUME_A,      0,   PSG_VOLUME_C, 0
  defb FX_END

; --- Boss Laser FX: "Ignite & Blaze" (experimental/fx/boss_laser2.bas.txt) ---
; 22-frame flaming twin-beam roar (~0.37 s at 60 Hz): 4-frame rising ignition
; whoosh (N=26..14, P=520..340, V=11..14), 14-frame full-blast 3-channel fire
; stream (V=15/14 flicker, N=9..17, P=300..405), and 4-frame cooling tail.
fx_boss_laser_data:
  ; Frames 0-3: Ignition whoosh (latch pitches & volumes before mixer)
  defb PSG_NOISE_PERIOD, 26, PSG_TONE_A_FINE,   8, PSG_TONE_A_COARSE, 2, PSG_VOLUME_A, 11, PSG_VOLUME_B, 11, PSG_VOLUME_C, 11, PSG_MIXER, %10000110, FX_WAIT ; Frame  0 (N=26, P=520, V=11/11)
  defb PSG_NOISE_PERIOD, 22, PSG_TONE_A_FINE, 204, PSG_TONE_A_COARSE, 1, PSG_VOLUME_A, 12, PSG_VOLUME_C, 12, FX_WAIT ; Frame  1 (N=22, P=460, V=12/11)
  defb PSG_NOISE_PERIOD, 18, PSG_TONE_A_FINE, 144, PSG_VOLUME_A, 13, PSG_VOLUME_B, 13, PSG_VOLUME_C, 13, FX_WAIT     ; Frame  2 (N=18, P=400, V=13/13)
  defb PSG_NOISE_PERIOD, 14, PSG_TONE_A_FINE,  84, PSG_VOLUME_A, 14, PSG_VOLUME_C, 14, FX_WAIT                       ; Frame  3 (N=14, P=340, V=14/13)

  ; Frames 4-17: Loud sustained blazing jet (Tone A + Noise A+B+C at V=15)
  defb PSG_NOISE_PERIOD, 17, PSG_TONE_A_FINE,  44, PSG_VOLUME_A, 15, PSG_VOLUME_B, 15, PSG_VOLUME_C, 15, FX_WAIT     ; Frame  4 (N=17, P=300, V=15/15)
  defb PSG_NOISE_PERIOD,  9, PSG_TONE_A_FINE,  79, PSG_VOLUME_B, 14, FX_WAIT                                         ; Frame  5 (N= 9, P=335, V=15/14)
  defb PSG_NOISE_PERIOD, 11, PSG_TONE_A_FINE, 114, PSG_VOLUME_B, 15, FX_WAIT                                         ; Frame  6 (N=11, P=370, V=15/15)
  defb PSG_NOISE_PERIOD, 13, PSG_TONE_A_FINE, 149, PSG_VOLUME_B, 14, FX_WAIT                                         ; Frame  7 (N=13, P=405, V=15/14)
  defb PSG_NOISE_PERIOD, 15, PSG_TONE_A_FINE,  44, PSG_VOLUME_B, 15, FX_WAIT                                         ; Frame  8 (N=15, P=300, V=15/15)
  defb PSG_NOISE_PERIOD, 17, PSG_TONE_A_FINE,  79, PSG_VOLUME_B, 14, FX_WAIT                                         ; Frame  9 (N=17, P=335, V=15/14)
  defb PSG_NOISE_PERIOD,  9, PSG_TONE_A_FINE, 114, PSG_VOLUME_B, 15, FX_WAIT                                         ; Frame 10 (N= 9, P=370, V=15/15)
  defb PSG_NOISE_PERIOD, 11, PSG_TONE_A_FINE, 149, PSG_VOLUME_B, 14, FX_WAIT                                         ; Frame 11 (N=11, P=405, V=15/14)
  defb PSG_NOISE_PERIOD, 13, PSG_TONE_A_FINE,  44, PSG_VOLUME_B, 15, FX_WAIT                                         ; Frame 12 (N=13, P=300, V=15/15)
  defb PSG_NOISE_PERIOD, 15, PSG_TONE_A_FINE,  79, PSG_VOLUME_B, 14, FX_WAIT                                         ; Frame 13 (N=15, P=335, V=15/14)
  defb PSG_NOISE_PERIOD, 17, PSG_TONE_A_FINE, 114, PSG_VOLUME_B, 15, FX_WAIT                                         ; Frame 14 (N=17, P=370, V=15/15)
  defb PSG_NOISE_PERIOD,  9, PSG_TONE_A_FINE, 149, PSG_VOLUME_B, 14, FX_WAIT                                         ; Frame 15 (N= 9, P=405, V=15/14)
  defb PSG_NOISE_PERIOD, 11, PSG_TONE_A_FINE,  44, PSG_VOLUME_B, 15, FX_WAIT                                         ; Frame 16 (N=11, P=300, V=15/15)
  defb PSG_NOISE_PERIOD, 13, PSG_TONE_A_FINE,  79, PSG_VOLUME_B, 14, FX_WAIT                                         ; Frame 17 (N=13, P=335, V=15/14)

  ; Frames 18-21: Cooling roar tail
  defb PSG_NOISE_PERIOD, 15, PSG_TONE_A_FINE,  84, PSG_VOLUME_A, 12, PSG_VOLUME_B, 12, PSG_VOLUME_C, 12, FX_WAIT     ; Frame 18 (N=15, P=340, V=12/12)
  defb PSG_NOISE_PERIOD, 19, PSG_TONE_A_FINE, 174, PSG_VOLUME_A,  9, PSG_VOLUME_B,  8, PSG_VOLUME_C,  9, FX_WAIT     ; Frame 19 (N=19, P=430, V= 9/ 8)
  defb PSG_NOISE_PERIOD, 23, PSG_TONE_A_FINE,   8, PSG_TONE_A_COARSE, 2, PSG_VOLUME_A, 6, PSG_VOLUME_B, 6, PSG_VOLUME_C, 6, FX_WAIT ; Frame 20 (N=23, P=520, V=6/6)
  defb PSG_NOISE_PERIOD, 27, PSG_TONE_A_FINE,  98, PSG_VOLUME_A,  3, PSG_VOLUME_B,  2, PSG_VOLUME_C,  3, FX_WAIT     ; Frame 21 (N=27, P=610, V= 3/ 2)

  ; Frame 22: Clean cutoff
  defb PSG_VOLUME_A, 0, PSG_VOLUME_B, 0, PSG_VOLUME_C, 0, FX_END

; --- Boss Explosion FX: "Tremor Apocalypse" (experimental/fx/boss_explosion5.bas.txt) ---
; 51 active steps x 3 VBlanks/step = 153 frames (~2.55 s at 60 Hz): continuous
; sawtooth hardware-envelope shockwave hammer on Ch A+B slowing from ~17 Hz to
; ~4.5 Hz, layered with descending Tone A roar and full-volume Ch C fire wall,
; followed by a 15-step rumble fadeout and clean 3-channel silence at FX_END.
fx_boss_explosion_data:
  ; Steps 0-35: Sawtooth shockwave shudder (EP=26..96) + Ch C fire roar (V=15..10)
  defb PSG_NOISE_PERIOD, 12, PSG_TONE_A_FINE, 200, PSG_TONE_A_COARSE,  0, PSG_ENV_FINE, 26, PSG_ENV_COARSE, 0, PSG_ENV_SHAPE, 8, PSG_VOLUME_A, PSG_VOLUME_ENVELOPE, PSG_VOLUME_B, PSG_VOLUME_ENVELOPE, PSG_VOLUME_C, 15, PSG_MIXER, %10000110, FX_WAIT, FX_WAIT, FX_WAIT ; Step  0
  defb PSG_NOISE_PERIOD, 15, PSG_TONE_A_FINE,   9, PSG_TONE_A_COARSE,  1, PSG_ENV_FINE, 28, FX_WAIT, FX_WAIT, FX_WAIT ; Step  1
  defb PSG_NOISE_PERIOD, 12, PSG_TONE_A_FINE,  74, PSG_ENV_FINE, 30, FX_WAIT, FX_WAIT, FX_WAIT ; Step  2
  defb PSG_NOISE_PERIOD, 16, PSG_TONE_A_FINE, 139, PSG_ENV_FINE, 32, FX_WAIT, FX_WAIT, FX_WAIT ; Step  3
  defb PSG_NOISE_PERIOD, 13, PSG_TONE_A_FINE, 204, PSG_ENV_FINE, 34, FX_WAIT, FX_WAIT, FX_WAIT ; Step  4
  defb PSG_NOISE_PERIOD, 16, PSG_TONE_A_FINE,  13, PSG_TONE_A_COARSE,  2, PSG_ENV_FINE, 36, FX_WAIT, FX_WAIT, FX_WAIT ; Step  5
  defb PSG_NOISE_PERIOD, 14, PSG_TONE_A_FINE,  78, PSG_ENV_FINE, 38, PSG_VOLUME_C, 14, FX_WAIT, FX_WAIT, FX_WAIT ; Step  6
  defb PSG_NOISE_PERIOD, 17, PSG_TONE_A_FINE, 143, PSG_ENV_FINE, 40, FX_WAIT, FX_WAIT, FX_WAIT ; Step  7
  defb PSG_NOISE_PERIOD, 14, PSG_TONE_A_FINE, 208, PSG_ENV_FINE, 42, FX_WAIT, FX_WAIT, FX_WAIT ; Step  8
  defb PSG_NOISE_PERIOD, 18, PSG_TONE_A_FINE,  17, PSG_TONE_A_COARSE,  3, PSG_ENV_FINE, 44, FX_WAIT, FX_WAIT, FX_WAIT ; Step  9
  defb PSG_NOISE_PERIOD, 15, PSG_TONE_A_FINE,  82, PSG_ENV_FINE, 46, FX_WAIT, FX_WAIT, FX_WAIT ; Step 10
  defb PSG_NOISE_PERIOD, 18, PSG_TONE_A_FINE, 147, PSG_ENV_FINE, 48, FX_WAIT, FX_WAIT, FX_WAIT ; Step 11
  defb PSG_NOISE_PERIOD, 16, PSG_TONE_A_FINE, 212, PSG_ENV_FINE, 50, PSG_VOLUME_C, 13, FX_WAIT, FX_WAIT, FX_WAIT ; Step 12
  defb PSG_NOISE_PERIOD, 19, PSG_TONE_A_FINE,  21, PSG_TONE_A_COARSE,  4, PSG_ENV_FINE, 52, FX_WAIT, FX_WAIT, FX_WAIT ; Step 13
  defb PSG_NOISE_PERIOD, 16, PSG_TONE_A_FINE,  86, PSG_ENV_FINE, 54, FX_WAIT, FX_WAIT, FX_WAIT ; Step 14
  defb PSG_NOISE_PERIOD, 20, PSG_TONE_A_FINE, 151, PSG_ENV_FINE, 56, FX_WAIT, FX_WAIT, FX_WAIT ; Step 15
  defb PSG_NOISE_PERIOD, 17, PSG_TONE_A_FINE, 216, PSG_ENV_FINE, 58, FX_WAIT, FX_WAIT, FX_WAIT ; Step 16
  defb PSG_NOISE_PERIOD, 20, PSG_TONE_A_FINE,  25, PSG_TONE_A_COARSE,  5, PSG_ENV_FINE, 60, FX_WAIT, FX_WAIT, FX_WAIT ; Step 17
  defb PSG_NOISE_PERIOD, 18, PSG_TONE_A_FINE,  90, PSG_ENV_FINE, 62, PSG_VOLUME_C, 12, FX_WAIT, FX_WAIT, FX_WAIT ; Step 18
  defb PSG_NOISE_PERIOD, 21, PSG_TONE_A_FINE, 155, PSG_ENV_FINE, 64, FX_WAIT, FX_WAIT, FX_WAIT ; Step 19
  defb PSG_NOISE_PERIOD, 18, PSG_TONE_A_FINE, 220, PSG_ENV_FINE, 66, FX_WAIT, FX_WAIT, FX_WAIT ; Step 20
  defb PSG_NOISE_PERIOD, 22, PSG_TONE_A_FINE,  29, PSG_TONE_A_COARSE,  6, PSG_ENV_FINE, 68, FX_WAIT, FX_WAIT, FX_WAIT ; Step 21
  defb PSG_NOISE_PERIOD, 19, PSG_TONE_A_FINE,  94, PSG_ENV_FINE, 70, FX_WAIT, FX_WAIT, FX_WAIT ; Step 22
  defb PSG_NOISE_PERIOD, 22, PSG_TONE_A_FINE, 159, PSG_ENV_FINE, 72, FX_WAIT, FX_WAIT, FX_WAIT ; Step 23
  defb PSG_NOISE_PERIOD, 20, PSG_TONE_A_FINE, 224, PSG_ENV_FINE, 74, PSG_VOLUME_C, 11, FX_WAIT, FX_WAIT, FX_WAIT ; Step 24
  defb PSG_NOISE_PERIOD, 23, PSG_TONE_A_FINE,  33, PSG_TONE_A_COARSE,  7, PSG_ENV_FINE, 76, FX_WAIT, FX_WAIT, FX_WAIT ; Step 25
  defb PSG_NOISE_PERIOD, 20, PSG_TONE_A_FINE,  98, PSG_ENV_FINE, 78, FX_WAIT, FX_WAIT, FX_WAIT ; Step 26
  defb PSG_NOISE_PERIOD, 24, PSG_TONE_A_FINE, 163, PSG_ENV_FINE, 80, FX_WAIT, FX_WAIT, FX_WAIT ; Step 27
  defb PSG_NOISE_PERIOD, 21, PSG_TONE_A_FINE, 228, PSG_ENV_FINE, 82, FX_WAIT, FX_WAIT, FX_WAIT ; Step 28
  defb PSG_NOISE_PERIOD, 24, PSG_TONE_A_FINE,  37, PSG_TONE_A_COARSE,  8, PSG_ENV_FINE, 84, FX_WAIT, FX_WAIT, FX_WAIT ; Step 29
  defb PSG_NOISE_PERIOD, 22, PSG_TONE_A_FINE, 102, PSG_ENV_FINE, 86, PSG_VOLUME_C, 10, FX_WAIT, FX_WAIT, FX_WAIT ; Step 30
  defb PSG_NOISE_PERIOD, 25, PSG_TONE_A_FINE, 167, PSG_ENV_FINE, 88, FX_WAIT, FX_WAIT, FX_WAIT ; Step 31
  defb PSG_NOISE_PERIOD, 22, PSG_TONE_A_FINE, 232, PSG_ENV_FINE, 90, FX_WAIT, FX_WAIT, FX_WAIT ; Step 32
  defb PSG_NOISE_PERIOD, 26, PSG_TONE_A_FINE,  41, PSG_TONE_A_COARSE,  9, PSG_ENV_FINE, 92, FX_WAIT, FX_WAIT, FX_WAIT ; Step 33
  defb PSG_NOISE_PERIOD, 23, PSG_TONE_A_FINE, 106, PSG_ENV_FINE, 94, FX_WAIT, FX_WAIT, FX_WAIT ; Step 34
  defb PSG_NOISE_PERIOD, 26, PSG_TONE_A_FINE, 171, PSG_ENV_FINE, 96, FX_WAIT, FX_WAIT, FX_WAIT ; Step 35

  ; Steps 36-50: Dying seismic rumble fadeout (V=15 -> 1 across all 3 channels)
  defb PSG_NOISE_PERIOD, 24, PSG_TONE_A_FINE, 236, PSG_VOLUME_A, 15, PSG_VOLUME_B, 15, PSG_VOLUME_C, 15, FX_WAIT, FX_WAIT, FX_WAIT ; Step 36
  defb PSG_NOISE_PERIOD, 27, PSG_TONE_A_FINE,  45, PSG_TONE_A_COARSE, 10, PSG_VOLUME_A, 14, PSG_VOLUME_B, 14, PSG_VOLUME_C, 14, FX_WAIT, FX_WAIT, FX_WAIT ; Step 37
  defb PSG_NOISE_PERIOD, 24, PSG_TONE_A_FINE, 110, PSG_VOLUME_A, 13, PSG_VOLUME_B, 13, PSG_VOLUME_C, 13, FX_WAIT, FX_WAIT, FX_WAIT ; Step 38
  defb PSG_NOISE_PERIOD, 28, PSG_TONE_A_FINE, 175, PSG_VOLUME_A, 12, PSG_VOLUME_B, 12, PSG_VOLUME_C, 12, FX_WAIT, FX_WAIT, FX_WAIT ; Step 39
  defb PSG_NOISE_PERIOD, 25, PSG_TONE_A_FINE, 240, PSG_VOLUME_A, 11, PSG_VOLUME_B, 11, PSG_VOLUME_C, 11, FX_WAIT, FX_WAIT, FX_WAIT ; Step 40
  defb PSG_NOISE_PERIOD, 28, PSG_TONE_A_FINE,  49, PSG_TONE_A_COARSE, 11, PSG_VOLUME_A, 10, PSG_VOLUME_B, 10, PSG_VOLUME_C, 10, FX_WAIT, FX_WAIT, FX_WAIT ; Step 41
  defb PSG_NOISE_PERIOD, 26, PSG_TONE_A_FINE, 114, PSG_VOLUME_A,  9, PSG_VOLUME_B,  9, PSG_VOLUME_C,  9, FX_WAIT, FX_WAIT, FX_WAIT ; Step 42
  defb PSG_NOISE_PERIOD, 29, PSG_TONE_A_FINE, 179, PSG_VOLUME_A,  8, PSG_VOLUME_B,  8, PSG_VOLUME_C,  8, FX_WAIT, FX_WAIT, FX_WAIT ; Step 43
  defb PSG_NOISE_PERIOD, 26, PSG_TONE_A_FINE, 244, PSG_VOLUME_A,  7, PSG_VOLUME_B,  7, PSG_VOLUME_C,  7, FX_WAIT, FX_WAIT, FX_WAIT ; Step 44
  defb PSG_NOISE_PERIOD, 30, PSG_TONE_A_FINE,  53, PSG_TONE_A_COARSE, 12, PSG_VOLUME_A,  6, PSG_VOLUME_B,  6, PSG_VOLUME_C,  6, FX_WAIT, FX_WAIT, FX_WAIT ; Step 45
  defb PSG_NOISE_PERIOD, 27, PSG_TONE_A_FINE, 118, PSG_VOLUME_A,  5, PSG_VOLUME_B,  5, PSG_VOLUME_C,  5, FX_WAIT, FX_WAIT, FX_WAIT ; Step 46
  defb PSG_NOISE_PERIOD, 30, PSG_TONE_A_FINE, 183, PSG_VOLUME_A,  4, PSG_VOLUME_B,  4, PSG_VOLUME_C,  4, FX_WAIT, FX_WAIT, FX_WAIT ; Step 47
  defb PSG_NOISE_PERIOD, 28, PSG_TONE_A_FINE, 248, PSG_VOLUME_A,  3, PSG_VOLUME_B,  3, PSG_VOLUME_C,  3, FX_WAIT, FX_WAIT, FX_WAIT ; Step 48
  defb PSG_NOISE_PERIOD, 31, PSG_TONE_A_FINE,  57, PSG_TONE_A_COARSE, 13, PSG_VOLUME_A,  2, PSG_VOLUME_B,  2, PSG_VOLUME_C,  2, FX_WAIT, FX_WAIT, FX_WAIT ; Step 49
  defb PSG_NOISE_PERIOD, 28, PSG_TONE_A_FINE, 122, PSG_VOLUME_A,  1, PSG_VOLUME_B,  1, PSG_VOLUME_C,  1, FX_WAIT, FX_WAIT, FX_WAIT ; Step 50

  ; Step 51: Clean cutoff & end stream (clears fx_ptr -> Stage 1 transitions to Won)
  defb PSG_VOLUME_A, 0, PSG_VOLUME_B, 0, PSG_VOLUME_C, 0, FX_END

; --- Player Explosion FX: "Crumbling Fireball" (experimental/fx/explosion3.bas.txt) ---
; 28-step crackling debris rumble (4 VBlanks per step = 112 frames / ~1.87 s at 60 Hz,
; matching MSX BASIC's ~67 ms/step loop speed) with alternating noise grit,
; stuttering volume bursts, and descending bass tone.
fx_player_explosion_data:
  ; Frame 0: Tone A ON, Noise B+C ON
  defb PSG_MIXER, %10001110
  defb PSG_NOISE_PERIOD, 14, PSG_TONE_A_FINE, 44, PSG_TONE_A_COARSE, 1, PSG_VOLUME_A, 13, PSG_VOLUME_B, 15, PSG_VOLUME_C, 15, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  0
  defb PSG_NOISE_PERIOD, 24, PSG_TONE_A_FINE, 129, PSG_VOLUME_A, 10, PSG_VOLUME_B, 12, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  1
  defb PSG_NOISE_PERIOD, 15, PSG_TONE_A_FINE, 214, PSG_VOLUME_A, 9, PSG_VOLUME_B, 11, PSG_VOLUME_C, 14, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  2
  defb PSG_NOISE_PERIOD, 24, PSG_TONE_A_FINE, 43, PSG_TONE_A_COARSE, 2, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  3
  defb PSG_NOISE_PERIOD, 16, PSG_TONE_A_FINE, 128, PSG_VOLUME_A, 11, PSG_VOLUME_B, 13, PSG_VOLUME_C, 13, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  4
  defb PSG_NOISE_PERIOD, 25, PSG_TONE_A_FINE, 213, PSG_VOLUME_A, 8, PSG_VOLUME_B, 10, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  5
  defb PSG_NOISE_PERIOD, 17, PSG_TONE_A_FINE, 42, PSG_TONE_A_COARSE, 3, PSG_VOLUME_A, 7, PSG_VOLUME_B, 9, PSG_VOLUME_C, 12, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  6
  defb PSG_NOISE_PERIOD, 25, PSG_TONE_A_FINE, 127, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  7
  defb PSG_NOISE_PERIOD, 18, PSG_TONE_A_FINE, 212, PSG_VOLUME_A, 9, PSG_VOLUME_B, 11, PSG_VOLUME_C, 11, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  8
  defb PSG_NOISE_PERIOD, 26, PSG_TONE_A_FINE, 41, PSG_TONE_A_COARSE, 4, PSG_VOLUME_A, 6, PSG_VOLUME_B, 8, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step  9
  defb PSG_NOISE_PERIOD, 19, PSG_TONE_A_FINE, 126, PSG_VOLUME_A, 5, PSG_VOLUME_B, 7, PSG_VOLUME_C, 10, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 10
  defb PSG_NOISE_PERIOD, 26, PSG_TONE_A_FINE, 211, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 11
  defb PSG_NOISE_PERIOD, 20, PSG_TONE_A_FINE, 40, PSG_TONE_A_COARSE, 5, PSG_VOLUME_A, 7, PSG_VOLUME_B, 9, PSG_VOLUME_C, 9, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 12
  defb PSG_NOISE_PERIOD, 27, PSG_TONE_A_FINE, 125, PSG_VOLUME_A, 4, PSG_VOLUME_B, 6, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 13
  defb PSG_NOISE_PERIOD, 21, PSG_TONE_A_FINE, 210, PSG_VOLUME_A, 3, PSG_VOLUME_B, 5, PSG_VOLUME_C, 8, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 14
  defb PSG_NOISE_PERIOD, 27, PSG_TONE_A_FINE, 39, PSG_TONE_A_COARSE, 6, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 15
  defb PSG_NOISE_PERIOD, 22, PSG_TONE_A_FINE, 124, PSG_VOLUME_A, 5, PSG_VOLUME_B, 7, PSG_VOLUME_C, 7, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 16
  defb PSG_NOISE_PERIOD, 28, PSG_TONE_A_FINE, 209, PSG_VOLUME_A, 2, PSG_VOLUME_B, 4, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 17
  defb PSG_NOISE_PERIOD, 23, PSG_TONE_A_FINE, 38, PSG_TONE_A_COARSE, 7, PSG_VOLUME_A, 1, PSG_VOLUME_B, 3, PSG_VOLUME_C, 6, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 18
  defb PSG_NOISE_PERIOD, 28, PSG_TONE_A_FINE, 123, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 19
  defb PSG_NOISE_PERIOD, 24, PSG_TONE_A_FINE, 208, PSG_VOLUME_A, 3, PSG_VOLUME_B, 5, PSG_VOLUME_C, 5, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 20
  defb PSG_NOISE_PERIOD, 29, PSG_TONE_A_FINE, 37, PSG_TONE_A_COARSE, 8, PSG_VOLUME_A, 0, PSG_VOLUME_B, 2, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 21
  defb PSG_NOISE_PERIOD, 25, PSG_TONE_A_FINE, 122, PSG_VOLUME_B, 1, PSG_VOLUME_C, 4, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 22
  defb PSG_NOISE_PERIOD, 29, PSG_TONE_A_FINE, 207, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 23
  defb PSG_NOISE_PERIOD, 26, PSG_TONE_A_FINE, 36, PSG_TONE_A_COARSE, 9, PSG_VOLUME_A, 1, PSG_VOLUME_B, 3, PSG_VOLUME_C, 3, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 24
  defb PSG_NOISE_PERIOD, 30, PSG_TONE_A_FINE, 121, PSG_VOLUME_A, 0, PSG_VOLUME_B, 0, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 25
  defb PSG_NOISE_PERIOD, 27, PSG_TONE_A_FINE, 206, PSG_VOLUME_C, 2, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 26
  defb PSG_NOISE_PERIOD, 30, PSG_TONE_A_FINE, 35, PSG_TONE_A_COARSE, 10, FX_WAIT, FX_WAIT, FX_WAIT, FX_WAIT ; Step 27
  defb PSG_VOLUME_A, 0, PSG_VOLUME_B, 0, PSG_VOLUME_C, 0, FX_END ; Silence
