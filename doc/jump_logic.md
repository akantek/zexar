<!-- SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0 -->
<!-- Required Notice: Copyright (c) 2026 Antonio Kantek (https://github.com/akantek/zexar) -->

# Robot Jump Logic & Implementation

This document explains how jumping works for the player in robot form (`PLAYER_STATE_ROBOT`), how it interacts with gravity, collisions, directional lasers, and spaceship transformation, and where every piece lives in the codebase.

---

## 1. Design Goals

- **Robot form only:** Jumping applies only when `player_state == PLAYER_STATE_ROBOT` (`0`). In `PLAYER_STATE_SPACESHIP` (`2`) and transforming states (`1`, `3`), `UP`/`DOWN`/`LEFT`/`RIGHT` remain free 8-way flight.
- **Velocity lookup-table arc:** Uses a small ROM table of signed per-frame vertical deltas (`player_jump_arc_table`) for a smooth parabolic curve (fast launch → slow apex → hang-time → smooth descent) with zero runtime multiplication/division.
- **16-pixel max height:** The ascent steps sum to exactly `16` pixels above the takeoff floor.
- **No gravity during jump:** `apply_player_gravity` skips completely while `player_jump_idx != 0` so the jump controls both its rise and landing speed cleanly.
- **Committed takeoff trajectory + free mid-air facing:**
  - `UP` alone jumps straight up (`vx = 0`).
  - `UP + LEFT` or `UP + RIGHT` commits horizontal jump momentum (`vx = -1` or `+1` px/frame).
  - While airborne in a jump, pressing `LEFT`/`RIGHT` turns the robot's facing direction (using the static `ZEXAR1` sprite, **no walk animation**) so the player can aim lasers left/right without altering the jump trajectory.
- **Per-pixel collision safety:** Every vertical and horizontal step checks `check_sprite_collision` (and `player_min_y` when rising) 1 pixel at a time so the robot never tunnels through solid tiles or crosses the scoreboard.

---

## 2. RAM Variables & Constants

### RAM (`src/ram.asm`)

| Symbol | Address | Size | Purpose |
|---|---:|---:|---|
| `player_jump_idx` | `$C022` | 1 B | `0` = not jumping; `1..23` = 1-based index into `player_jump_arc_table` |
| `player_jump_vx` | `$C023` | 1 B | Committed horizontal jump velocity (`-1`, `0`, or `+1` px/frame) |
| `player_facing` | `$C021` | 1 B | `0` = right, `1` = left (used for static pose & directional lasers) |

Both `player_jump_idx` and `player_jump_vx` are reset to `0` on stage entry in `src/stage1.asm` and whenever `start_player_to_ship` runs in `src/player.asm`.

### Constants (`src/player.asm`)

| Constant | Value | Meaning |
|---|---:|---|
| `PLAYER_JUMP_VX` | `1` | Horizontal pixels moved per frame during an `UP+LEFT` / `UP+RIGHT` jump |
| `JUMP_ARC_FALL_IDX` | `13` | 1-based index of the first descending step (`+1`), jumped to on a ceiling bonk |
| `JUMP_ARC_END` | `$80` | End-of-table sentinel ending the jump arc |
| `PLAYER_GRAVITY_SPEED` | `8` | Downward fall speed (`px/frame`) when airborne **outside** a jump |

---

## 3. Velocity Lookup Table (`player_jump_arc_table`)

Located in `src/player.asm`, the table stores signed 8-bit `Y` deltas per frame (negative = up, positive = down):

```asm
player_jump_arc_table:
  defb -2, -2, -2, -2, -2, -2, -1, -1, -1, -1 ; Indices 1..10:  ascent (-16 px total)
  defb  0,  0                                 ; Indices 11..12: apex hang
  defb  1,  1,  1,  1,  2,  2,  2,  2,  2,  2 ; Indices 13..22: smooth descent (+16 px)
  defb JUMP_ARC_END                           ; Index 23:       end of jump arc ($80)
```

### Frame-by-Frame Trajectory (Flat Ground)

```text
Height above floor (px)
16 |                   *  *  *
14 |             *  *           *  *
12 |          *                       *
 8 |       *                             *
 4 |    *                                   *
 0 +--+--+--+--+--+--+--+--+--+--+--+--+--+--+--+--+--+--+--+--+--+--+--> Frame
   0  1  2  3  4  5  6  7  8  9 10 11 12 13 14 15 16 17 18 19 20 21 22
      |<-------- Ascent -------->|Apex|<--------- Descent ---------->|
```

| `player_jump_idx` | Offset | Delta `dY` | Height Above Takeoff | Phase |
|---:|---:|---:|---:|---|
| `1` | `0` | `-2` | `2 px` | Ascent |
| `2` | `1` | `-2` | `4 px` | Ascent |
| `3` | `2` | `-2` | `6 px` | Ascent |
| `4` | `3` | `-2` | `8 px` | Ascent |
| `5` | `4` | `-2` | `10 px` | Ascent |
| `6` | `5` | `-2` | `12 px` | Ascent |
| `7` | `6` | `-1` | `13 px` | Ascent |
| `8` | `7` | `-1` | `14 px` | Ascent |
| `9` | `8` | `-1` | `15 px` | Ascent |
| `10` | `9` | `-1` | `16 px` | Ascent (max height) |
| `11` | `10` | `0` | `16 px` | Apex hang (frame 1) |
| `12` | `11` | `0` | `16 px` | Apex hang (frame 2) |
| `13` (`JUMP_ARC_FALL_IDX`) | `12` | `+1` | `15 px` | Descent |
| `14` | `13` | `+1` | `14 px` | Descent |
| `15` | `14` | `+1` | `13 px` | Descent |
| `16` | `15` | `+1` | `12 px` | Descent |
| `17` | `16` | `+2` | `10 px` | Descent |
| `18` | `17` | `+2` | `8 px` | Descent |
| `19` | `18` | `+2` | `6 px` | Descent |
| `20` | `19` | `+2` | `4 px` | Descent |
| `21` | `20` | `+2` | `2 px` | Descent |
| `22` | `21` | `+2` | `0 px` | Descent (lands flush) |
| `23` | `22` | `$80` | — | End sentinel → `idx = 0, vx = 0` |

On flat ground, a full jump lasts **22 frames** (~0.37 s at 60 Hz).

---

## 4. Per-Frame Execution Flow

In `src/stage1.asm`, the Input & Update phase runs in this order every frame:

```text
poll_keypad               ; Snapshot hardware keys into curr_keys / prev_keys
  │
  ▼
move_player               ; 1. SHIFT transform state machine (.move_player_transform)
  │                       ; 2. If player_state != ROBOT -> 8-way flight (unchanged)
  │                       ; 3. If player_state == ROBOT:
  │                       ;    - player_jump_idx != 0 -> .update_robot_jump
  │                       ;    - fresh UP + grounded  -> start jump & run frame 1
  │                       ;    - otherwise              -> normal ground walk (L/R)
  ▼
apply_player_gravity      ; Skips if player_state != ROBOT or player_jump_idx != 0;
  │                       ; otherwise falls up to 8 px/frame until solid ground
  ▼
update_player_laser       ; Spawns lasers from updated (X, Y) using player_facing
```

Because `update_player_laser` runs after `move_player`, turning left/right mid-jump immediately aims any laser fired on that same frame.

---

## 5. Takeoff & Grounded Detection

A jump can only start when **all** of the following hold inside `.move_player_robot`:

1. `player_state == PLAYER_STATE_ROBOT` (`0`).
2. `player_jump_idx == 0` (not already jumping).
3. **Fresh `UP` edge:** `KEY_UP_BIT` is `0` in `curr_keys` (pressed now) and `1` in `prev_keys` (released last frame). Holding `UP` continuously will not auto-bounce upon landing.
4. **Grounded (`.is_player_grounded`):** Tests candidate position `(sprite0_x, sprite0_y + 1)` with `check_sprite_collision`. If `NZ` (blocked by a solid tile in `collision_map` or the bottom edge of the screen), the robot is standing on solid ground and may jump; if `Z` (airborne), `UP` is ignored so mid-air double jumps are impossible.

At takeoff:
- `player_jump_idx` is set to `1`.
- `player_jump_vx` is committed based on `LEFT`/`RIGHT` in `curr_keys`:
  - `LEFT` only → `-PLAYER_JUMP_VX` (`-1`), `player_facing = PLAYER_FACING_LEFT`.
  - `RIGHT` only → `+PLAYER_JUMP_VX` (`+1`), `player_facing = PLAYER_FACING_RIGHT`.
  - Neither (or both pressed) → `0` (straight vertical jump, current facing preserved).
- `.set_robot_facing_pose` sets the static `ZEXAR1` sprite matching `player_facing`.
- Control immediately jumps to `.update_robot_jump` so the first `-4 px` rise happens on the takeoff frame with zero input lag.

---

## 6. Mid-Air Update & Edge Cases (`.update_robot_jump`)

Every frame while `player_jump_idx != 0`:

1. **Mid-air turning (facing only):**
   - Pressing `LEFT` alone sets `player_facing = PLAYER_FACING_LEFT` and applies static `SPRITE_ZEXAR1_LEFT_*`.
   - Pressing `RIGHT` alone sets `player_facing = PLAYER_FACING_RIGHT` and applies static `SPRITE_ZEXAR1_RIGHT_*`.
   - Neither `player_anim_frame` (walk cycle) nor `player_jump_vx` is modified.
2. **Table lookup:**
   - Reads `player_jump_arc_table[player_jump_idx - 1]`.
   - If `JUMP_ARC_END` (`$80`), resets `player_jump_idx = 0` and `player_jump_vx = 0` and returns.
   - Otherwise increments `player_jump_idx`.
3. **Horizontal step:**
   - If `player_jump_vx != 0`, tests `(sprite0_x + player_jump_vx, sprite0_y)` via `check_sprite_collision`.
   - If clear, updates both `sprite0_x` and `sprite1_x`. If blocked by a solid wall or screen edge, `X` stays put while the vertical arc continues.
4. **Vertical step (1 px at a time):**
   - **`dY == 0` (apex):** No vertical movement this frame.
   - **`dY < 0` (ascending):** Loops `-dY` times stepping `sprite0_y - 1`. Each pixel checks `candidate_screen_y >= player_min_y` (scoreboard ceiling) and `check_sprite_collision` (overhead solid tiles). On any block, sets `player_jump_idx = JUMP_ARC_FALL_IDX` (`13`) so the robot bonks cleanly and enters smooth descent on the next frame.
   - **`dY > 0` (descending):** Loops `dY` times stepping `sprite0_y + 1` via `check_sprite_collision`. On any block (floor or higher platform), immediately resets `player_jump_idx = 0` and `player_jump_vx = 0` so the robot lands flush.
5. **Jumping off a ledge:**
   - If the floor below is lower than the takeoff height, the robot completes all `+16 px` of the descent table, hits `$80` (`player_jump_idx = 0`), and `apply_player_gravity` seamlessly takes over (`8 px/frame`) until landing.
6. **Transforming mid-jump (`SHIFT`):**
   - `start_player_to_ship` runs before jump dispatch in `move_player` and clears `player_jump_idx = 0` and `player_jump_vx = 0`, immediately cancelling the jump so the player transforms cleanly in mid-air.

---

## 7. Quick Tuning Guide

All jump feel parameters live in `src/player.asm`:

- **Jump height:** Adjust the negative values in `player_jump_arc_table` (their negated sum is the exact max height in pixels) and keep the positive descent values matching (and update `JUMP_ARC_FALL_IDX` if the number of ascent/apex entries changes).
- **Apex hang-time:** Add or remove `0` entries between ascent and descent (and update `JUMP_ARC_FALL_IDX` accordingly).
- **Diagonal jump distance:** Change `PLAYER_JUMP_VX` (`1` ≈ 16 px across a flat jump; `2` ≈ 32 px). Note that if `PLAYER_JUMP_VX > 1`, step `X` in a 1-pixel `djnz` loop (like `.move_player_step_x`) to keep flush wall collisions.
