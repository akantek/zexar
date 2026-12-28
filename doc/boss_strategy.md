<!-- SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 -->
# Final Stage Boss Definition Strategy (MSX1 SCREEN 2)

This document defines the asset format and runtime architecture for large tile-based stage bosses (`assets/bosses.txt`), following the same workflow as `assets/screenmaps.txt` and `tools/screenmap_parser.py`.

---

## 1. Design Decisions

1. **Dedicated Pinned Tile ID Range (`$80..$BF`):**
   - Stage 1 currently uses:
     - **Bank 0** (rows `0..7`): `$00..$0E` plus digits `$30..$39` (`48..57`, loaded by `load_digits_font`).
     - **Bank 1** (rows `8..15`): `$00..$02` (free from `$03..$FF` during gameplay).
     - **Bank 2** (rows `16..23`): `$00..$1B` (includes `cannon0..5`, free from `$1C..$FF`).
   - Boss tiles are pinned to a shared free range starting at **`$80..$BF` (`128..191`)**, which stays clear of `$00..$39` and ASCII `'A'..'Z'` (`65..90`).
   - At boss spawn/stage init, the boss patterns, colors, and collision flags are uploaded to **Bank 0 and Bank 1** (`VRAM_PGT_BANK0/1`, `VRAM_CT_BANK0/1`, and the corresponding `bank_flag_lut` pages in `$C500..$C7FF`). Extending to **Bank 2** later only requires loading the same descriptor into `VRAM_PGT_BANK2` / `VRAM_CT_BANK2` and its `bank_flag_lut` page.
   - Because tile IDs are identical across banks, a single `W × H` boss grid can span Bank 0 (rows `3..7` below the HUD) and Bank 1 (rows `8..15`)—and later Bank 2 (rows `16..23`)—without remapping IDs per row.

2. **Anchored Tile Hull + Hardware Sprite Parts (Option A):**
   - **Tile hull:** Drawn as an anchored `W × H` tile matrix in `VRAM_PNT` (`$1800`) and mirrored into `collision_map` (`$C200..$C4FF`) for fast tile collision. No runtime tile-shifting across 8×8 boundaries is required.
   - **Sprite overlays:** Moving/animated pieces—such as a pulsing weak core, articulated jaws/arms, turrets, and boss projectiles—use MSX hardware sprites overlaid on top of the tile hull.

3. **Hit Flash Feedback (`VRAM_CT_BANK*`):**
   - When the boss takes damage, its Color Table entries in the loaded banks (`VRAM_CT_BANK0/1`, and `BANK2` if enabled) are overwritten during VBlank with a flash palette (e.g., `WHITE, BLACK` × 8) for ~6–10 frames (matching the pattern used by `draw_cannon_color` and `CANNON_FLASH_FRAMES = 10` in `src/cannon.asm`), then restored to each tile's normal palette from the boss descriptor.

---

## 2. Proposed `assets/bosses.txt` Format

Boss tile bitmaps still live in `assets/tiles.txt` (regenerated into `src/tilesheet.asm` via `tools/tiles.sh`), keeping all 8×8 tile graphics in one place. `assets/bosses.txt` assembles those tiles into named boss structures:

```text
-- stage1_boss
[anchor]
x = 20
y = 4
tile_base = $80
banks = 0, 1
flash_frames = 10

[palette armor_color]
WHITE,      BLACK
GRAY,       DARK_BLUE
GRAY,       BLACK
LIGHT_BLUE, DARK_BLUE
DARK_BLUE,  BLACK
GRAY,       DARK_BLUE
GRAY,       BLACK
BLACK,      BLACK

[palette core_color]
LIGHT_RED,  DARK_RED
LIGHT_RED,  BLACK
RED,        BLACK
DARK_RED,   BLACK
DARK_RED,   BLACK
RED,        BLACK
LIGHT_RED,  BLACK
WHITE,      RED

[palette flash_color]
WHITE, BLACK
WHITE, BLACK
WHITE, BLACK
WHITE, BLACK
WHITE, BLACK
WHITE, BLACK
WHITE, BLACK
WHITE, BLACK

[tiles]
. = empty (passable)
A = boss_hull_tl @armor_color
B = boss_hull_top @armor_color
C = boss_core_tile (weak) @core_color
...

; Use either a single [grid] or multiple [frame N] sections:
[frame 0]
ABBB...
ACC...
...

[frame 1]
...
```

### Key Fields
- **`tile_base` (`$80`):** First tile ID assigned sequentially to the boss's `[tiles]` symbols (`$80, $81, ...`).
- **`banks` (`0, 1`, optional `2`):** Which SCREEN 2 banks receive the boss's patterns, palettes, and `bank_flag_lut` entries.
- **`. = empty`:** Sentinel glyph meaning "leave background tile untouched" (transparent / non-overwriting stamp when drawing `[grid]` onto `VRAM_PNT` and `collision_map`).
- **`[palette ...]`:** Reuses the exact same 8-row `FG, BG` format and deduplication approach as `assets/screenmaps.txt` (plus a dedicated flash palette such as `boss_flash_color`).

---

## 3. Collision & Weak-Point Handling

Two clean ways to handle hits against the boss:

1. **Sprite Weak Core + Solid/Lethal Tile Hull (Simplest):**
   - Hull tiles in `assets/tiles.txt` use `solid` (blocks player lasers without dealing damage) or `lethal` (damages/kills player on contact).
   - A hardware sprite weak core sits over the opening in the tile hull. Player lasers hitting the weak-core sprite trigger `hit_boss` (decrement HP, set `boss_flash_timer`, play SFX) and flash the entire tile hull.
2. **Tile-Based Weak Point (Optional):**
   - Designate specific `[tiles]` entries (or add a `TILE_WEAK` / `weak` flag = `$03` alongside `passable=0`, `solid=1`, `lethal=2`) so hits on exposed tile cells also damage the boss.

---

## 4. Emitted Assembly Data (`src/bosses.asm`)

`tools/boss_parser.py` (invoked by `tools/bosses.sh`) validates tile names against `assets/tiles.txt`, checks `tile_base + tile_count <= $C0` (staying within `$80..$BF`), deduplicates 8-byte palettes, and generates:

1. **Dimensions & Constants:**
   - `<boss>_ANCHOR_X`, `<boss>_ANCHOR_Y`, `<boss>_WIDTH`, `<boss>_HEIGHT`
   - `<boss>_TILE_BASE`, `<boss>_TILE_COUNT`, `<boss>_BANK_MASK`, `<boss>_FLASH_FRAMES`, `<boss>_FRAME_COUNT`
2. **Tile Descriptor Table (`<boss>_tiles`):**
   - `tile_count` entries of `(pattern_ptr, normal_color_ptr, tile_flag)`.
   - Used once at boss load to upload patterns/colors into the target banks' `VRAM_PGT_BANK*` / `VRAM_CT_BANK*` and `bank_flag_lut`, and reused whenever restoring normal colors after a hit flash ends.
3. **Frame & Stamp Grids (`<boss>_frames`, `<boss>_frame_N`, `<boss>_grid`):**
   - `<boss>_frames`: pointer table (`defw`) to `<boss>_frame_0 .. <boss>_frame_{K-1}` (with `<boss>_grid` aliased to `<boss>_frame_0`).
   - Each frame is a `W × H` byte matrix containing assigned tile IDs (`$80+`) or `BOSS_EMPTY_TILE` (`$FF` sentinel to skip writing over background tiles) for stamping into `VRAM_PNT` and `collision_map`.
4. **Flash Palette Alias (`<boss>_flash_color`):**
   - 8-byte palette block streamed across `tile_base .. tile_base + tile_count - 1` during VBlank while `boss_flash_timer > 0`.

---

## 5. Runtime Flow Summary

1. **Boss Spawn:**
   - Upload `<boss>_tiles` into `VRAM_PGT_BANK0/1` and `VRAM_CT_BANK0/1` (and `BANK2` if configured) at `tile_base`, and populate `bank_flag_lut` for banks 0 and 1.
   - Stamp `<boss>_grid` into `VRAM_PNT` (`$1800`) and `collision_map` (`$C200..$C4FF`) at `(ANCHOR_X, ANCHOR_Y)`.
2. **On Hit:**
   - Decrement boss HP; set `boss_flash_timer = <flash_frames>` and `boss_flash_dirty = 1`.
3. **During VBlank (`update_boss_flash`):**
   - When `boss_flash_dirty != 0`, stream either `<boss>_flash_color` (if flashing) or each tile's `normal_color_ptr` from `<boss>_tiles` (if flash ended) into `VRAM_CT_BANK0/1` (and `BANK2` if enabled) starting at `tile_base * 8`, then clear `boss_flash_dirty`.
4. **On Boss Defeat:**
   - Clear the `<boss>_grid` rectangle in `VRAM_PNT` and `collision_map` back to passable background tiles (or trigger stage clear / explosion sequence).
