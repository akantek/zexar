#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

import re
import sys

sys.dont_write_bytecode = True

from screenmap_parser import (
    TILE_FLAGS,
    parse_color_pair,
    parse_tile_id,
    read_tile_catalog,
    sanitize_ident,
    strip_comment,
)

BOSS_TILE_MIN = 0x80
BOSS_TILE_MAX = 0xBF
BOSS_EMPTY_TILE_ID = 0xFF

BOSS_TILE_FLAGS = {
    **TILE_FLAGS,
    "weak": 3,
}
BOSS_TILE_FLAG_NAMES = {v: k for k, v in BOSS_TILE_FLAGS.items()}

RESERVED_ANCHOR_KEYS = {
    "x",
    "y",
    "tile_base",
    "banks",
    "flash_frames",
    "flash_palette",
}


def parse_int_literal(token, line_num, name):
    """Parse a decimal or $hex integer literal."""
    t = token.strip()
    try:
        return int(t[1:], 16) if t.startswith("$") else int(t, 0)
    except ValueError as exc:
        raise ValueError(
            f"Line {line_num}: Invalid integer '{t}' for '{name}'"
        ) from exc


def parse_banks_list(value, line_num):
    """Parse comma/space-separated SCREEN 2 bank indices (0..2)."""
    tokens = [tok for tok in re.split(r"[\s,]+", value.strip()) if tok]
    if not tokens:
        raise ValueError(f"Line {line_num}: 'banks' cannot be empty")
    banks = []
    for tok in tokens:
        if tok not in ("0", "1", "2"):
            raise ValueError(
                f"Line {line_num}: Invalid bank '{tok}' in 'banks' (expected 0, 1, or 2)"
            )
        b = int(tok)
        if b not in banks:
            banks.append(b)
    return sorted(banks)


def parse_bosses(bosses_path, tile_catalog):
    """Parse and validate all bosses, returning (bosses, color_pool, color_to_label)."""
    with open(bosses_path, "r") as f_in:
        raw_lines = list(enumerate(f_in, start=1))

    bosses = []
    global_palettes = {}
    current_boss = None
    section = None  # ('palette', name) | ('anchor',) | ('tiles',) | ('frame', idx, is_grid)
    palette_rows = []
    palette_start_line = 0

    def finalize_palette():
        nonlocal palette_rows
        if section is None or section[0] != "palette":
            return
        pal_name = section[1]
        if len(palette_rows) == 1:
            color_bytes = tuple(palette_rows * 8)
        elif len(palette_rows) == 8:
            color_bytes = tuple(palette_rows)
        else:
            raise ValueError(
                f"Line {palette_start_line}: Palette '{pal_name}' has "
                f"{len(palette_rows)} row(s) (expected 1 or 8)"
            )
        target = (
            current_boss["palettes"]
            if current_boss is not None
            else global_palettes
        )
        target[pal_name] = color_bytes
        palette_rows = []

    def resolve_color_spec(color_spec, line_num, label_desc):
        """Resolve @palette, FG, BG, or an indented 8-row color block."""
        nonlocal idx
        if color_spec.startswith("@"):
            pal_name = color_spec[1:].strip()
            if pal_name not in current_boss["palettes"]:
                raise ValueError(f"Line {line_num}: Unknown palette '@{pal_name}'")
            return current_boss["palettes"][pal_name]
        if color_spec:
            byte_val = parse_color_pair(color_spec, line_num)
            return tuple([byte_val] * 8)

        inline_rows = []
        while idx < total and len(inline_rows) < 8:
            sub_line_num, sub_raw = raw_lines[idx]
            sub_line = strip_comment(sub_raw)
            if not sub_line:
                idx += 1
                continue
            if (
                sub_line.startswith("--")
                or sub_line.startswith("[")
                or re.match(
                    r"^(?:(\$[0-9A-Fa-f]+|\d+)\s+)?(?:'(.)'|(\S))\s*=", sub_line
                )
            ):
                break
            idx += 1
            inline_rows.append(parse_color_pair(sub_line, sub_line_num))

        if len(inline_rows) != 8:
            raise ValueError(
                f"Line {line_num}: Inline color block for {label_desc} "
                f"has {len(inline_rows)} row(s) (expected 8)"
            )
        return tuple(inline_rows)

    def alloc_next_tile_id(line_num):
        tile_base = current_boss["tile_base"]
        used_ids = current_boss["used_ids"]
        tile_id = tile_base
        while tile_id in used_ids:
            tile_id += 1
        if tile_id > BOSS_TILE_MAX:
            raise ValueError(
                f"Line {line_num}: Boss '{current_boss['name']}' exceeds reserved "
                f"boss tile range ${BOSS_TILE_MIN:02X}..${BOSS_TILE_MAX:02X}"
            )
        return tile_id

    def finalize_boss():
        finalize_palette()
        if current_boss is None:
            return
        bname = current_boss["name"]
        bline = current_boss["line"]

        if current_boss["x"] is None or current_boss["y"] is None:
            raise ValueError(
                f"Line {bline}: Boss '{bname}' is missing anchor x or y in [anchor]"
            )
        if not current_boss["tiles"]:
            raise ValueError(f"Line {bline}: Boss '{bname}' has no tiles in [tiles]")
        if not current_boss["frames"]:
            raise ValueError(
                f"Line {bline}: Boss '{bname}' has no [grid] or [frame N] section"
            )

        frame_indices = sorted(current_boss["frames"].keys())
        if frame_indices != list(range(len(frame_indices))):
            raise ValueError(
                f"Line {bline}: Boss '{bname}' frames must be numbered 0..{len(frame_indices) - 1} "
                f"(got {frame_indices})"
            )

        first_rows = current_boss["frames"][frame_indices[0]]
        if not first_rows:
            raise ValueError(f"Line {bline}: Boss '{bname}' frame 0 is empty")
        width = len(first_rows[0])
        height = len(first_rows)

        for f_idx in frame_indices:
            rows = current_boss["frames"][f_idx]
            if len(rows) != height or any(len(r) != width for r in rows):
                raise ValueError(
                    f"Line {bline}: Boss '{bname}' frame {f_idx} dimensions do not "
                    f"match frame 0 ({width}x{height})"
                )

        ax = current_boss["x"]
        ay = current_boss["y"]
        if ax + width > 32:
            raise ValueError(
                f"Line {bline}: Boss '{bname}' overflows screen width "
                f"(x={ax} + width={width} > 32)"
            )
        if ay + height > 24:
            raise ValueError(
                f"Line {bline}: Boss '{bname}' overflows screen height "
                f"(y={ay} + height={height} > 24)"
            )

        banks = current_boss["banks"]
        for row_offset in range(height):
            screen_row = ay + row_offset
            needed_bank = screen_row // 8
            if needed_bank not in banks:
                raise ValueError(
                    f"Line {bline}: Boss '{bname}' spans screen row {screen_row} "
                    f"(Bank {needed_bank}), which is not in [anchor] banks={banks}"
                )

        if current_boss["flash_palette"] is not None:
            pal_name = current_boss["flash_palette"]
            if pal_name not in current_boss["palettes"]:
                raise ValueError(
                    f"Line {bline}: Boss '{bname}' references unknown flash_palette '{pal_name}'"
                )

        current_boss["width"] = width
        current_boss["height"] = height
        current_boss["ordered_frames"] = [
            current_boss["frames"][f_idx] for f_idx in frame_indices
        ]
        bosses.append(current_boss)

    idx = 0
    total = len(raw_lines)

    while idx < total:
        line_num, raw_line = raw_lines[idx]
        idx += 1

        line = strip_comment(raw_line)
        if not line:
            continue

        # Boss header: -- <boss_name>
        if line.startswith("--"):
            finalize_boss()
            section = None
            boss_name = line[2:].strip()
            if not boss_name:
                raise ValueError(f"Line {line_num}: Empty boss name after '--'")
            if any(b["name"] == boss_name for b in bosses):
                raise ValueError(f"Line {line_num}: Duplicate boss name '{boss_name}'")
            current_boss = {
                "name": boss_name,
                "line": line_num,
                "x": None,
                "y": None,
                "tile_base": BOSS_TILE_MIN,
                "banks": [0, 1],
                "flash_frames": 10,
                "flash_palette": None,
                "palettes": dict(global_palettes),
                "tiles": [],
                "glyph_to_id": {},
                "used_ids": set(),
                "frames": {},
                "used_grid_keyword": False,
                "used_frame_keyword": False,
            }
            continue

        # Section headers
        if line.startswith("[") and line.endswith("]"):
            finalize_palette()
            inner = line[1:-1].strip()
            parts = inner.split()
            head = parts[0].lower()

            if len(parts) == 2 and head == "palette":
                section = ("palette", parts[1])
                palette_rows = []
                palette_start_line = line_num
                continue

            if current_boss is None:
                raise ValueError(
                    f"Line {line_num}: '[{inner}]' must appear after '-- <boss_name>'"
                )

            if len(parts) == 1 and head in ("anchor", "tiles"):
                section = (head,)
                continue

            if len(parts) == 1 and head == "grid":
                if current_boss["used_frame_keyword"]:
                    raise ValueError(
                        f"Line {line_num}: Cannot mix [grid] and [frame N] in the same boss"
                    )
                if 0 in current_boss["frames"]:
                    raise ValueError(f"Line {line_num}: Duplicate [grid] section")
                current_boss["used_grid_keyword"] = True
                current_boss["frames"][0] = []
                section = ("frame", 0)
                continue

            if len(parts) == 2 and head == "frame":
                if current_boss["used_grid_keyword"]:
                    raise ValueError(
                        f"Line {line_num}: Cannot mix [grid] and [frame N] in the same boss"
                    )
                frame_idx = parse_int_literal(parts[1], line_num, "frame index")
                if frame_idx < 0:
                    raise ValueError(
                        f"Line {line_num}: Frame index must be >= 0 (got {frame_idx})"
                    )
                if frame_idx in current_boss["frames"]:
                    raise ValueError(
                        f"Line {line_num}: Duplicate [frame {frame_idx}] section"
                    )
                current_boss["used_frame_keyword"] = True
                current_boss["frames"][frame_idx] = []
                section = ("frame", frame_idx)
                continue

            raise ValueError(f"Line {line_num}: Unknown section header '[{inner}]'")

        if section is None:
            raise ValueError(
                f"Line {line_num}: Unexpected content outside section: '{line}'"
            )

        if section[0] == "palette":
            palette_rows.append(parse_color_pair(line, line_num))

        elif section[0] == "anchor":
            m = re.match(r"^([A-Za-z0-9_]+)\s*[:=]\s*(.+)$", line)
            if not m:
                raise ValueError(
                    f"Line {line_num}: Invalid [anchor] entry '{line}' (expected 'key = value')"
                )
            key = m.group(1).lower()
            val = m.group(2).strip()
            if key not in RESERVED_ANCHOR_KEYS:
                raise ValueError(
                    f"Line {line_num}: Unknown [anchor] key '{m.group(1)}'"
                )
            if key == "x":
                x = parse_int_literal(val, line_num, "x")
                if not (0 <= x <= 31):
                    raise ValueError(f"Line {line_num}: Anchor x={x} must be in 0..31")
                current_boss["x"] = x
            elif key == "y":
                y = parse_int_literal(val, line_num, "y")
                if not (0 <= y <= 23):
                    raise ValueError(f"Line {line_num}: Anchor y={y} must be in 0..23")
                current_boss["y"] = y
            elif key == "tile_base":
                if current_boss["tiles"]:
                    raise ValueError(
                        f"Line {line_num}: 'tile_base' must be set before [tiles]"
                    )
                base = parse_tile_id(val, line_num)
                if not (BOSS_TILE_MIN <= base <= BOSS_TILE_MAX):
                    raise ValueError(
                        f"Line {line_num}: tile_base ${base:02X} must be in "
                        f"${BOSS_TILE_MIN:02X}..${BOSS_TILE_MAX:02X}"
                    )
                current_boss["tile_base"] = base
            elif key == "banks":
                current_boss["banks"] = parse_banks_list(val, line_num)
            elif key == "flash_frames":
                ff = parse_int_literal(val, line_num, "flash_frames")
                if not (0 <= ff <= 255):
                    raise ValueError(
                        f"Line {line_num}: flash_frames={ff} must be in 0..255"
                    )
                current_boss["flash_frames"] = ff
            elif key == "flash_palette":
                current_boss["flash_palette"] = val.lstrip("@").strip()

        elif section[0] == "tiles":
            # Empty sentinel: . = empty [(passable)] | '.' = empty
            m_empty = re.match(
                r"^(?:'(.)'|(\S))\s*=\s*empty(?:\s*\(\s*passable\s*\))?$",
                line,
                re.IGNORECASE,
            )
            if m_empty:
                glyph = m_empty.group(1) or m_empty.group(2)
                if glyph in current_boss["glyph_to_id"]:
                    raise ValueError(
                        f"Line {line_num}: Duplicate glyph '{glyph}' in [tiles]"
                    )
                current_boss["glyph_to_id"][glyph] = BOSS_EMPTY_TILE_ID
                continue

            # Mapping line:
            # [optional_id] ('c'|c) = tile_name [(flag)] [: color_spec | @pal]
            m_tile = re.match(
                r"^(?:(\$[0-9A-Fa-f]+|\d+)\s+)?"
                r"(?:'(.)'|(\S))\s*=\s*"
                r"([A-Za-z0-9_-]+)"
                r"(?:\s*\(\s*([A-Za-z]+)\s*\))?"
                r"(?:\s*:\s*|\s+(?=@)|$)(.*)$",
                line,
            )
            if not m_tile:
                raise ValueError(
                    f"Line {line_num}: Invalid [tiles] entry '{line}' "
                    f"(expected \"A = tile_name @palette\" or \". = empty\")"
                )
            explicit_id_str, q_glyph, bare_glyph, tile_name, flag_override, color_spec = (
                m_tile.groups()
            )
            glyph = q_glyph or bare_glyph
            color_spec = (color_spec or "").strip()

            if tile_name not in tile_catalog:
                raise ValueError(
                    f"Line {line_num}: Tile '{tile_name}' not found in tiles.txt"
                )
            if glyph in current_boss["glyph_to_id"]:
                raise ValueError(
                    f"Line {line_num}: Duplicate glyph '{glyph}' in [tiles]"
                )

            flag_byte, pat_label = tile_catalog[tile_name]
            if flag_override is not None:
                f_low = flag_override.lower()
                if f_low not in BOSS_TILE_FLAGS:
                    raise ValueError(
                        f"Line {line_num}: Unknown collision flag '{flag_override}' "
                        f"for glyph '{glyph}'"
                    )
                flag_byte = BOSS_TILE_FLAGS[f_low]

            if explicit_id_str is not None:
                tile_id = parse_tile_id(explicit_id_str, line_num)
                if not (current_boss["tile_base"] <= tile_id <= BOSS_TILE_MAX):
                    raise ValueError(
                        f"Line {line_num}: Explicit Tile ID ${tile_id:02X} must be in "
                        f"${current_boss['tile_base']:02X}..${BOSS_TILE_MAX:02X}"
                    )
                if tile_id in current_boss["used_ids"]:
                    raise ValueError(
                        f"Line {line_num}: Duplicate Tile ID ${tile_id:02X} in [tiles]"
                    )
            else:
                tile_id = alloc_next_tile_id(line_num)

            color_bytes = resolve_color_spec(
                color_spec, line_num, f"'{glyph}' ({tile_name})"
            )

            current_boss["used_ids"].add(tile_id)
            current_boss["glyph_to_id"][glyph] = tile_id
            current_boss["tiles"].append(
                (tile_id, tile_name, flag_byte, pat_label, color_bytes)
            )

        elif section[0] == "frame":
            frame_idx = section[1]
            glyph_map = current_boss["glyph_to_id"]
            row_ids = []
            for col_idx, ch in enumerate(line):
                if ch not in glyph_map:
                    raise ValueError(
                        f"Line {line_num}: Undeclared character '{ch}' at col {col_idx} "
                        f"in frame {frame_idx}"
                    )
                row_ids.append(glyph_map[ch])
            current_boss["frames"][frame_idx].append(row_ids)

    finalize_boss()

    if not bosses:
        raise ValueError("No '-- <boss_name>' definitions found")

    color_pool = []
    color_to_label = {}
    for boss in bosses:
        for _, _, _, _, color_bytes in boss["tiles"]:
            if color_bytes not in color_to_label:
                label = f"_boss_color_{len(color_pool)}"
                color_to_label[color_bytes] = label
                color_pool.append((label, color_bytes))
        for color_bytes in boss["palettes"].values():
            if color_bytes not in color_to_label:
                label = f"_boss_color_{len(color_pool)}"
                color_to_label[color_bytes] = label
                color_pool.append((label, color_bytes))

    return bosses, color_pool, color_to_label


def convert_bosses(bosses_path, tiles_path, output_path):
    try:
        tile_catalog = read_tile_catalog(tiles_path)
        bosses, color_pool, color_to_label = parse_bosses(bosses_path, tile_catalog)

        with open(output_path, "w") as f_out:
            f_out.write("; " + "=" * 65 + "\n")
            f_out.write("; AUTOGENERATED BOSS DATA FILE - DO NOT EDIT MANUALLY\n")
            f_out.write(
                "; This file was automatically generated by the boss_parser.py tool.\n"
            )
            f_out.write("; Any manual modifications will be overwritten.\n")
            f_out.write("; " + "=" * 65 + "\n\n")

            f_out.write(
                "; Uses TILE_PASSABLE ($00), TILE_SOLID ($01), TILE_LETHAL ($02) "
                "from screenmaps.asm\n"
            )
            f_out.write(f"BOSS_EMPTY_TILE: equ ${BOSS_EMPTY_TILE_ID:02X}\n")
            f_out.write("TILE_WEAK:       equ $03\n\n")

            for boss in bosses:
                bname = sanitize_ident(boss["name"])
                bank_mask = sum(1 << b for b in boss["banks"])
                frames = boss["ordered_frames"]

                f_out.write(f"{bname}:\n")
                f_out.write(f"{bname}_ANCHOR_X:     equ {boss['x']}\n")
                f_out.write(f"{bname}_ANCHOR_Y:     equ {boss['y']}\n")
                f_out.write(f"{bname}_WIDTH:        equ {boss['width']}\n")
                f_out.write(f"{bname}_HEIGHT:       equ {boss['height']}\n")
                f_out.write(f"{bname}_TILE_BASE:    equ ${boss['tile_base']:02X}\n")
                f_out.write(f"{bname}_TILE_COUNT:   equ {len(boss['tiles'])}\n")
                f_out.write(f"{bname}_BANK_MASK:    equ ${bank_mask:02X}\n")
                f_out.write(f"{bname}_FLASH_FRAMES: equ {boss['flash_frames']}\n")
                f_out.write(f"{bname}_FRAME_COUNT:  equ {len(frames)}\n\n")

                f_out.write(
                    f"  ; --- Tile Descriptor Table ({len(boss['tiles'])} tile(s), "
                    "6 bytes/entry) ---\n"
                )
                f_out.write(f"{bname}_tiles:\n")
                for tile_id, tile_name, flag_byte, pat_label, color_bytes in boss["tiles"]:
                    flag_label = BOSS_TILE_FLAG_NAMES.get(flag_byte, "passable")
                    col_label = color_to_label[color_bytes]
                    f_out.write(
                        f"  defb ${tile_id:02X}, ${flag_byte:02X} ; {tile_name} ({flag_label})\n"
                    )
                    f_out.write(f"  defw {pat_label}, {col_label}\n")

                f_out.write(
                    f"\n  ; --- Frame Table ({len(frames)} frame(s), "
                    f"{boss['width']}x{boss['height']} tiles) ---\n"
                )
                f_out.write(f"{bname}_frames:\n")
                for f_idx in range(len(frames)):
                    f_out.write(f"  defw {bname}_frame_{f_idx}\n")

                f_out.write(f"\n{bname}_grid: equ {bname}_frame_0\n")
                for f_idx, rows in enumerate(frames):
                    f_out.write(f"{bname}_frame_{f_idx}:\n")
                    for row_offset, row_ids in enumerate(rows):
                        hex_bytes = ", ".join(f"${tid:02X}" for tid in row_ids)
                        screen_row = boss["y"] + row_offset
                        f_out.write(
                            f"  defb {hex_bytes} ; Row {row_offset} (screen row {screen_row})\n"
                        )
                f_out.write("\n")

            f_out.write("; --- Shared Deduplicated 8-Byte Color Pool ---\n")
            for label, color_bytes in color_pool:
                hex_bytes = ", ".join(f"${b:02X}" for b in color_bytes)
                f_out.write(f"{label}:\n")
                f_out.write(f"  defb {hex_bytes}\n")

            for boss in bosses:
                if boss["palettes"]:
                    bname = sanitize_ident(boss["name"])
                    f_out.write(f"\n; --- {bname} Named Palettes ---\n")
                    for pal_name, color_bytes in boss["palettes"].items():
                        pname = sanitize_ident(pal_name)
                        col_label = color_to_label[color_bytes]
                        f_out.write(f"{bname}_{pname}: equ {col_label}\n")

        print(
            f"Successfully converted {len(bosses)} boss(es) "
            f"({len(color_pool)} unique 8-row color block(s)) to {output_path}"
        )

    except FileNotFoundError as e:
        print(f"Error: File not found: {e.filename}", file=sys.stderr)
        sys.exit(1)
    except ValueError as e:
        print(f"Validation error in '{bosses_path}': {e}", file=sys.stderr)
        sys.exit(1)
    except Exception as e:
        print(f"An error occurred: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        print(
            "Usage: python3 boss_parser.py <bosses.txt> <tiles.txt> <output_file.asm>"
        )
        sys.exit(1)

    convert_bosses(sys.argv[1], sys.argv[2], sys.argv[3])
