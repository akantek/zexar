<!-- SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 -->
<!-- Required Notice: Copyright (c) 2026 Antonio Kantek ([https://github.com/akantek/zexar](https://github.com/akantek/zexar)) -->

# MSX SCREEN 2 (TMS9918A Graphics II) — VRAM Memory Map

Default 16 KB (`$0000`–`$3FFF`) video memory layout initialized by MSX BIOS `SCREEN 2` (`256×192` pixels, `32×24` tiles, split into three `32×8` character banks).

## Visual VRAM Layout

```text
Address   Size (Hex)   VRAM Region
--------  -----------  +--------------------------------------------------+
$0000                  | Pattern Generator Table — Bank 0 (Rows  0–7)     |
          2048 ($0800) | 256 tile patterns × 8 bytes                      |
$07FF                  +--------------------------------------------------+
$0800                  | Pattern Generator Table — Bank 1 (Rows  8–15)    |
          2048 ($0800) | 256 tile patterns × 8 bytes                      |
$0FFF                  +--------------------------------------------------+
$1000                  | Pattern Generator Table — Bank 2 (Rows 16–23)    |
          2048 ($0800) | 256 tile patterns × 8 bytes                      |
$17FF                  +--------------------------------------------------+
$1800                  | Pattern Name Table (Screen Map)                  |
           768 ($0300) | 32 cols × 24 rows (1 byte per tile)              |
$1AFF                  +--------------------------------------------------+
$1B00                  | Sprite Attribute Table (SAT)                     |
           128 ($0080) | 32 sprites × 4 bytes (Y, X, Pattern, EC+Color)   |
$1B7F                  +--------------------------------------------------+
$1B80                  | Unused / Free VRAM                               |
          1152 ($0480) | Available for scratch buffers or extra data      |
$1FFF                  +--------------------------------------------------+
$2000                  | Color Table — Bank 0 (Rows  0–7)                 |
          2048 ($0800) | 256 tiles × 8 bytes (1 FG/BG color byte per row) |
$27FF                  +--------------------------------------------------+
$2800                  | Color Table — Bank 1 (Rows  8–15)                |
          2048 ($0800) | 256 tiles × 8 bytes (1 FG/BG color byte per row) |
$2FFF                  +--------------------------------------------------+
$3000                  | Color Table — Bank 2 (Rows 16–23)                |
          2048 ($0800) | 256 tiles × 8 bytes (1 FG/BG color byte per row) |
$37FF                  +--------------------------------------------------+
$3800                  | Sprite Pattern Generator Table                   |
          2048 ($0800) | 256 (8×8) patterns or 64 (16×16) patterns        |
$3FFF                  +--------------------------------------------------+
```

## Address Reference Table

| Region | Start | End | Size (Bytes) | Size (Hex) | VDP Reg | BIOS Var | Notes |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| **Pattern Generator — Bank 0** | `$0000` | `$07FF` | 2,048 | `$0800` | `R#4 = $03` | `GRPCGP` (`$F3CB`) | Top third of screen (rows 0–7) |
| **Pattern Generator — Bank 1** | `$0800` | `$0FFF` | 2,048 | `$0800` | `R#4 = $03` | — | Middle third of screen (rows 8–15) |
| **Pattern Generator — Bank 2** | `$1000` | `$17FF` | 2,048 | `$0800` | `R#4 = $03` | — | Bottom third of screen (rows 16–23) |
| **Pattern Name Table (PNT)** | `$1800` | `$1AFF` | 768 | `$0300` | `R#2 = $06` | `GRPNAM` (`$F3C7`) | 32×24 tile grid; `$1800`–`$18FF` = Bank 0, `$1900`–`$19FF` = Bank 1, `$1A00`–`$1AFF` = Bank 2 |
| **Sprite Attribute Table (SAT)** | `$1B00` | `$1B7F` | 128 | `$0080` | `R#5 = $36` | `GRPATR` (`$F3CD`) | 32 hardware sprites × 4 bytes (`Y = $D0` hides sprite and all following sprites) |
| **Unused / Free** | `$1B80` | `$1FFF` | 1,152 | `$0480` | — | — | Unallocated by BIOS in SCREEN 2 |
| **Color Table — Bank 0** | `$2000` | `$27FF` | 2,048 | `$0800` | `R#3 = $FF` | `GRPCOL` (`$F3C9`) | Top third colors; high nibble = FG (`1`), low nibble = BG (`0`) |
| **Color Table — Bank 1** | `$2800` | `$2FFF` | 2,048 | `$0800` | `R#3 = $FF` | — | Middle third colors |
| **Color Table — Bank 2** | `$3000` | `$37FF` | 2,048 | `$0800` | `R#3 = $FF` | — | Bottom third colors |
| **Sprite Pattern Table (SPT)** | `$3800` | `$3FFF` | 2,048 | `$0800` | `R#6 = $07` | `GRPPAT` (`$F3CF`) | 256 × 8-byte patterns (64 sprites in 16×16 mode, 32 bytes each) |

## Default VDP Registers (SCREEN 2)

| Register | Default | Bit Breakdown / Role |
| :---: | :---: | :--- |
| `R#0` | `$02` | `M3 = 1` (enables Graphics II mode) |
| `R#1` | `$E2` | 16 KB VRAM (`1`), Display ON (`1`), VBlank IRQ ON (`1`), `16×16` sprites (`$E0` for `8×8`) |
| `R#2` | `$06` | Name Table base = `$06 × $0400 = $1800` |
| `R#3` | `$FF` | Color Table base = `$2000` (bit 7 = `1`), mask `$7F` (3 full banks) |
| `R#4` | `$03` | Pattern Table base = `$0000` (bit 2 = `0`), mask `$03` (3 full banks) |
| `R#5` | `$36` | Sprite Attribute Table base = `$36 × $0080 = $1B00` |
| `R#6` | `$07` | Sprite Pattern Table base = `$07 × $0800 = $3800` |
| `R#7` | `$00` | Border / backdrop color (low nibble) |

## Quick Format Reference

* **Color Table byte (per 8-pixel tile row):** `FFFFBBBB` — bits 7–4 set color for `1` pixels (foreground), bits 3–0 set color for `0` pixels (background).
* **Sprite Attribute entry (4 bytes):**
  * `+0`: `Y` coordinate (`actual_y - 1`; `$FF` = top row `0`, `$D0` = stop rendering remaining sprites)
  * `+1`: `X` coordinate (`0`–`255`)
  * `+2`: Pattern index (`0`–`255`; in `16×16` mode, bits 1–0 are ignored so patterns step by `4`)
  * `+3`: `E000CCCC` — bit 7 = Early Clock (shifts sprite left by 32 px), bits 3–0 = sprite color
* **16×16 Sprite Pattern byte order (32 bytes per sprite):**
  * Bytes `0–7`: Top-Left 8×8
  * Bytes `8–15`: Bottom-Left 8×8
  * Bytes `16–23`: Top-Right 8×8
  * Bytes `24–31`: Bottom-Right 8×8

## Screen Tile Banks Visualization (32×24 Tiles / 256×192 Pixels)

Each horizontal third of the screen has its own independent 256-tile Pattern and Color bank. The same tile ID (`$00`–`$FF`) draws from a different VRAM bank depending on which third of the screen it appears in, allowing up to **768 unique 8×8 tiles** simultaneously.

```text
                   Columns: 0                              31  (256 px wide)
                   +----------------------------------------+
  Row  0  (Y=0)    |                                        |  PNT: $1800–$18FF
                   |         BANK 0  (Top Third)            |  PGT: $0000–$07FF
                   |       32 × 8 tiles = 256 tiles         |  CT : $2000–$27FF
  Row  7  (Y=63)   |         Tile IDs: $00 – $FF            |  (256 × 64 px)
                   +----------------------------------------+
  Row  8  (Y=64)   |                                        |  PNT: $1900–$19FF
                   |        BANK 1  (Middle Third)          |  PGT: $0800–$0FFF
                   |       32 × 8 tiles = 256 tiles         |  CT : $2800–$2FFF
  Row 15  (Y=127)  |         Tile IDs: $00 – $FF            |  (256 × 64 px)
                   +----------------------------------------+
  Row 16  (Y=128)  |                                        |  PNT: $1A00–$1AFF
                   |        BANK 2  (Bottom Third)          |  PGT: $1000–$17FF
                   |       32 × 8 tiles = 256 tiles         |  CT : $3000–$37FF
  Row 23  (Y=191)  |         Tile IDs: $00 – $FF            |  (256 × 64 px)
                   +----------------------------------------+

  Tile Lookup (tile ID T = $00..$FF in Bank N, where N = row / 8):

    PNT[$1800 + (row × 32) + col] = T
          │
          ├──► Pattern (8 bytes): $0000 + (N × $0800) + (T × 8)
          └──► Colors  (8 bytes): $2000 + (N × $0800) + (T × 8)
```

## Address Calculation Formulas

Given a tile position `(row, col)` where `row` is `0`–`23` and `col` is `0`–`31` (and optional pixel line `line` in `0`–`7` inside the 8×8 tile):

### 1. General Tile Map Mode (Any Tile ID Stored in PNT)

| Value | Mathematical Formula | Bitwise Equivalent |
| :--- | :--- | :--- |
| **Bank Index (`bank`)** | `floor(row / 8)` | `row >> 3` |
| **Name Table Address (`PNT_addr`)** | `$1800 + (row × 32) + col` | `$1800 + (row << 5) + col` |
| **Tile ID (`id`)** | `VRAM[PNT_addr]` *(byte `$00`–`$FF`)* | `VRAM[PNT_addr]` |
| **Tile Pattern Address (`PGT_addr`)** | `$0000 + (bank × $0800) + (id × 8)` *(+ `line`)* | `(bank << 11) + (id << 3)` *(+ `line`)* |
| **Tile Color Address (`CT_addr`)** | `$2000 + (bank × $0800) + (id × 8)` *(+ `line`)* | `PGT_addr + $2000` |

### 2. Linear 1:1 Bitmap Mode (Each Bank PNT Filled Sequentially `$00`–`$FF`)

When the Pattern Name Table is initialized sequentially (`0..255` repeated across all 3 banks, as MSX BIOS `SCREEN 2` does by default), every screen cell maps to a unique tile and the formulas simplify directly from `(row, col)`:

| Value | Mathematical Formula | Bitwise / Z80 Shortcut |
| :--- | :--- | :--- |
| **Tile ID (`id`)** | `((row mod 8) × 32) + col` | `((row & 7) << 5) \| col` *(low byte of `PNT_addr`)* |
| **Tile Pattern Address (`PGT_addr`)** | `$0000 + (row × 256) + (col × 8)` *(+ `line`)* | `H = row`, `L = (col << 3) \| line` |
| **Tile Color Address (`CT_addr`)** | `$2000 + (row × 256) + (col × 8)` *(+ `line`)* | `H = $20 + row`, `L = (col << 3) \| line` |

### Worked Example (`row = 10`, `col = 5`)

* **Bank:** `floor(10 / 8) = 1` *(Middle Third)*
* **PNT Address:** `$1800 + (10 × 32) + 5 = $1800 + $0145 = $1945`
* **Linear Tile ID:** `((10 mod 8) × 32) + 5 = (2 × 32) + 5 = 69 ($45)`
* **Pattern Address:** `$0000 + (1 × $0800) + ($45 × 8) = $0800 + $0228 = $0A28` *(8 bytes: `$0A28`–`$0A2F`)*
* **Color Address:** `$2000 + $0A28 = $2A28` *(8 bytes: `$2A28`–`$2A2F`)*

