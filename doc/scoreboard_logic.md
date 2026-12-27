<!-- SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 -->
<!-- Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar) -->

# Scoreboard Logic & Implementation

This document explains how the 5-digit `SCORE` and `HISCORE` HUD works in Zexar, why it uses packed BCD with the Z80 `DAA` instruction, how Bank 0 digit tiles are loaded, and how every routine fits into the game loop.

---

## 1. HUD Layout (Bank 0, Row 2)

In `assets/screenmaps.txt` (`stage1_screen`, `[matrix 0]`):

```text
Col:   01234567890123456789012345678901
Row 1: ..SCORE..HISCORE..SHIELD..REST..
Row 2: ..00000....00000.....OFF....00..
```

- **`SCORE`**: 5 digits at Row 2, Columns `2..6` (`SCORE_VRAM = VRAM_PNT + 2 * 32 + 2 = $1842`).
- **`HISCORE`**: 5 digits at Row 2, Columns `11..15` (`HISCORE_VRAM = VRAM_PNT + 2 * 32 + 11 = $184B`).
- Both values are right-aligned under their headers (`SCORE` ends at col 6, `HISCORE` ends at col 15).

---

## 2. Why 3-Byte Packed BCD + `DAA`

A 5-digit decimal number (`00000`–`99999`) is stored in **3 bytes of packed BCD** (little-endian):

| Byte | Digits Stored | Range |
|---|---|---|
| `+0` (`lo`) | Tens & Ones (`d3 d4`) | `$00..$99` (`00..99`) |
| `+1` (`mid`) | Thousands & Hundreds (`d1 d2`) | `$00..$99` (`00..99`) |
| `+2` (`hi`) | Ten-Thousands (`0 d0`) | `$00..$09` (`0..9`) |

Examples:
- `00030` → `$30, $00, $00`
- `12340` → `$40, $23, $01`
- `99999` → `$99, $99, $09`

### Advantages on MSX1 (Z80)
- **Fast decimal addition:** The Z80 `daa` instruction adjusts binary sums directly into BCD in 4 T-states, with carry propagating cleanly into the next byte.
- **No division or modulo:** Extracting all 5 decimal digits for VRAM output is just nibble shifts (`rrca` × 4), `and $0F`, and `add a, ASCII_0`.
- **Direct high-score comparison:** Packed BCD preserves numerical ordering byte-by-byte, so testing `score > hiscore` is just three `cp` checks (`hi` → `mid` → `lo`).
- **Tiny footprint:** Only **7 bytes of RAM** total and **0 CPU/VRAM work** on frames when the score doesn't change.

---

## 3. RAM Variables & Constants

### RAM (`src/ram.asm`)

| Symbol | Size | Lifetime / Reset | Purpose |
|---|---:|---|---|
| `score` | 3 B | Zeroed in `boot` and on every `stage1` entry (`reset_score`) | Current run's 5-digit packed BCD score |
| `hiscore` | 3 B | Zeroed **once in `boot`** (`src/main.asm`) | Highest score across all runs since power-on |
| `score_dirty` | 1 B | Cleared by `reset_score` / `draw_scoreboard_raw` | `1` = redraw `SCORE` & `HISCORE` on next VBlank |

### Constants (`src/scoreboard.asm`)

| Constant | Value | Meaning |
|---|---:|---|
| `SCORE_ENEMY_POINTS` | `$10` | `+10` points per destroyed enemy (packed BCD) |
| `SCORE_ROW` | `2` | Screen tile row (Bank 0) |
| `SCORE_COL` | `2` | First column of 5-digit `SCORE` |
| `HISCORE_COL` | `11` | First column of 5-digit `HISCORE` |
| `SCORE_VRAM` | `$1842` | Name Table address for `SCORE` |
| `HISCORE_VRAM` | `$184B` | Name Table address for `HISCORE` |

---

## 4. Loading Digits `0–9` into Bank 0

`tools/screenmap_parser.py` only emits `@font` glyphs that actually appear in `[matrix 0]`, so `draw_screen_map` loads `'0'` (at tile `$0D`) but does **not** load `'1'..'9'`.

Because Stage 1's Bank 0 only uses tile IDs `0..14`, ASCII slots `48..57` (`ASCII_0`..`ASCII_0 + 9`) are completely free:
1. During Stage 1's blanked-display setup (`DI`), `stage1` calls `load_digits_font` (`src/text.asm`) with `DE = VRAM_PGT_BANK0`.
2. `load_digits_font` copies the 10 contiguous digit patterns (`_font_0_pattern`..`_font_9_pattern`, 80 bytes) into `VRAM_PGT_BANK0 + 48 * 8` and colors them with `text_font_color` (gray/white gradient on black) in `VRAM_CT_BANK0 + 48 * 8`.
3. `stage1` then calls `reset_score` and `draw_scoreboard_raw` while interrupts are still disabled so the very first visible frame already shows `00000` for `SCORE` and the persisted `HISCORE`.

---

## 5. Routines & Frame Lifecycle

### `src/scoreboard.asm`

- **`reset_score`:** Zeroes all 3 bytes of `score` and clears `score_dirty`, leaving `hiscore` untouched.
- **`add_score` (Input: `A` = packed BCD points `$00..$99`, preserves `BC, DE`):**
  1. Adds `A` to `score[0]` + `daa`; propagates carry into `score[1]` + `daa`; propagates carry into `score[2]`.
  2. If `score[2] >= 10` (overflow past `99999`), clamps `score` to `$99, $99, $09` (`99999`).
  3. Compares `score` vs. `hiscore` (`hi` → `mid` → `lo`); if `score > hiscore`, copies all 3 bytes to `hiscore`.
  4. Sets `score_dirty = 1`.
- **`draw_scoreboard` / `draw_scoreboard_raw`:**
  - `draw_scoreboard` wraps `draw_scoreboard_raw` with `di` / `ei` for VBlank use; `draw_scoreboard_raw` is called directly during Stage 1's blanked-display `DI` setup.
  - Clears `score_dirty`, then calls `.write_bcd_5` for `score` (`SCORE_VRAM`) and `hiscore` (`HISCORE_VRAM`).
  - `.write_bcd_5` outputs `score[2] + ASCII_0`, then calls `.write_bcd_2` on `score[1]` and `score[0]` to stream all 5 digits sequentially via the VDP's auto-incrementing write pointer.

### Integration Points
- **Power-on (`src/main.asm` → `boot`):** Zeroes `score`, `hiscore`, and `score_dirty` once.
- **Stage 1 setup (`src/stage1.asm`):** Calls `load_digits_font` (`VRAM_PGT_BANK0`), `reset_score`, and `draw_scoreboard_raw`.
- **Enemy kill (`src/enemy.asm` → `explode_enemy`):** Tail-jumps to `add_score` with `A = SCORE_ENEMY_POINTS` (`$10`), awarding `+10` points once per enemy (only `ENEMY_STATE_ALIVE` enemies can trigger `explode_enemy`).
- **VBlank render (`src/stage1.asm` → `.stage1_loop`):** Checks `score_dirty` and calls `draw_scoreboard` only when dirty.

---

## 6. Performance Summary

- **Normal frames (no kill):** `~20 T-states` (`score_dirty == 0` check only, `0` VRAM writes).
- **Kill frame (Update):** `add_score` takes `~120–160 T-states` (`~0.04 ms`).
- **Kill frame (VBlank):** `draw_scoreboard` writes 10 tiles (5 `SCORE` + 5 `HISCORE`) in `~320 T-states` (`~0.09 ms`).
