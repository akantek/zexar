#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

import re
import sys

MSX_COLORS = {
    "TRANSPARENT": 0,
    "BLACK": 1,
    "DARK_GREEN": 2,
    "LIGHT_GREEN": 3,
    "DARK_BLUE": 4,
    "CYAN": 5,
    "RED": 6,
    "LIGHT_BLUE": 7,
    "DARK_RED": 8,
    "LIGHT_RED": 9,
    "YELLOW": 10,
    "LIGHT_YELLOW": 11,
    "GREEN": 12,
    "MAGENTA": 13,
    "GRAY": 14,
    "WHITE": 15,
}

TILE_FLAGS = {
    "passable": 0,
    "solid": 1,
    "lethal": 2,
}
TILE_FLAG_NAMES = {v: k for k, v in TILE_FLAGS.items()}

# Default single-character mappings for named punctuation/space glyphs in fonts.txt
FONT_SPECIAL_GLYPHS = {
    "interrogation": "!",
    "exclamation": "!",
    "question": "?",
    "semi_colon": ";",
    "colon": ":",
    "space": " ",
}


def strip_comment(raw_line):
    """Strip ';' comments while preserving a leading ';' glyph literal."""
    stripped = raw_line.lstrip()
    if stripped.startswith("';'"):
        prefix_end = raw_line.find("';'") + 3
        rest = raw_line[prefix_end:].split(";", 1)[0]
        return (raw_line[:prefix_end] + rest).strip()
    return raw_line.split(";", 1)[0].strip()


def sanitize_ident(name):
    """Convert a name into a valid assembler identifier."""
    return re.sub(r"[^A-Za-z0-9]", "_", name)


def read_tile_catalog(path, label_prefix=""):
    """Read tile/font names, collision flags, and pattern labels from a .txt file."""
    catalog = {}
    with open(path, "r") as f_in:
        for line_num, raw_line in enumerate(f_in, start=1):
            line = raw_line.split(";", 1)[0].strip()
            if line.startswith("--"):
                parts = line[2:].strip().split()
                if not parts:
                    raise ValueError(
                        f"{path}:{line_num}: Empty tile name after '--'"
                    )
                if len(parts) > 2:
                    raise ValueError(
                        f"{path}:{line_num}: Expected '-- <name> [passable|solid|lethal]'"
                    )
                tile_name = parts[0]
                flag_name = parts[1].lower() if len(parts) == 2 else "passable"
                if flag_name not in TILE_FLAGS:
                    raise ValueError(
                        f"{path}:{line_num}: Unknown collision flag '{parts[1]}' "
                        f"for tile '{tile_name}'"
                    )
                ident = sanitize_ident(tile_name)
                if label_prefix:
                    pat_label = f"_{label_prefix}_{ident}_pattern"
                else:
                    pat_label = f"_{ident}_pattern"
                catalog[tile_name] = (TILE_FLAGS[flag_name], pat_label)
    return catalog


def build_font_char_map(font_catalog):
    """Map printable characters (e.g. 'A', '0', '!', ' ') to font catalog names."""
    char_map = {}
    for name in font_catalog:
        if len(name) == 1:
            char_map[name] = name
        elif name.lower() in FONT_SPECIAL_GLYPHS:
            ch = FONT_SPECIAL_GLYPHS[name.lower()]
            char_map.setdefault(ch, name)
    return char_map


def parse_color_token(token, line_num):
    """Parse an MSX color name (or 0..15 / $0..$F literal) into 0..15."""
    t = token.strip().upper()
    if t in MSX_COLORS:
        return MSX_COLORS[t]
    try:
        val = int(t[1:], 16) if t.startswith("$") else int(t, 0)
    except ValueError:
        val = -1
    if 0 <= val <= 15:
        return val
    raise ValueError(f"Line {line_num}: Unknown MSX color '{token.strip()}'")


def parse_color_pair(text, line_num):
    """Parse 'FG, BG' into a single SCREEN 2 color byte ((FG << 4) | BG)."""
    parts = text.split(",")
    if len(parts) != 2:
        raise ValueError(
            f"Line {line_num}: Expected 'FG_COLOR, BG_COLOR' pair, got '{text}'"
        )
    fg = parse_color_token(parts[0], line_num)
    bg = parse_color_token(parts[1], line_num)
    return (fg << 4) | bg


def parse_tile_id(token, line_num):
    """Parse an explicit tile ID (decimal or $hex) in 0..255."""
    t = token.strip()
    try:
        val = int(t[1:], 16) if t.startswith("$") else int(t, 0)
    except ValueError:
        val = -1
    if not (0 <= val <= 255):
        raise ValueError(f"Line {line_num}: Tile ID '{token}' must be in 0..255")
    return val


def parse_screenmaps(screenmaps_path, tile_catalog, font_catalog):
    """Parse and validate all screenmaps, returning (screens, color_pool, color_to_label)."""
    with open(screenmaps_path, "r") as f_in:
        raw_lines = list(enumerate(f_in, start=1))

    font_char_map = build_font_char_map(font_catalog)

    screens = []
    global_palettes = {}
    current_screen = None
    section = None  # ('palette', name) | ('bank', 0..2) | ('matrix', 0..2)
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
            current_screen["palettes"]
            if current_screen is not None
            else global_palettes
        )
        target[pal_name] = color_bytes
        palette_rows = []

    def finalize_screen():
        finalize_palette()
        if current_screen is None:
            return
        sname = current_screen["name"]
        sline = current_screen["line"]
        for b in range(3):
            if not current_screen["banks"][b]:
                raise ValueError(
                    f"Line {sline}: Screen '{sname}' has no tiles mapped in [bank {b}]"
                )
            rows = current_screen["matrices"][b]
            sec_kind = "scroll" if current_screen["scroll_widths"][b] is not None else "matrix"
            if len(rows) != 8:
                raise ValueError(
                    f"Line {sline}: Screen '{sname}' [{sec_kind} {b}] has "
                    f"{len(rows)} row(s) (expected 8)"
                )
        screens.append(current_screen)

    def resolve_color_spec(color_spec, line_num, label_desc):
        """Resolve Style 1A color spec (@palette, FG, BG, or 8-row indented block)."""
        nonlocal idx
        if color_spec.startswith("@"):
            pal_name = color_spec[1:].strip()
            if pal_name not in current_screen["palettes"]:
                raise ValueError(
                    f"Line {line_num}: Unknown palette '@{pal_name}'"
                )
            return current_screen["palettes"][pal_name]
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
                or sub_line.startswith("@font")
                or re.match(r"^(?:(\$[0-9A-Fa-f]+|\d+)\s+)?'.'\s*=", sub_line)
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

    def alloc_next_tile_id(bank_idx, line_num):
        used_ids = current_screen["used_ids"][bank_idx]
        tile_id = 0
        while tile_id in used_ids:
            tile_id += 1
        if tile_id > 255:
            raise ValueError(
                f"Line {line_num}: Too many tiles in [bank {bank_idx}] (max 256)"
            )
        return tile_id

    def encode_row_glyphs(row_text, bank_idx, sec_label, line_num):
        glyph_map = current_screen["glyph_to_id"][bank_idx]
        font_color = current_screen["font_colors"][bank_idx]
        row_ids = []
        for col_idx, ch in enumerate(row_text):
            if ch in glyph_map:
                row_ids.append(glyph_map[ch])
            elif font_color is not None and ch in font_char_map:
                font_name = font_char_map[ch]
                flag_byte, pat_label = font_catalog[font_name]
                if len(current_screen["banks"][bank_idx]) >= 255:
                    raise ValueError(
                        f"Line {line_num}: [bank {bank_idx}] exceeds 255 descriptor entries"
                    )
                tile_id = alloc_next_tile_id(bank_idx, line_num)
                current_screen["used_ids"][bank_idx].add(tile_id)
                glyph_map[ch] = tile_id
                current_screen["banks"][bank_idx].append(
                    (tile_id, f"font:{font_name}", flag_byte, pat_label, font_color)
                )
                row_ids.append(tile_id)
            else:
                hint = (
                    f"declare it in [bank {bank_idx}]"
                    if font_color is not None or not font_catalog
                    else f"declare it in [bank {bank_idx}] or add '@font: FG, BG'"
                )
                raise ValueError(
                    f"Line {line_num}: Undeclared character '{ch}' at "
                    f"col {col_idx} in [{sec_label} {bank_idx}] ({hint})"
                )
        return row_ids

    idx = 0
    total = len(raw_lines)

    while idx < total:
        line_num, raw_line = raw_lines[idx]
        idx += 1

        # In [matrix N] or [scroll N] sections, parse map rows (skip blank/comment lines)
        if section is not None and section[0] in ("matrix", "scroll"):
            stripped_check = raw_line.strip()
            if not stripped_check or stripped_check.startswith(";"):
                continue
            if not (stripped_check.startswith("--") or stripped_check.startswith("[")):
                sec_kind, bank_idx = section
                row_raw = raw_line.rstrip("\r\n")
                if sec_kind == "matrix":
                    if len(row_raw) >= 32 and (
                        len(row_raw) == 32
                        or not row_raw[32:].strip()
                        or row_raw[32:].lstrip().startswith(";")
                    ):
                        row_text = row_raw[:32]
                    else:
                        row_text = row_raw.split(";", 1)[0].strip()
                    if len(row_text) != 32:
                        raise ValueError(
                            f"Line {line_num}: [matrix {bank_idx}] row must be "
                            f"32 characters wide (got {len(row_text)}: '{row_text}')"
                        )
                else:
                    # [scroll N]: allow spaces (or '|') as visual chunk separators
                    no_comment = row_raw.split(";", 1)[0]
                    row_text = "".join(no_comment.replace("|", " ").split())
                    if len(row_text) < 32:
                        raise ValueError(
                            f"Line {line_num}: [scroll {bank_idx}] row must be at least "
                            f"32 characters wide (got {len(row_text)})"
                        )
                    expected_w = current_screen["scroll_widths"][bank_idx]
                    if expected_w is None:
                        current_screen["scroll_widths"][bank_idx] = len(row_text)
                    elif len(row_text) != expected_w:
                        raise ValueError(
                            f"Line {line_num}: [scroll {bank_idx}] row width mismatch "
                            f"(got {len(row_text)}, expected {expected_w})"
                        )

                if len(current_screen["matrices"][bank_idx]) >= 8:
                    raise ValueError(
                        f"Line {line_num}: [{sec_kind} {bank_idx}] has more than 8 rows"
                    )
                row_ids = encode_row_glyphs(row_text, bank_idx, sec_kind, line_num)
                current_screen["matrices"][bank_idx].append(row_ids)
                continue

        line = strip_comment(raw_line)
        if not line:
            continue

        # Screen header: -- <screen_name>
        if line.startswith("--"):
            finalize_screen()
            section = None
            screen_name = line[2:].strip()
            if not screen_name:
                raise ValueError(f"Line {line_num}: Empty screen name after '--'")
            if any(s["name"] == screen_name for s in screens):
                raise ValueError(
                    f"Line {line_num}: Duplicate screen name '{screen_name}'"
                )
            current_screen = {
                "name": screen_name,
                "line": line_num,
                "palettes": dict(global_palettes),
                "banks": [[], [], []],
                "glyph_to_id": [{}, {}, {}],
                "used_ids": [set(), set(), set()],
                "font_colors": [None, None, None],
                "matrices": [[], [], []],
                "scroll_widths": [None, None, None],
            }
            continue

        # Section header: [palette <name>] | [bank 0..2] | [matrix 0..2] | [scroll 0..2]
        if line.startswith("[") and line.endswith("]"):
            finalize_palette()
            inner = line[1:-1].strip()
            parts = inner.split()
            if len(parts) == 2 and parts[0].lower() == "palette":
                section = ("palette", parts[1])
                palette_rows = []
                palette_start_line = line_num
                continue
            if len(parts) == 2 and parts[0].lower() in ("bank", "matrix", "scroll"):
                if current_screen is None:
                    raise ValueError(
                        f"Line {line_num}: '[{inner}]' must appear after '-- <screen_name>'"
                    )
                if parts[1] not in ("0", "1", "2"):
                    raise ValueError(
                        f"Line {line_num}: Bank/matrix/scroll index must be 0, 1, or 2 (got '{parts[1]}')"
                    )
                sec_kind = parts[0].lower()
                b_idx = int(parts[1])
                if sec_kind in ("matrix", "scroll") and current_screen["matrices"][b_idx]:
                    raise ValueError(
                        f"Line {line_num}: Bank {b_idx} already defined for screen "
                        f"'{current_screen['name']}' (cannot redefine with '[{inner}]')"
                    )
                section = (sec_kind, b_idx)
                continue
            raise ValueError(f"Line {line_num}: Unknown section header '[{inner}]'")

        # Section body
        if section is None:
            raise ValueError(
                f"Line {line_num}: Unexpected content outside section: '{line}'"
            )

        if section[0] == "palette":
            palette_rows.append(parse_color_pair(line, line_num))

        elif section[0] == "bank":
            bank_idx = section[1]

            # Optional bank-wide font directive: @font: <color_spec>
            m_font = re.match(r"^@font\s*:\s*(.*)$", line, re.IGNORECASE)
            if m_font:
                if not font_catalog:
                    raise ValueError(
                        f"Line {line_num}: '@font' used in [bank {bank_idx}] "
                        f"but no fonts.txt file was provided"
                    )
                color_bytes = resolve_color_spec(
                    m_font.group(1).strip(), line_num, f"@font in [bank {bank_idx}]"
                )
                current_screen["font_colors"][bank_idx] = color_bytes
                continue

            # Match: [optional_id] '<char>' = <tile_or_font_name> : [color_spec]
            m = re.match(
                r"^(?:(\$[0-9A-Fa-f]+|\d+)\s+)?'(.)'\s*=\s*([A-Za-z0-9_-]+)\s*:\s*(.*)$",
                line,
            )
            if not m:
                raise ValueError(
                    f"Line {line_num}: Invalid [bank {bank_idx}] mapping '{line}' "
                    f"(expected \"'c' = tile_name: FG, BG\", '@font: FG, BG', '@palette', or 8-row block)"
                )
            explicit_id_str, glyph, tile_name, color_spec = m.groups()
            color_spec = color_spec.strip()

            if tile_name in tile_catalog:
                flag_byte, pat_label = tile_catalog[tile_name]
                display_name = tile_name
            elif tile_name in font_catalog:
                flag_byte, pat_label = font_catalog[tile_name]
                display_name = f"font:{tile_name}"
            else:
                raise ValueError(
                    f"Line {line_num}: Tile '{tile_name}' not found in tiles.txt or fonts.txt"
                )

            if glyph in current_screen["glyph_to_id"][bank_idx]:
                raise ValueError(
                    f"Line {line_num}: Duplicate character '{glyph}' in [bank {bank_idx}]"
                )

            used_ids = current_screen["used_ids"][bank_idx]
            if explicit_id_str is not None:
                tile_id = parse_tile_id(explicit_id_str, line_num)
                if tile_id in used_ids:
                    raise ValueError(
                        f"Line {line_num}: Duplicate Tile ID {tile_id} in [bank {bank_idx}]"
                    )
            else:
                tile_id = alloc_next_tile_id(bank_idx, line_num)

            color_bytes = resolve_color_spec(
                color_spec, line_num, f"'{glyph}' ({tile_name})"
            )

            if len(current_screen["banks"][bank_idx]) >= 255:
                raise ValueError(
                    f"Line {line_num}: [bank {bank_idx}] exceeds 255 descriptor entries"
                )

            used_ids.add(tile_id)
            current_screen["glyph_to_id"][bank_idx][glyph] = tile_id
            current_screen["banks"][bank_idx].append(
                (tile_id, display_name, flag_byte, pat_label, color_bytes)
            )

    finalize_screen()

    if not screens:
        raise ValueError("No '-- <screen_name>' definitions found")

    # Build deduplicated 8-byte color pool (Option 3B)
    color_pool = []
    color_to_label = {}
    for screen in screens:
        for bank_entries in screen["banks"]:
            for _, _, _, _, color_bytes in bank_entries:
                if color_bytes not in color_to_label:
                    label = f"_sm_color_{len(color_pool)}"
                    color_to_label[color_bytes] = label
                    color_pool.append((label, color_bytes))

    # Include any screen palettes (even if not directly assigned to a tile,
    # e.g. runtime flash palettes) in the shared deduplicated color pool.
    for screen in screens:
        for pal_name, color_bytes in screen["palettes"].items():
            if color_bytes not in color_to_label:
                label = f"_sm_color_{len(color_pool)}"
                color_to_label[color_bytes] = label
                color_pool.append((label, color_bytes))

    return screens, color_pool, color_to_label


def convert_screenmaps(screenmaps_path, tiles_path, output_path, fonts_path=None):
    try:
        tile_catalog = read_tile_catalog(tiles_path)
        font_catalog = (
            read_tile_catalog(fonts_path, label_prefix="font") if fonts_path else {}
        )
        screens, color_pool, color_to_label = parse_screenmaps(
            screenmaps_path, tile_catalog, font_catalog
        )

        with open(output_path, "w") as f_out:
            f_out.write("; " + "=" * 65 + "\n")
            f_out.write("; AUTOGENERATED SCREENMAP FILE - DO NOT EDIT MANUALLY\n")
            f_out.write(
                "; This file was automatically generated by the screenmap_parser.py tool.\n"
            )
            f_out.write(
                "; Format: Idea 1 + Option 3B (6-byte tile entries + shared color pool)\n"
            )
            f_out.write("; " + "=" * 65 + "\n\n")

            f_out.write("TILE_PASSABLE: equ $00\n")
            f_out.write("TILE_SOLID:    equ $01\n")
            f_out.write("TILE_LETHAL:   equ $02\n\n")

            for screen in screens:
                sname = sanitize_ident(screen["name"])
                f_out.write(f"{sname}:\n")

                for bank_idx in range(3):
                    entries = screen["banks"][bank_idx]
                    f_out.write(
                        f"  ; --- Bank {bank_idx} Descriptor ({len(entries)} mapped tile(s)) ---\n"
                    )
                    f_out.write(f"  defb {len(entries)}\n")
                    for tile_id, display_name, flag_byte, pat_label, color_bytes in entries:
                        flag_label = TILE_FLAG_NAMES.get(flag_byte, "passable")
                        col_label = color_to_label[color_bytes]
                        f_out.write(
                            f"  defb ${tile_id:02X}, ${flag_byte:02X} ; {display_name} ({flag_label})\n"
                        )
                        f_out.write(f"  defw {pat_label}, {col_label}\n")

                f_out.write(
                    "  ; --- Pattern Name Table Matrices (3 x 256 = 768 bytes, cols 0..31) ---\n"
                )
                for bank_idx in range(3):
                    if screen["scroll_widths"][bank_idx] is not None:
                        f_out.write(f"{sname}_scroll{bank_idx}_init:\n")
                    for row_idx, row_ids in enumerate(screen["matrices"][bank_idx]):
                        hex_bytes = ", ".join(f"${tid:02X}" for tid in row_ids[:32])
                        f_out.write(
                            f"  defb {hex_bytes} ; Bank {bank_idx} Row {row_idx}\n"
                        )

                for bank_idx in range(3):
                    width = screen["scroll_widths"][bank_idx]
                    if width is not None:
                        max_col = width - 32
                        rows = screen["matrices"][bank_idx]
                        f_out.write(
                            f"\n  ; --- Bank {bank_idx} Scroll Data "
                            f"({width} cols total; {max_col} incoming col(s) x 8 rows, column-major) ---\n"
                        )
                        f_out.write(f"{sname}_scroll{bank_idx}_width:   equ {width}\n")
                        f_out.write(f"{sname}_scroll{bank_idx}_max_col: equ {max_col}\n")
                        f_out.write(f"{sname}_scroll{bank_idx}_cols:\n")
                        for col_idx in range(32, width):
                            col_bytes = ", ".join(
                                f"${rows[r][col_idx]:02X}" for r in range(8)
                            )
                            f_out.write(f"  defb {col_bytes} ; Col {col_idx}\n")

                # Auto-detect 2x2 Bank 2 cannons (cannon0_up_left / cannon1_up_left)
                cannon_ul_ids = {
                    tid
                    for tid, dname, _, _, _ in screen["banks"][2]
                    if dname in ("cannon0_up_left", "cannon1_up_left")
                }
                if cannon_ul_ids:
                    rows2 = screen["matrices"][2]
                    w2 = len(rows2[0])
                    cannons = []
                    for c in range(w2):
                        for r in range(7):
                            if rows2[r][c] in cannon_ul_ids:
                                cannons.append((c, 16 + r))
                    if cannons:
                        f_out.write(
                            f"\n  ; --- Auto-Detected Bank 2 Cannons ({len(cannons)} entry(ies): world_col, screen_row) ---\n"
                        )
                        f_out.write(f"{sname}_cannon_count: equ {len(cannons)}\n")
                        f_out.write(f"{sname}_cannons:\n")
                        for idx_c, (wc, sr) in enumerate(cannons):
                            f_out.write(
                                f"  defb {wc}, {sr} ; Cannon {idx_c} (world_col={wc}, row={sr})\n"
                            )
                f_out.write("\n")

            f_out.write("; --- Shared Deduplicated 8-Byte Color Pool ---\n")
            for label, color_bytes in color_pool:
                hex_bytes = ", ".join(f"${b:02X}" for b in color_bytes)
                f_out.write(f"{label}:\n")
                f_out.write(f"  defb {hex_bytes}\n")

            for screen in screens:
                if screen["palettes"]:
                    sname = sanitize_ident(screen["name"])
                    f_out.write(f"\n; --- {sname} Named Palettes ---\n")
                    for pal_name, color_bytes in screen["palettes"].items():
                        pname = sanitize_ident(pal_name)
                        col_label = color_to_label[color_bytes]
                        f_out.write(f"{sname}_{pname}: equ {col_label}\n")

        print(
            f"Successfully converted {len(screens)} screenmap(s) "
            f"({len(color_pool)} unique 8-row color block(s)) to {output_path}"
        )

    except FileNotFoundError as e:
        print(f"Error: File not found: {e.filename}", file=sys.stderr)
        sys.exit(1)
    except ValueError as e:
        print(f"Validation error in '{screenmaps_path}': {e}", file=sys.stderr)
        sys.exit(1)
    except Exception as e:
        print(f"An error occurred: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    if len(sys.argv) not in (4, 5):
        print(
            "Usage: python3 screenmap_parser.py <screenmaps.txt> <tiles.txt> "
            "<output_file.asm> [fonts.txt]"
        )
        sys.exit(1)

    fonts_arg = sys.argv[4] if len(sys.argv) == 5 else None
    convert_screenmaps(sys.argv[1], sys.argv[2], sys.argv[3], fonts_arg)
