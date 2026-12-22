#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar)

import re
import sys

VALID_COLORS = ("1", "2", "3")
VALID_PIXELS = set("0123")


def sprite_constant_name(sprite_name):
    """Normalize a sprite name the same way sprite_parser.py does for collision checks."""
    return "SPRITE_" + re.sub(r"[^A-Za-z0-9]", "_", sprite_name).upper()


def parse_header(header_text, line_num):
    """Parse '-- <name> [1=<suffix> 2=<suffix> 3=<suffix>]'."""
    tokens = header_text.split()
    if not tokens:
        raise ValueError(f"Line {line_num}: Empty meta-sprite name after '--'")

    base_name = tokens[0]
    layer_suffixes = {}

    for token in tokens[1:]:
        if "=" not in token:
            raise ValueError(
                f"Line {line_num}: Unexpected header token '{token}' "
                f"(expected optional layer names like '1=armor 2=trim')"
            )
        color_key, suffix = token.split("=", 1)
        if color_key not in VALID_COLORS:
            raise ValueError(
                f"Line {line_num}: Invalid layer color '{color_key}' in '{token}' "
                f"(expected 1, 2, or 3)"
            )
        if not suffix:
            raise ValueError(
                f"Line {line_num}: Empty layer suffix in '{token}'"
            )
        if color_key in layer_suffixes:
            raise ValueError(
                f"Line {line_num}: Duplicate layer mapping for color '{color_key}'"
            )
        layer_suffixes[color_key] = suffix

    return base_name, layer_suffixes


def parse_pixel_row(line, sprite_name, line_num):
    """Parse a 16-pixel row of digits 0-3 (either '16chars' or '8chars 8chars')."""
    parts = line.split()
    if len(parts) == 1:
        row = parts[0]
        if len(row) != 16:
            raise ValueError(
                f"Line {line_num}: Meta-sprite '{sprite_name}' row must be 16 digits "
                f"(or two 8-digit blocks), got {len(row)} chars: '{line}'"
            )
    elif len(parts) == 2:
        left, right = parts
        if len(left) != 8 or len(right) != 8:
            raise ValueError(
                f"Line {line_num}: Meta-sprite '{sprite_name}' split row must be two "
                f"8-digit blocks, got {len(left)} and {len(right)} chars: '{line}'"
            )
        row = left + right
    else:
        raise ValueError(
            f"Line {line_num}: Meta-sprite '{sprite_name}' row must be 16 digits "
            f"(or two 8-digit blocks), got '{line}'"
        )

    invalid_chars = sorted(set(row) - VALID_PIXELS)
    if invalid_chars:
        bad = ", ".join(repr(ch) for ch in invalid_chars)
        raise ValueError(
            f"Line {line_num}: Meta-sprite '{sprite_name}' contains invalid pixel "
            f"character(s) {bad} (allowed: 0, 1, 2, 3)"
        )

    return row


def finalize_meta_sprite(meta_sprites, name, suffixes, rows, start_line):
    if len(rows) != 16:
        raise ValueError(
            f"Line {start_line}: Meta-sprite '{name}' has {len(rows)} rows (expected 16)"
        )

    present_colors = [c for c in VALID_COLORS if any(c in row for row in rows)]
    if not present_colors:
        raise ValueError(
            f"Line {start_line}: Meta-sprite '{name}' has no non-zero pixels (1, 2, or 3)"
        )

    meta_sprites.append((name, suffixes, rows, start_line, present_colors))


def parse_meta_sprites(input_path):
    """Parse and validate all 16x16 multi-color meta-sprites from input_path."""
    meta_sprites = []
    current_name = None
    current_suffixes = {}
    current_start_line = 0
    current_rows = []

    with open(input_path, "r") as f_in:
        for line_num, raw_line in enumerate(f_in, start=1):
            # Ignore comments starting with ';'
            line = raw_line.split(";", 1)[0].strip()

            # Skip empty lines
            if not line:
                continue

            if line.startswith("--"):
                if current_name is not None:
                    finalize_meta_sprite(
                        meta_sprites,
                        current_name,
                        current_suffixes,
                        current_rows,
                        current_start_line,
                    )

                current_name, current_suffixes = parse_header(line[2:].strip(), line_num)
                current_start_line = line_num
                current_rows = []
            else:
                if current_name is None:
                    raise ValueError(
                        f"Line {line_num}: Pixel row found before any '-- <name>' header"
                    )

                row = parse_pixel_row(line, current_name, line_num)
                current_rows.append(row)
                if len(current_rows) > 16:
                    raise ValueError(
                        f"Line {line_num}: Meta-sprite '{current_name}' has more than 16 rows"
                    )

    if current_name is not None:
        finalize_meta_sprite(
            meta_sprites,
            current_name,
            current_suffixes,
            current_rows,
            current_start_line,
        )

    return meta_sprites


def expand_meta_sprites(meta_sprites):
    """Split each multi-color meta-sprite into 1-color MSX1 16x16 sprite layers."""
    output_sprites = []
    seen_constants = {}

    for base_name, suffixes, rows, start_line, present_colors in meta_sprites:
        for color in present_colors:
            suffix = suffixes.get(color, f"color{color}")
            layer_name = f"{base_name}_{suffix}"

            const_name = sprite_constant_name(layer_name)
            if const_name in seen_constants:
                raise ValueError(
                    f"Line {start_line}: Generated sprite '{layer_name}' conflicts "
                    f"with sprite generated from line {seen_constants[const_name]}"
                )
            seen_constants[const_name] = start_line

            layer_rows = []
            for row in rows:
                bits = "".join("1" if ch == color else "0" for ch in row)
                layer_rows.append((bits[:8], bits[8:]))

            output_sprites.append((layer_name, layer_rows))

    return output_sprites


def format_sprites(sprites):
    """Format expanded sprites in assets/sprites.txt syntax."""
    blocks = []
    for sprite_name, rows in sprites:
        lines = [f"-- {sprite_name}", ""]
        for left, right in rows[:8]:
            lines.append(f"{left} {right}")
        lines.append("")
        for left, right in rows[8:]:
            lines.append(f"{left} {right}")
        blocks.append("\n".join(lines))

    return "\n\n".join(blocks) + ("\n" if blocks else "")


def convert_meta_sprites(input_path):
    try:
        meta_sprites = parse_meta_sprites(input_path)
        output_sprites = expand_meta_sprites(meta_sprites)
        sys.stdout.write(format_sprites(output_sprites))
    except FileNotFoundError:
        print(f"Error: Could not find the input file '{input_path}'", file=sys.stderr)
        sys.exit(1)
    except ValueError as e:
        print(f"Validation error in '{input_path}': {e}", file=sys.stderr)
        sys.exit(1)
    except Exception as e:
        print(f"An error occurred: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("Usage: python3 meta_sprite.py <input_file.txt>", file=sys.stderr)
        sys.exit(1)

    convert_meta_sprites(sys.argv[1])
