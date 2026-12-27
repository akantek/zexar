<!-- SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 -->
<!-- Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar) -->

# MSX1 SCREEN 2 Horizontal Scroll Strategy

This document outlines the two candidate 8×8 tile-based horizontal scrolling designs for Stage 1 (starting with **Bank 1** only, rows `8..15`), built directly on top of the existing `assets/screenmaps.txt` + `tools/screenmap_parser.py` pipeline.

---

## 1. Hardware Constraints & Design Goals

- **MSX1 8×8 tile scrolling:** The TMS9918A VDP has no hardware pixel-scroll register, so scrolling shifts the Pattern Name Table (`VRAM_PNT`) in 8-pixel (1-tile) increments during VBlank.
  - Bank 0 (`$1800..$18FF`): rows `0..7` (rows `0..2` hold the static HUD scoreboard).
  - Bank 1 (`$1900..$19FF`): rows `8..15` (**256 bytes** — initial scrolling target).
  - Bank 2 (`$1A00..$1AFF`): rows `16..23` (terrain platforms & ground cannons — future extension).
- **Keep `screenmaps.txt` as the source of truth:** Extend `[matrix 1]` rows beyond 32 characters (e.g. `64`, `96`, or `128` columns) while keeping the existing tile/color descriptor system and `draw_screen_map` intact.
- **VBlank budget (60 Hz NTSC = `16.68 ms` total, `~4.46 ms` VBlank):**
  - After BIOS `HTIMI` (`~0.11–1.79 ms`) and `load_sprite_attributes_rotated` (`~0.32 ms`), roughly **`2.35–4.0 ms`** of VBlank remain — plenty for a 256-byte Bank 1 `VRAM_PNT` upload (`~1.5–1.6 ms`).
- **Camera behavior:**
  - **Robot mode (`PLAYER_STATE_ROBOT`):**
    - Holding `RIGHT` when `player X == 160` scrolls the map right (keeping the player pinned at `160`) until `scroll_col == MAP_WIDTH - 32`, after which the robot can walk all the way to the right screen edge.
    - Holding `LEFT` when `player X == 30` scrolls the map left (keeping the player pinned at `30`) until `scroll_col == 0`, after which the robot can walk all the way to the left screen edge.
  - **Spaceship mode (`PLAYER_STATE_SPACESHIP`):**
    - Map scrolls right **automatically** on a fixed frame cadence (e.g., 1 tile every `4` or `6` frames) until reaching `scroll_col == MAP_WIDTH - 32`.

---

## 2. Idea 1: Direct Wide-Matrix Viewport Redraw (Zero Extra RAM)

> Make Bank 1's matrix wider than 32 columns in `screenmaps.txt`. Track `scroll_col`; when scrolling, stream the visible 32×8 window directly from ROM to VRAM during VBlank and refresh `collision_map`.

### How It Works

1. **`assets/screenmaps.txt` & `tools/screenmap_parser.py`:**
   - Allow `[matrix 1]` to have a uniform row width `W >= 32` (e.g. `64`, `96`, or `128`).
   - Emit `stage1_bank1_width` (`W`) and the `8 × W` tile-ID matrix in `src/screenmaps.asm`.
   - `draw_screen_map` loads the initial leftmost 32-column slice (`scroll_col = 0`) at stage startup.
2. **RAM state (`~3 bytes`):**
   - `scroll_col` (1 B): leftmost visible column (`0 .. MAP_WIDTH - 32`).
   - `scroll_timer` (1 B): frame divider controlling scroll speed (e.g. 4 frames/step in spaceship mode, 8 frames/step in robot mode).
   - `scroll_dirty` (1 B): `1` when `scroll_col` changed this frame and Bank 1 needs a VBlank redraw.
3. **Update phase (outside VBlank):**
   - Advance or rewind `scroll_col` based on player form, position (`X == 160` / `X == 30`), and `scroll_timer`.
   - When `scroll_col` changes:
     - Set `scroll_dirty = 1`.
     - Rebuild Bank 1's 256-byte slice of `collision_map` (`$C300..$C3FF`) from the ROM viewport via `bank_flag_lut` (`$C600..$C6FF`).
     - Shift world-anchored entities (enemies, active lasers) horizontally by `∓8 px`.
4. **Render phase (VBlank, only when `scroll_dirty == 1`):**
   - Clear `scroll_dirty`.
   - Latch `VRAM_PNT + 256` (`$1900`).
   - Loop 8 rows: `OTIR` 32 bytes from `HL = map_base + row * MAP_WIDTH + scroll_col`, then advance `HL` by `MAP_WIDTH - 32` to the start of the next row.
   - Total VBlank cost: `256 × 21 + 8 × ~40 ≈ 5,700 T-states` (**`~1.59 ms`**).

### Pros & Cons

- **Pros:**
  - Minimal changes to `screenmap_parser.py` and `stage1.asm`.
  - Virtually zero extra RAM (~3 bytes).
  - Left and right scrolling use the exact same redraw routine (no separate shift-left / shift-right logic).
- **Cons:**
  - Any runtime tile edits made directly in `VRAM_PNT` (such as animated/tracking background cannons or destructible tiles) are overwritten on the next scroll redraw unless re-applied.
  - Raw uncompressed ROM storage (`8 × W` bytes per scrolling bank; e.g., `128` columns = `1,024` bytes per bank).
  - Expanding to 2 or 3 scrolling banks later (`512–768` bytes) will exceed a single VBlank window and require splitting uploads across 2 VBlanks.

---

## 3. Idea 2: Shadow Name Table Buffer + 1-Column Shift (Dynamic-Tile Friendly)

> Keep a 256-byte RAM copy of Bank 1's visible 32×8 tiles. On scroll, shift rows by one byte, fill only the new edge column from ROM, then blast to VRAM.

### How It Works

1. **`assets/screenmaps.txt` & `tools/screenmap_parser.py`:**
   - Same wide `[matrix 1]` format (`W >= 32`) as Idea 1, and easily extensible later to compressed/RLE or metatile-encoded columns because only **1 column (8 bytes)** is decoded per scroll step.
2. **RAM state (`~259 bytes` for Bank 1):**
   - `bank1_pnt_buf` (256 B, e.g. at `$C800..$C8FF` — plenty of free RAM up to `$F37F`): holds the currently visible 32×8 Bank 1 Name Table.
   - `scroll_col` (1 B), `scroll_timer` (1 B), `scroll_dirty` (1 B).
   - At stage startup, `draw_screen_map` initializes both `VRAM_PNT` and `bank1_pnt_buf`.
3. **Update phase (outside VBlank):**
   - On a **scroll right** (`scroll_col++`):
     - For each of the 8 rows in `bank1_pnt_buf`, shift bytes `1..31` left to `0..30` (31-byte `LDIR`) and unpack the 1 newly exposed column (`scroll_col + 31`) from ROM into column `31`.
     - Shift Bank 1's `collision_map` (`$C300..$C3FF`) the same way and look up only the 8 new edge tiles in `bank_flag_lut`.
   - On a **scroll left** (`scroll_col--`):
     - For each of the 8 rows, shift bytes `0..30` right to `1..31` (31-byte `LDDR`) and unpack the 1 newly exposed column (`scroll_col`) from ROM into column `0`.
   - Any dynamic background objects (tracking `cannon0`/`cannon1`, destructible blocks, animated doors) write into `bank1_pnt_buf` so they naturally scroll along with the rest of the map.
   - Shift world-anchored sprites (enemies, active lasers) by `∓8 px` and set `scroll_dirty = 1`.
4. **Render phase (VBlank, only when `scroll_dirty == 1`):**
   - Clear `scroll_dirty`.
   - Latch `VRAM_PNT + 256` (`$1900`) and run **one flat 256-byte `OTIR`** (`ld b, 0` = 256 bytes) straight from `bank1_pnt_buf`.
   - Total VBlank cost: `256 × 21 ≈ 5,376 T-states` (**`~1.50 ms`**).

### Pros & Cons

- **Pros:**
  - Dynamic or destructible background tiles (like the tracking ground cannon in Bank 2) persist automatically as they scroll across the screen.
  - Fastest, fixed-time VBlank transfer (single 256-byte `OTIR` with no row-stride math inside VBlank).
  - Unpacks only **8 tiles per scroll step**, making it easy to add map compression (RLE or 2×2 metatiles) later to fit long stages inside the 16 KB ROM.
  - `collision_map` also only needs 8 new tile lookups per scroll step instead of 256.
- **Cons:**
  - Uses `256` bytes of RAM per scrolling bank (`512` bytes for Banks 1 + 2; still well within MSX1 user RAM).
  - Slightly more code outside VBlank: requires both a shift-left (`LDIR`) and shift-right (`LDDR`) path (`~0.6 ms` outside VBlank per scroll step).

---

## 4. Comparison Summary

| Metric | Idea 1: Direct Wide-Matrix Redraw | Idea 2: Shadow PNT + 1-Column Shift |
|---|---|---|
| **Scroll step** | 8×8 px | 8×8 px |
| **Extra RAM (Bank 1)** | ~3 bytes | ~259 bytes (256 B buffer + 3 B state) |
| **VBlank time (Bank 1)** | ~1.59 ms (8 × 32-byte `OTIR`) | ~1.50 ms (1 × 256-byte `OTIR`) |
| **Outside-VBlank scroll work** | Rebuild 256 `collision_map` bytes (~0.5 ms) | Shift 8 rows + fill 8 edge tiles (~0.6 ms) |
| **Dynamic / destructible tiles** | Overwritten unless re-stamped after scroll | Preserved automatically in `bank1_pnt_buf` |
| **Future map compression (RLE/metatiles)** | Harder (random-access 32×8 window in VBlank) | Easy (decode 1 edge column outside VBlank) |
| **Implementation complexity** | Low (fastest first prototype) | Medium (separate left/right shift helpers) |

---

## 5. Shared Implementation Notes (Both Ideas)

- **World vs. screen coordinates:** Because hardware sprites live in `0..255` screen space, stepping the scroll by `±8 px` requires adjusting active enemies and lasers by `∓8 px` (or storing 16-bit world X coordinates and projecting `screen_x = world_x - scroll_x` each frame) so objects stay anchored to the stage.
- **Keep `bank_flag_lut` preserved:** `draw_screen_map` already builds `bank_flag_lut` (`$C500..$C7FF`) at stage load — keep Bank 1's page (`$C600..$C6FF`) intact during Stage 1 so scrolling can translate newly visible tile IDs into `TILE_PASSABLE` / `TILE_SOLID` flags in O(1) time.
- **Scaling to Bank 2 (and Bank 0 rows 3–7) later:** When scrolling more than 1 bank (`512+` bytes total), either stagger Bank 1 and Bank 2 uploads across consecutive VBlanks (e.g., Bank 1 on frame N, Bank 2 on frame N+1) or upload during the top/bottom border budget while keeping each VBlank burst under `~2 ms`.
