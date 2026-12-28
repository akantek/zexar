<!-- SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 -->
<!-- Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar) -->

# MSX1 Standard 64 KB Memory Model (Z80 Address Space & RAM)

The MSX1 uses a Zilog Z80A CPU with a **64 KB (`$0000`–`$FFFF`) logical address space** divided into four independent **16 KB pages (Pages 0–3)**. Unlike the TMS9918A's separate 16 KB VRAM (accessed through ports `$98`/`$99`, documented in [SCREEN2.md](SCREEN2.md)), all ROM, RAM, and system work areas share this 64 KB Z80 address space through the MSX **slot mechanism**.

## Visual 64 KB Address Space (4 × 16 KB Pages)

```text
Address   Size (Hex)   Page    Typical MSX1 Cartridge Layout          64 KB RAM / BASIC Layout
--------  -----------  ------  +------------------------------------+ +------------------------------------+
$0000                  Page 0  | MSX BIOS ROM (Slot 0)              | | MSX BIOS ROM (Slot 0)              |
          16 KB        ($0000) | Interrupts, VDP/PSG/IO routines,   | | (Can be switched to RAM in         |
          ($4000)              | lower half of MSX BASIC            | |  MSX-DOS / all-RAM mode)           |
$3FFF                  ------  +------------------------------------+ +------------------------------------+
$4000                  Page 1  | Cartridge ROM (16/32 KB)           | | MSX BASIC Interpreter ROM (Slot 0) |
          16 KB        ($4000) | OR MSX BASIC ROM if cart is only   | | (Can be switched to RAM in         |
          ($4000)              | mapped in Page 2 (e.g., ZEXAR)     | |  MSX-DOS / all-RAM mode)           |
$7FFF                  ------  +------------------------------------+ +------------------------------------+
$8000                  Page 2  | Cartridge ROM (upper 16 KB of      | | Main RAM (16 KB)                   |
          16 KB        ($8000) | 32 KB cart, OR 16 KB cart at $8000 | | MSX BASIC program/variables area   |
          ($4000)              | such as ZEXAR)                     | | (on 32 KB / 64 KB MSX1 machines)   |
$BFFF                  ------  +------------------------------------+ +------------------------------------+
$C000                  Page 3  | User RAM + Stack ($C000–$F37F)     | | User RAM + Stack ($C000–$F37F)     |
          13,184 B     ($C000) | 12.875 KB free; SP starts at $F380 | | Continues BASIC area / machine     |
          ($3380)              | and grows downward                 | | code buffers                       |
$F37F                          +------------------------------------+ +------------------------------------+
$F380                          | MSX BIOS / BASIC System Work Area  | | MSX BIOS / BASIC System Work Area  |
           3,199 B             | System vars, VDP mirrors, keyboard | | System vars, VDP mirrors, hooks    |
          ($0C7F)              | buffers, HTIMI/HKEYI hooks         | | ($F380–$FFFE)                      |
$FFFE                          +------------------------------------+ +------------------------------------+
$FFFF        1 B               | Secondary Slot Register (SLTSL)    | | Secondary Slot Register (SLTSL)    |
                       ------  +------------------------------------+ +------------------------------------+
```

---

## Page & Slot Architecture

The Z80 can only address 64 KB at a time, so MSX1 maps each of the four 16 KB pages independently to one of **4 Primary Slots (`0`–`3`)** via **PPI Port A (`$A8`)**.

| Page | Address Range | Size | PPI `$A8` Bits | Typical Use |
| :---: | :---: | :---: | :---: | :--- |
| **Page 0** | `$0000`–`$3FFF` | 16 KB (`$4000`) | Bits `1–0` | Main BIOS ROM (Slot 0); RAM in MSX-DOS / all-RAM mode |
| **Page 1** | `$4000`–`$7FFF` | 16 KB (`$4000`) | Bits `3–2` | MSX BASIC ROM or Cartridge ROM (`"AB"` header at `$4000`) |
| **Page 2** | `$8000`–`$BFFF` | 16 KB (`$4000`) | Bits `5–4` | Cartridge ROM (`"AB"` header at `$8000`, or upper half of 32 KB ROM) or User RAM |
| **Page 3** | `$C000`–`$FFFF` | 16 KB (`$4000`) | Bits `7–6` | **Always Main RAM** during normal BIOS/cartridge operation |

### Primary & Secondary (Expanded) Slots

* **Primary Slot Register (`OUT ($A8), A` / `IN A, ($A8)`):**
  ```text
  Bit:    7   6   5   4   3   2   1   0
        +-------+-------+-------+-------+
        | Page3 | Page2 | Page1 | Page0 |   (2-bit primary slot ID 0..3 per page)
        +-------+-------+-------+-------+
  ```
* **Secondary (Expanded) Slot Register (`$FFFF`):** Any primary slot can be subdivided into 4 subslots (`0`–`3`), giving up to 16 logical slots (64 KB × 16 = 1 MB addressable space on MSX1).
  * When an expanded primary slot is selected in Page 3, address **`$FFFF` is NOT RAM** — it is the hardware subslot register for that primary slot (bit layout matches `$A8`; reading `$FFFF` returns the **bitwise inverse** of what was written).
  * Always inspect `EXPTBL` (`$FCC1`–`$FCC4`) or use BIOS slot calls (`ENASLT` `$0024`, `RDSLT` `$000C`, `WRSLT` `$0014`, `CALSLT` `$001C`) when switching slots across machines.

### MSX1 Physical RAM Configurations

| Machine RAM | Physical Pages Populated in RAM Slot | Available Under MSX BASIC (No Disk) | Notes |
| :---: | :--- | :---: | :--- |
| **8 KB** | `$E000`–`$FFFF` (upper half of Page 3) | ~4.8 KB | Minimum MSX1 spec (rare) |
| **16 KB** | `$C000`–`$FFFF` (Page 3) | ~12.8 KB | Common early MSX1 machines |
| **32 KB** | `$8000`–`$FFFF` (Pages 2–3) | ~28.8 KB | Mid-range MSX1 machines |
| **64 KB** *(Standard)* | `$0000`–`$FFFF` (Pages 0–3) | ~28.8 KB in BASIC / ~60+ KB in MSX-DOS | Standard MSX1 configuration; Pages 0–1 RAM sit behind BIOS/BASIC ROM until paged in |

> **Portability Rule for Cartridge Games:** Keeping all game RAM inside **Page 3 (`$C000`–`$F37F`)** works out of the box on **every** 16 KB, 32 KB, and 64 KB MSX1 (as well as MSX2/2+/turboR), without needing to bank-switch RAM into Pages 0–2.

---

## Page 3 Detailed Memory Map (`$C000`–`$FFFF`)

```text
Address   Size (Hex)   Region / Role
--------  -----------  +--------------------------------------------------+
$C000                  | Free User RAM                                    |
          13,184 B     | Game variables, shadow SAT, collision maps,      |
          ($3380)      | scratch buffers                                  |
                       |                                                  |
                       |   ... grows upward from $C000                    |
                       |                                                  |
                       |   ... Z80 Stack grows downward from $F380        |
$F37F                  +--------------------------------------------------+
$F380                  | System Variables & VDP Mirrors ($F380–$F417)     |
           152 B       | CLIKSW, RG0SAV..RG7SAV, STATFL, FORCLR/BAKCLR,   |
          ($0098)      | SCREEN 0–3 VRAM base tables                      |
$F417                  +--------------------------------------------------+
$F418                  | BASIC Interpreter & Keyboard Buffers             |
          2,104 B      | Line/string buffers, OLDKEY ($FBDA),             |
          ($0838)      | NEWKEY ($FBE5), KEYBUF ($FBF0)                   |
$FC47                  +--------------------------------------------------+
$FC48                  | Memory Limits, Timer & Slot Tables               |
           338 B       | BOTTOM ($FC48), HIMEM ($FC4A), JIFFY ($FC9E),    |
          ($0152)      | EXPTBL ($FCC1), SLTTBL ($FCC5)                   |
$FD99                  +--------------------------------------------------+
$FD9A                  | BIOS / BASIC Interrupt & System Hooks            |
           560 B       | HKEYI ($FD9A), HTIMI ($FD9F), and ~110 5-byte    |
          ($0230)      | RAM hooks ($C9 RET by default)                   |
$FFC9                  +--------------------------------------------------+
$FFCA                  | Extended BIOS Hook (EXTBIO) & Reserved           |
            53 B       | System extension hook ($FFCA)                    |
          ($0035)      |                                                  |
$FFFE                  +--------------------------------------------------+
$FFFF        1 B       | Secondary Slot Select Register (SLTSL)           |
                       +--------------------------------------------------+
```

---

## Key MSX1 System Variables & Hooks Reference (`$F380`–`$FFFF`)

| Address | Symbol | Size | Description |
| :---: | :--- | :---: | :--- |
| `$F380` | `RDPRIM` | — | Start of MSX System Work Area; standard initial `SP` (`LD SP, $F380`) |
| `$F3C7`–`$F3D0` | `GRPNAM`..`GRPPAT` | 10 B | Default VRAM table base addresses for `SCREEN 2` |
| `$F3DB` | `CLIKSW` | 1 B | Keyboard click switch (`0` = Off, non-zero = On) |
| `$F3DF`–`$F3E6` | `RG0SAV`–`RG7SAV` | 8 B | RAM mirrors of VDP write-only registers `R#0`–`R#7` (`RG1SAV` = `$F3E0`) |
| `$F3E7` | `STATFL` | 1 B | Mirror of VDP Status Register `S#0` (updated by BIOS VBlank ISR) |
| `$F3E8` | `TRGFLG` | 1 B | Joystick / Spacebar trigger state |
| `$F3E9` | `FORCLR` | 1 B | Foreground color (`0`–`15`, used by `CHGMOD`/`CHGCLR`) |
| `$F3EA` | `BAKCLR` | 1 B | Background color (`0`–`15`) |
| `$F3EB` | `BDRCLR` | 1 B | Border / backdrop color (`0`–`15`) |
| `$FBDA` | `OLDKEY` | 11 B | Previous keyboard matrix snapshot (rows 0–10) |
| `$FBE5` | `NEWKEY` | 11 B | Current keyboard matrix snapshot (rows 0–10) |
| `$FBF0` | `KEYBUF` | 40 B | Circular keyboard input buffer |
| `$FC48` | `BOTTOM` | 2 B | Start of usable RAM (`$8000` on 32/64 KB, `$C000` on 16 KB) |
| `$FC4A` | `HIMEM` | 2 B | Highest free RAM address below system work area (usually `$F380`, lower if disk controller is present) |
| `$FC9E` | `JIFFY` | 2 B | 16-bit frame counter incremented every VBlank (50/60 Hz) |
| `$FCC1` | `EXPTBL` | 4 B | Slot expansion flags for primary slots 0–3 (bit 7 = `1` if expanded) |
| `$FCC5` | `SLTTBL` | 4 B | Mirrors of secondary slot register (`$FFFF`) for primary slots 0–3 |
| `$FD9A` | `HKEYI` | 5 B | Hardware IRQ hook (runs on every interrupt before VDP check) |
| `$FD9F` | `HTIMI` | 5 B | VBlank timer hook (runs every VBlank at 50/60 Hz; chain to saved bytes!) |
| `$FFCA` | `EXTBIO` | 5 B | Extended BIOS dispatcher hook |
| `$FFFF` | `SLTSL` | 1 B | Secondary Slot Select Register (memory-mapped hardware register) |

---

## ZEXAR Memory Map (Current Usage)

ZEXAR is a **16 KB cartridge ROM** assembled at `org $8000` ([rom.asm](../src/rom.asm)) and uses **Page 3 RAM** ([ram.asm](../src/ram.asm)) with `LD SP, $F380` ([main.asm](../src/main.asm)).

| Region | Start | End | Size (Bytes) | Description |
| :--- | :---: | :---: | :---: | :--- |
| **BIOS ROM (Page 0)** | `$0000` | `$3FFF` | 16,384 | MSX1 BIOS (`CHGMOD`, `DISSCR`, `ENASCR`, `LDIRVM`, `WRTVRM`, VBlank ISR) |
| **Page 1** | `$4000` | `$7FFF` | 16,384 | Unused by ZEXAR (MSX BASIC ROM; available if ROM expands to 32 KB) |
| **ZEXAR ROM (Page 2)** | `$8000` | `$BFFF` | 16,384 | Cartridge header (`"AB"` at `$8000`), game code, tiles, fonts, sprites, screenmaps, boss data |
| **`old_htimi`** | `$C000` | `$C004` | 5 | Saved 5-byte original BIOS `HTIMI` hook (`$C005`–`$C009` reserved) |
| **Game Variables** | `$C00A` | `$C058` | 79 | Frame/VSync flags, player, lasers, enemies, cannon, boss, beams, score, lives, `fx_ptr` |
| *(Gap / Reserved)* | `$C059` | `$C11F` | 199 | Room for additional game variables before `shadow_sat` |
| **`shadow_sat`** | `$C120` | `$C19F` | 128 | Shadow Sprite Attribute Table (`32 sprites × 4 bytes`) |
| *(Alignment Gap)* | `$C1A0` | `$C1FF` | 96 | Padding to page-align `collision_map` on `$C200` |
| **`collision_map`** | `$C200` | `$C4FF` | 768 | Page-aligned `32×24` tile collision flags (`TILE_PASSABLE`/`SOLID`/`LETHAL`/`WEAK`) |
| **`bank_flag_lut`** | `$C500` | `$C7FF` | 768 | Page-aligned `3×256` scratch LUT used during screen map loading |
| **Free RAM & Stack** | `$C800` | `$F37F` | 11,136 | Free Page 3 RAM; stack starts at `$F380` (`PUSH` writes `$F37F` downward) |
| **MSX System Work Area** | `$F380` | `$FFFF` | 3,200 | Preserved intact for BIOS routines, `RG1SAV`, `HTIMI`, and slot hardware (`$FFFF`) |

---

## Important MSX1 Memory Rules & Pitfalls

1. **Initialize Stack at `$F380`, Never `$0000` or `$FFFF`:**
   `LD SP, $F380` is safe because Z80 `PUSH`/`CALL` pre-decrements `SP`, writing first to `$F37F` and `$F37E`. Letting `SP` wrap to `$FFFF` overwrites the secondary slot register and crashes expanded-slot machines.
2. **Preserve `$F380`–`$FFFF` While Using BIOS:**
   As long as you call MSX BIOS routines (`CHGMOD`, `DISSCR`, `ENASCR`, `LDIRVM`) or keep interrupts enabled (`EI`, which runs the BIOS VBlank ISR and `HTIMI`), never write into `$F380`–`$FFFF` outside documented variables and hooks.
3. **Disk Drives Lower `HIMEM` (`$FC4A`):**
   If a floppy controller ROM is present on boot, the disk BIOS allocates work space just below `$F380`. Cartridge games that never call disk BIOS (like ZEXAR) can safely reclaim `$C000`–`$F37F` after taking control in `main` (and setting `LD SP, $F380`), provided disk hooks are not relied upon.
4. **Separate 16 KB VRAM vs. 64 KB Main Memory:**
   VRAM (`$0000`–`$3FFF` inside the TMS9918A VDP) is **not** mapped into the Z80's `$0000`–`$3FFF` address space. Reading/writing VRAM always goes through VDP I/O ports `$98`/`$99` (or BIOS `LDIRVM`/`WRTVRM`).
5. **Expanding ZEXAR Beyond 16 KB:**
   Moving to a **32 KB ROM** (`org $4000`, spanning Pages 1 and 2, `$4000`–`$BFFF`) doubles code/data capacity while keeping the exact same Page 3 RAM layout (`$C000`–`$F37F`).
