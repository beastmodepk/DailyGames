#!/usr/bin/env python3
"""Word Games — Stack Tower stress test bed (5,000 cases).

A faithful Python model of the Swift StackTowerLogic trim /
perfect / miss maths (DailyGames/StackTowerGame.swift), run over
5,000 random drop sequences. The model spec — identical in the
app (Swift) and this bed:

  Normalized space: the base block has width 1.0 centred at 0, so
  every block lives on [-0.5, 0.5]; a block is (offset, width)
  with left = offset - width/2, right = offset + width/2. The
  moving block always starts a floor at the TOP block's width.

  drop(pos): the moving block's interval is [pos - w/2, pos + w/2]
  with w = the top block's width. The overlap interval against
  the top block is [max(lefts), min(rights)].
    overlap <= 0                      -> MISS; the run ends there.
    |pos - top.offset| <= EPSILON     -> PERFECT; the new block is
                                         the top block exactly
                                         (full width kept).
    otherwise                         -> PLACED; the new block IS
                                         the overlap interval:
                                         width = overlap length,
                                         offset = its midpoint.
  PERFECT is checked only after the miss check (a drop cannot be
  perfect with no overlap), exactly as in Swift.
  EPSILON = 0.04 (4% of the base width).
  Score = floors = number of blocks placed above the base.

Per-drop assertions (each random sequence = one case):
  (a) width never increases and never goes negative (a placed or
      perfect block's width is in (0, previous width]);
  (b) a perfect drop (centre within EPSILON, with overlap) keeps
      the width — and the offset — EXACTLY;
  (c) a drop is a miss IFF the overlap <= 0, and the run ends
      there: the tower is unchanged by the miss, the model
      refuses further drops, and the sequence stops;
  (d) the trim result equals an INDEPENDENT recomputation of the
      overlap: for two equal-width intervals the overlap length
      is w - |pos - top.offset| and the trimmed centre is the
      midpoint of the two centres — computed here from the centre
      distance alone, never from the interval endpoints the model
      itself used;
  (e) score == number of placed blocks == len(tower) - 1 at
      every step;
  (f) every block's interval stays within the base span
      [-0.5, 0.5] (a trimmed block is a sub-interval of the block
      below, which is inductively a sub-interval of the base).

Sequences mix three aim strategies so both deep towers and
early misses are exercised: near-centre aim (gaussian around the
top block's centre — produces perfects and thin trims), uniform
aim across the whole slide range [-1.1, 1.1] (produces misses),
and dead-on aim (exactly the top centre, offset by at most
EPSILON — guaranteed perfects while the tower is wide).

LEVEL BANK (2026-12-04): the game now plays bank levels, not
one fixed configuration. The bank section below mirrors
ArcadeLevels: level 1 is exactly the original configuration,
the configs ramp across the 15 levels (narrower base, faster
slide), the drop maths is re-verified under every level's
starting width, and the dealing rotation deals every level
exactly once per shuffled block of 15.

SPEED SCALE (2026-12-04, the redesign): the EFFECTIVE sweep
speed is the raw bank curve x 0.7 at every level and floor
(StackTowerLogic.speedScale; the raw cap 3.0 is applied before
scaling, so the effective cap is 2.1). Drop outcomes are
position-driven — the trim / perfect / miss maths never sees
the speed — so the completability proofs below carry over to
the slower game unchanged; the bank section's speed mirror
asserts the scaled curve exactly.

Seeded RNG 20261204, fully reproducible. Exit code 0 only if
every check passes. Part of the per-game stress-bed push rule:
see README "Build & run" — every game ships its own 5,000-case
bed.

Usage: python3 validation/stress_stack_tower.py
"""

import random
import sys
from collections import Counter

SEED = 20261204
CASES = 5000
EPSILON = 0.04
SLIDE_AMPLITUDE = 1.1
BASE_LEFT, BASE_RIGHT = -0.5, 0.5
MAX_DROPS = 60
TOL = 1e-9


class StackTower:
    """The model under test — a line-for-line port of Swift's
    StackTowerLogic.drop(atPosition:)."""

    def __init__(self, start_width=1.0):
        self.tower = [(0.0, start_width)]  # (offset, width), base first
        self.perfects = 0
        self.is_over = False

    @property
    def floors(self):
        return len(self.tower) - 1

    @property
    def top(self):
        return self.tower[-1]

    def drop(self, pos):
        """Returns (outcome, new_width, new_offset); outcome is
        'placed', 'perfect' or 'missed' (None fields on a miss)."""
        if self.is_over:
            return ("missed", None, None)
        top_offset, top_width = self.top
        moving_left = pos - top_width / 2
        moving_right = pos + top_width / 2
        top_left = top_offset - top_width / 2
        top_right = top_offset + top_width / 2
        overlap_left = max(moving_left, top_left)
        overlap_right = min(moving_right, top_right)
        overlap = overlap_right - overlap_left
        if overlap <= 0:
            self.is_over = True
            return ("missed", None, None)
        if abs(pos - top_offset) <= EPSILON:
            self.tower.append((top_offset, top_width))
            self.perfects += 1
            return ("perfect", top_width, top_offset)
        new_width = overlap
        new_offset = (overlap_left + overlap_right) / 2
        self.tower.append((new_offset, new_width))
        return ("placed", new_width, new_offset)


def independent_overlap(pos, top_offset, top_width):
    """The overlap recomputed WITHOUT interval endpoints: for two
    intervals of EQUAL width w whose centres are d apart, the
    overlap length is w - d (when positive) and the trimmed
    interval's centre is the midpoint of the two centres. This is
    deliberately a different derivation from the model's
    max/min-endpoint computation, so agreement is a real check.
    Returns (overlap_length, trimmed_centre)."""
    d = abs(pos - top_offset)
    return top_width - d, (pos + top_offset) / 2


def aim(rng, strategy, top_offset, top_width):
    if strategy == 0:
        # Near-centre aim: usually lands, sometimes perfect.
        return top_offset + rng.gauss(0.0, 0.18)
    if strategy == 1:
        # Anywhere in the slide range: misses are common.
        return rng.uniform(-SLIDE_AMPLITUDE, SLIDE_AMPLITUDE)
    # Dead-on aim: within EPSILON of the centre by construction.
    return top_offset + rng.uniform(-EPSILON, EPSILON)


# ----------------------------------------------------------------
# Level bank (2026-12-04, the user's order: 15 levels saved up,
# a NEW one dealt every play). Mirrors ArcadeLevels.swift: a
# level is a config tuple (starting width, base speed, per-floor
# speed ramp) fed into the SAME trim/perfect/miss maths — the
# model above with a narrower base. Level 1 is exactly the
# game's original configuration. Dealing mirrors
# ArcadeLevelRotation (seeded shuffle of 1..15 per cycle).
# ----------------------------------------------------------------

MASK32 = 0xFFFFFFFF


def fnv1a(s):
    h = 2166136261
    for ch in s:
        h ^= ord(ch)
        h = (h * 16777619) & MASK32
    return h


def mulberry32(seed):
    state = seed & MASK32

    def nxt():
        nonlocal state
        state = (state + 0x6D2B79F5) & MASK32
        t = state
        t = ((t ^ (t >> 15)) * (t | 1)) & MASK32
        t ^= (t + (((t ^ (t >> 7)) * (t | 61)) & MASK32)) & MASK32
        return ((t ^ (t >> 14)) & MASK32) / 4294967296.0

    return nxt


def seeded_shuffle(items, seed):
    rand = mulberry32(seed)
    arr = list(items)
    for i in range(len(arr) - 1, 0, -1):
        j = int(rand() * (i + 1))
        arr[i], arr[j] = arr[j], arr[i]
    return arr


def check_dealing(fail, game_id, blocks=4):
    """The rotation contract, per game: every cycle's order is a
    permutation of 1..15 (no repeat inside a block), the same
    cycle always deals the same order, and over whole blocks
    every level is dealt exactly once per block."""
    orders = []
    for c in range(blocks):
        order = seeded_shuffle(list(range(1, 16)),
                               fnv1a(f"arcadelevels-{game_id}-cycle-{c}"))
        if sorted(order) != list(range(1, 16)):
            fail("dealing", f"{game_id} cycle {c}: not a permutation of 1..15")
            return
        orders.append(order)
    again = seeded_shuffle(list(range(1, 16)),
                           fnv1a(f"arcadelevels-{game_id}-cycle-0"))
    if again != orders[0]:
        fail("dealing", f"{game_id}: cycle-0 order is not deterministic")
        return
    tally = Counter(lv for order in orders for lv in order)
    if any(tally[lv] != blocks for lv in range(1, 16)):
        fail("dealing", f"{game_id}: uneven deal over {blocks} blocks")


def stack_tower_level(level):
    """ArcadeLevels.stackTowerLevel: start width 1.00 -> 0.72,
    base speed 0.90 -> 1.32, per-floor ramp 0.12 -> 0.19. These
    are the RAW curve values; the effective sweep speed is the
    raw curve x SPEED_SCALE (below)."""
    t = (level - 1) / 14.0
    return (1.0 - 0.28 * t, 0.90 + 0.42 * t, 0.12 + 0.07 * t)


# The redesign's slower block (the user's approved order,
# 2026-12-04): StackTowerLogic.speedScale — every effective
# speed is the raw curve x 0.7, cap included.
SPEED_SCALE = 0.7


def level_speed(config, floor):
    """StackTowerLogic's effective speed with a level config:
    SPEED_SCALE x the raw curve, the raw 3.0 cap applied BEFORE
    scaling (so the effective cap is 2.1)."""
    _w, base, per_floor = config
    return SPEED_SCALE * min(base + per_floor * max(floor, 0), 3.0)


def main():
    failures = []

    def fail(kind, detail):
        failures.append((kind, detail))
        print(f"  FAIL  {kind}  {detail}")

    rng = random.Random(SEED)
    counts = Counter()

    for case in range(CASES):
        game = StackTower()
        strategy = rng.randrange(3)
        placed_blocks = 0
        ended_in_miss = False

        for _drop_no in range(MAX_DROPS):
            top_offset, top_width = game.top
            pos = aim(rng, strategy, top_offset, top_width)

            # Independent expectations, computed BEFORE the drop
            # from the centre distance alone (assertion d's basis,
            # and the miss oracle for c).
            indep_overlap, indep_centre = independent_overlap(
                pos, top_offset, top_width)
            expect_miss = indep_overlap <= 0
            expect_perfect = (not expect_miss
                              and abs(pos - top_offset) <= EPSILON)
            tower_before = list(game.tower)

            outcome, new_width, new_offset = game.drop(pos)

            # (c) miss iff overlap <= 0.
            if expect_miss and outcome != "missed":
                fail("miss oracle", f"case {case}: pos={pos} top="
                                    f"({top_offset},{top_width}) "
                                    f"overlap={indep_overlap} -> {outcome}")
                break
            if not expect_miss and outcome == "missed":
                fail("miss oracle", f"case {case}: pos={pos} top="
                                    f"({top_offset},{top_width}) "
                                    f"overlap={indep_overlap} -> missed")
                break

            if outcome == "missed":
                # (c) the run ends there: tower untouched, and a
                # further drop is refused without effect.
                if game.tower != tower_before or not game.is_over:
                    fail("miss state", f"case {case}: miss mutated "
                                       "the tower or left the run open")
                    break
                again = game.drop(top_offset)  # dead-on, would land
                if again[0] != "missed" or game.tower != tower_before:
                    fail("drop after miss", f"case {case}: a drop "
                                            "after the miss changed the run")
                    break
                ended_in_miss = True
                counts["misses"] += 1
                break

            placed_blocks += 1

            # (a) width never increases, never negative.
            if not (0 < new_width <= top_width + TOL):
                fail("width monotonic", f"case {case}: width "
                                        f"{top_width} -> {new_width}")
                break

            if expect_perfect:
                counts["perfects"] += 1
                # (b) perfect keeps width AND offset exactly.
                if outcome != "perfect" or new_width != top_width \
                        or new_offset != top_offset:
                    fail("perfect keeps width", f"case {case}: pos={pos} "
                                                f"top=({top_offset},{top_width}) "
                                                f"-> ({new_offset},{new_width}) "
                                                f"outcome={outcome}")
                    break
            else:
                # (d) trim equals the independent recomputation.
                if outcome != "placed" \
                        or abs(new_width - indep_overlap) > TOL \
                        or abs(new_offset - indep_centre) > TOL:
                    fail("trim recomputation", f"case {case}: pos={pos} "
                                               f"top=({top_offset},{top_width}) "
                                               f"model=({new_offset},{new_width}) "
                                               f"indep=({indep_centre},{indep_overlap})")
                    break
                counts["placed"] += 1

            # (e) score == number of placed blocks.
            if game.floors != placed_blocks \
                    or game.floors != len(game.tower) - 1:
                fail("score", f"case {case}: floors={game.floors} "
                              f"placed={placed_blocks}")
                break

            # (f) the new block stays within the base span.
            left = new_offset - new_width / 2
            right = new_offset + new_width / 2
            if left < BASE_LEFT - TOL or right > BASE_RIGHT + TOL:
                fail("base span", f"case {case}: block "
                                  f"[{left},{right}] escapes "
                                  f"[{BASE_LEFT},{BASE_RIGHT}]")
                break
            counts["drops"] += 1

        if failures:
            break
        if not ended_in_miss:
            counts["survived"] += 1
        counts["sequences"] += 1

    # Level bank (2026-12-04): level 1 must be exactly the
    # game's original configuration; the configs ramp (base
    # narrows, speeds rise, cap respected); and the trim /
    # perfect / miss maths must hold under EVERY level's
    # starting width — the same assertions (a)-(f) as the main
    # bed, with the base span shrunk to the level's width.
    if stack_tower_level(1) != (1.0, 0.90, 0.12):
        fail("level config", f"level 1 is {stack_tower_level(1)}, not the original config")
    prev_cfg = None
    for level in range(1, 16):
        cfg = stack_tower_level(level)
        start_width, base_speed, per_floor = cfg
        if prev_cfg is not None:
            if not (start_width < prev_cfg[0] and base_speed > prev_cfg[1]
                    and per_floor > prev_cfg[2]):
                fail("level ramp", f"level {level}: config {cfg} did not ramp "
                                   f"from {prev_cfg}")
                break
        prev_cfg = cfg
        if level_speed(cfg, 0) != SPEED_SCALE * base_speed \
                or level_speed(cfg, 10000) != SPEED_SCALE * 3.0:
            fail("level speed", f"level {level}: scaled speed formula / "
                                f"cap broken (effective = raw x {SPEED_SCALE})")
            break
        half = start_width / 2
        lrng = random.Random(SEED + level)
        level_drops = 0
        for _seq in range(40):
            game = StackTower(start_width=start_width)
            strategy = lrng.randrange(3)
            placed_blocks = 0
            for _drop_no in range(MAX_DROPS):
                top_offset, top_width = game.top
                pos = aim(lrng, strategy, top_offset, top_width)
                indep_overlap, indep_centre = independent_overlap(
                    pos, top_offset, top_width)
                expect_miss = indep_overlap <= 0
                expect_perfect = (not expect_miss
                                  and abs(pos - top_offset) <= EPSILON)
                tower_before = list(game.tower)
                outcome, new_width, new_offset = game.drop(pos)
                if expect_miss != (outcome == "missed"):
                    fail("level miss oracle", f"level {level}: pos={pos} "
                                              f"overlap={indep_overlap} -> {outcome}")
                    break
                if outcome == "missed":
                    if game.tower != tower_before or not game.is_over:
                        fail("level miss state", f"level {level}")
                    break
                placed_blocks += 1
                if not (0 < new_width <= top_width + TOL):
                    fail("level width monotonic", f"level {level}: "
                                                  f"{top_width} -> {new_width}")
                    break
                if expect_perfect:
                    if outcome != "perfect" or new_width != top_width \
                            or new_offset != top_offset:
                        fail("level perfect", f"level {level}")
                        break
                elif outcome != "placed" \
                        or abs(new_width - indep_overlap) > TOL \
                        or abs(new_offset - indep_centre) > TOL:
                    fail("level trim", f"level {level}")
                    break
                if game.floors != placed_blocks:
                    fail("level score", f"level {level}")
                    break
                if new_offset - new_width / 2 < -half - TOL \
                        or new_offset + new_width / 2 > half + TOL:
                    fail("level base span", f"level {level}: block escapes "
                                            f"the level's base span")
                    break
                level_drops += 1
            if failures:
                break
        if failures:
            break
        counts["level drops"] += level_drops
        counts["level bank"] += 1
    check_dealing(fail, "stackTower")

    if failures:
        print(f"RESULT: FAIL — {len(failures)} failing check(s)")
        return 1
    print("Stack Tower stress bed:")
    print(f"  PASS  level bank  {counts['level bank']} levels, configs ramped, "
          f"{counts['level drops']} drops under level widths, dealing rotation verified")
    print(f"  PASS  drop sequences  {counts['sequences']}")
    print(f"  PASS  drops checked  {counts['drops']} "
          f"({counts['placed']} trimmed, {counts['perfects']} perfect, "
          f"{counts['misses']} run-ending misses)")
    print(f"RESULT: PASS — {counts['sequences']}/5,000 drop-sequence checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
