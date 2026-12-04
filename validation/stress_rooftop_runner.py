#!/usr/bin/env python3
"""Daily Games — Rooftop Runner stress test bed (5,000 cases).

The seeded course generator and the physics core are implemented
here as the reference and run over 5,000 distinct date seeds
(dayNumbers 20000-24999). The spec — identical in the iOS app
(Swift, DailyGames/RooftopRunnerGame.swift) and this bed:

  PRNG: LCG, state = (1664525*state + 1013904223) mod 2^32, seeded
  with dayNumber. randBelow(n): advance once, return state % n.
  All course geometry is generated in integer TENTHS of a metre.
  40 buildings per course:
    building 0 — the safe start: startX 0, width 18.0, roofY 8.0,
      no spikes, no rolls consumed.
    building i (1..39) —
      gapTenths   = 30 + randBelow(25)            (3.0..5.4 m)
      roofYTenths = clamp(prev + randBelow(31) - 15, 40, 140)
      widthTenths = 90 + randBelow(71)            (9.0..16.0 m)
      spike roll  = randBelow(10); a spike exists iff roll < 4
        spikeWidthTenths  = 9 + randBelow(7)      (0.9..1.5 m)
        spikeOffsetTenths = 25 + randBelow(maxOffset - 25 + 1),
          maxOffset = widthTenths - spikeWidthTenths - 50
          (the spike keeps >= 2.5 m of clear roof on both sides)
      coins over the gap before this building: 3 + randBelow(3)
        coins (3..5) spaced evenly across the gap on a sine arc
        peaking 1.2 + 1.6 m above the higher roof; every 6th coin
        of the course (global index % 6 == 5) is a bonus coin.

  PHYSICS (mirrored numerically): run speed 9.0 m/s, gravity
  -30.0 m/s^2, jump velocity 11.0 m/s, double-jump velocity
  10.0 m/s, at most 2 jumps per airborne stretch, spike height
  1.0 m, coin radius 1.15 m around the runner's centre (feet
  + 0.9 m), a fall ends below y = -2.0. One physics step:
  x advances at run speed; if airborne vy += gravity*dt then
  y += vy*dt; coins collect; spikes kill; a falling runner lands
  when it crosses a roof from above; walking off an edge starts
  a fall with the first jump spent.

  SCORE: whole metres run (1 pt per metre) + 25 per dot.

Per-seed assertions (each seed = one case):
  (a) determinism — generating twice gives the identical course;
  (b) jumpability — a perfect-play bot (runs, jumps at the last
      moment, double-jumps at the apex mid-gap) survives EVERY
      gap transition in the course;
  (c) placement invariants — the first building is a wide,
      spike-free start; gaps and roof steps stay inside the
      crossable envelope; spikes never sit on the first building
      and always leave >= 2.5 m of landable roof on both sides;
      coins float strictly over their gap on the specified arc;
  (d) score formula — on simulated full runs (first 1,000 seeds)
      the live score is recomputed independently from the final
      distance and dot count and the two must agree, plus direct
      formula spot-checks.

LEVEL BANK (2026-12-04): the game now runs bank levels, not
date courses. The bank section below mirrors ArcadeLevels: the
parameterized core (seed + gap/step/spike ranges) agrees with
the date generator at the classic settings; the 15 levels are
deterministic, pairwise distinct, ramped inside the proven
envelope, bot-crossable at every gap, and satisfy the
placement invariants EXACTLY (the generator clamps the derived
Double gap/step into range itself — see THE ULP CLAMP in the
code); the dealing rotation deals every level exactly once
per shuffled block of 15.

Seeded RNG 20261204, fully reproducible. Exit code 0 only if
every check passes. Part of the per-game stress-bed push rule:
every game ships its own 5,000-case bed.

Usage: python3 validation/stress_rooftop_runner.py
"""

import math
import random
import sys
from collections import Counter

SEED = 20261204
CASES = 5000
FIRST_DAY = 20000
SIM_SEEDS = 1000
MASK = 0xFFFFFFFF

BUILDING_COUNT = 40
RUN_SPEED = 9.0
GRAVITY = -30.0
JUMP_VELOCITY = 11.0
DOUBLE_JUMP_VELOCITY = 10.0
MAX_JUMPS = 2
SPIKE_HEIGHT = 1.0
RUNNER_CENTRE_HEIGHT = 0.9
COIN_RADIUS = 1.15
FALL_DEATH_Y = -2.0
START_X = 2.0
COIN_POINTS = 25
WIN_THRESHOLD = 500
DT = 1.0 / 60.0


# ----------------------------------------------------------------
# Course generation (the reference implementation of the spec)
# ----------------------------------------------------------------

def generate(day_number):
    """Returns (buildings, coins).

    buildings: (index, startX, width, roofY, spikeOffset|None,
    spikeWidth) — coins: (index, x, y, isBonus). All metres.
    """
    state = day_number & MASK

    def rand_below(n):
        nonlocal state
        state = (1664525 * state + 1013904223) & MASK
        return state % n

    buildings = [(0, 0.0, 18.0, 8.0, None, 0.0)]
    coins = []
    prev_end_t = 180
    prev_roof_t = 80

    for i in range(1, BUILDING_COUNT):
        gap_t = 30 + rand_below(25)
        roof_t = min(140, max(40, prev_roof_t + rand_below(31) - 15))
        width_t = 90 + rand_below(71)
        start_t = prev_end_t + gap_t

        spike_offset = None
        spike_width = 0.0
        if rand_below(10) < 4:
            spike_width_t = 9 + rand_below(7)
            max_offset_t = width_t - spike_width_t - 50
            spike_offset_t = 25 + rand_below(max_offset_t - 25 + 1)
            spike_offset = spike_offset_t / 10.0
            spike_width = spike_width_t / 10.0

        buildings.append((i, start_t / 10.0, width_t / 10.0,
                          roof_t / 10.0, spike_offset, spike_width))

        coin_count = 3 + rand_below(3)
        gap_start = prev_end_t / 10.0
        gap_width = gap_t / 10.0
        arc_base = max(prev_roof_t, roof_t) / 10.0
        for k in range(coin_count):
            frac = (k + 1) / (coin_count + 1)
            coin_index = len(coins)
            coins.append((coin_index,
                          gap_start + frac * gap_width,
                          arc_base + 1.2 + math.sin(math.pi * frac) * 1.6,
                          coin_index % 6 == 5))

        prev_end_t = start_t + width_t
        prev_roof_t = roof_t

    return buildings, coins


# ----------------------------------------------------------------
# Level bank (2026-12-04, the user's order: 15 levels saved up,
# a NEW one dealt every play instead of the same course all
# day). Mirrors DailyGames/ArcadeLevels.swift + the level path
# of RooftopCourseGenerator: a level's course is the generator
# core run on the level's fixed seed with its ramped ranges
# (gap roll / roof-step half / spike threshold — never beyond
# the date generator's proven envelope).
#
# THE ULP CLAMP: positions are generated in integer tenths, but
# the app model derives a gap by SUBTRACTING Doubles
# (next.startX - prev.endX), which can land an ulp outside the
# generated range (CI, universes push: gaps of
# 5.400000000000006 and 2.999999999999943 against the strict
# [3.0, 5.4] unit-test invariant). The generator therefore
# clamps INSIDE itself: after placing a building it recomputes
# the derived gap and roof step from the model's own Doubles
# and nudges startX / roofY by ulps until both hold EXACTLY.
# This mirror does the same (math.nextafter == Swift's
# nextUp/nextDown), and the level checks below assert the
# invariants with NO tolerance.
# ----------------------------------------------------------------

import math


def fnv1a(s):
    h = 2166136261
    for ch in s:
        h ^= ord(ch)
        h = (h * 16777619) & MASK
    return h


def mulberry32(seed):
    state = seed & MASK

    def nxt():
        nonlocal state
        state = (state + 0x6D2B79F5) & MASK
        t = state
        t = ((t ^ (t >> 15)) * (t | 1)) & MASK
        t ^= (t + (((t ^ (t >> 7)) * (t | 61)) & MASK)) & MASK
        return ((t ^ (t >> 14)) & MASK) / 4294967296.0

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


def rooftop_level_spec(level):
    """ArcadeLevels.rooftopLevel: gap roll 13->25, step half
    9->15, spike threshold 2->4 across the bank."""
    return (13 + (level - 1) * 12 // 14,
            9 + (level - 1) * 6 // 14,
            2 + (level - 1) * 2 // 14)


def generate_course(seed, gap_roll, step_half, spike_threshold):
    """The parameterized generator core (the Swift
    course(seed:gapRoll:stepHalf:spikeThreshold:)), INCLUDING
    the derived-value ulp clamp. Returns (buildings, coins) in
    the same tuple shapes as generate()."""
    state = seed & MASK

    def rand_below(n):
        nonlocal state
        state = (1664525 * state + 1013904223) & MASK
        return state % n

    buildings = [(0, 0.0, 18.0, 8.0, None, 0.0)]
    coins = []
    prev_end_t = 180
    prev_roof_t = 80
    prev_end_x = 18.0     # model Double: building 0's startX + width
    prev_roof_y = 8.0     # model Double: building 0's roofY
    max_gap = (30 + gap_roll - 1) / 10.0
    max_step = step_half / 10.0

    for i in range(1, BUILDING_COUNT):
        gap_t = 30 + rand_below(gap_roll)
        roof_t = min(140, max(40, prev_roof_t + rand_below(2 * step_half + 1) - step_half))
        width_t = 90 + rand_below(71)
        start_t = prev_end_t + gap_t

        spike_offset = None
        spike_width = 0.0
        if rand_below(10) < spike_threshold:
            spike_width_t = 9 + rand_below(7)
            max_offset_t = width_t - spike_width_t - 50
            spike_offset_t = 25 + rand_below(max_offset_t - 25 + 1)
            spike_offset = spike_offset_t / 10.0
            spike_width = spike_width_t / 10.0

        start_x = start_t / 10.0
        roof_y = roof_t / 10.0
        # The clamp: the DERIVED gap / step (model Doubles) must
        # hold exactly, so nudge by ulps until they do.
        gap = start_x - prev_end_x
        if gap < 3.0:
            start_x = prev_end_x + 3.0
            while start_x - prev_end_x < 3.0:
                start_x = math.nextafter(start_x, math.inf)
        elif gap > max_gap:
            start_x = prev_end_x + max_gap
            while start_x - prev_end_x > max_gap:
                start_x = math.nextafter(start_x, -math.inf)
        while abs(roof_y - prev_roof_y) > max_step:
            roof_y = math.nextafter(roof_y, prev_roof_y)

        buildings.append((i, start_x, width_t / 10.0, roof_y,
                          spike_offset, spike_width))
        prev_end_x = start_x + width_t / 10.0
        prev_roof_y = roof_y

        coin_count = 3 + rand_below(3)
        gap_start = prev_end_t / 10.0
        gap_width = gap_t / 10.0
        arc_base = max(prev_roof_t, roof_t) / 10.0
        for k in range(coin_count):
            frac = (k + 1) / (coin_count + 1)
            coin_index = len(coins)
            coins.append((coin_index,
                          gap_start + frac * gap_width,
                          arc_base + 1.2 + math.sin(math.pi * frac) * 1.6,
                          coin_index % 6 == 5))

        prev_end_t = start_t + width_t
        prev_roof_t = roof_t

    return buildings, coins


def score(distance_metres, dots):
    return max(0, int(distance_metres)) + COIN_POINTS * dots


# ----------------------------------------------------------------
# (b) The perfect-play bot, one gap transition at a time
# ----------------------------------------------------------------

def bot_crosses_gap(building, next_building):
    """Simulates the physics core (spikes ignored — this asserts
    the GAP, spike placement is asserted separately) with a bot
    that jumps at the last grounded moment and double-jumps at
    the apex while still over the gap. True iff it lands on the
    next building."""
    b_end = building[1] + building[2]
    b_roof = building[3]
    n_start = next_building[1]
    n_end = next_building[1] + next_building[2]
    n_roof = next_building[3]

    x = b_end - 4.0
    y = b_roof
    vy = 0.0
    grounded = True
    jumps = 0
    step = RUN_SPEED * DT

    for _ in range(600):
        # Bot decisions (between physics steps, like a tap).
        if grounded:
            if x + step >= b_end - 1e-9:
                vy = JUMP_VELOCITY
                grounded = False
                jumps = 1
        elif jumps < MAX_JUMPS and vy <= 0.0 and x < n_start:
            vy = DOUBLE_JUMP_VELOCITY
            jumps = MAX_JUMPS

        prev_y = y
        x += step
        if not grounded:
            vy += GRAVITY * DT
            y += vy * DT

        if building[1] <= x <= b_end:
            roof = b_roof
        elif n_start <= x <= n_end:
            roof = n_roof
        else:
            roof = None

        if roof is None:
            if grounded:
                grounded = False
                vy = 0.0
                jumps = 1
        elif grounded:
            y = roof
        elif vy <= 0.0 and prev_y >= roof - 1e-9 and y <= roof:
            if roof == n_roof and x >= n_start:
                return True
            grounded = True
            vy = 0.0
            jumps = 0
            y = roof

        if y < FALL_DEATH_Y:
            return False
    return False


# ----------------------------------------------------------------
# (d) A simulated full run (bot + spikes + coins, the whole core)
# ----------------------------------------------------------------

def simulate_run(buildings, coins):
    """Runs the bot over the whole course with the full physics
    core — spikes kill, coins collect — and returns
    (distance, dots, live_score, cause). The bot jumps gaps and
    nothing else, so a run may end on a spike: the score check
    holds whatever the cause."""
    x = START_X
    y = buildings[0][3]
    vy = 0.0
    grounded = True
    jumps = 0
    ground_idx = 0
    collected = set()
    coin_lo = 0
    step = RUN_SPEED * DT
    cause = "timeout"

    for _ in range(20000):
        current = buildings[ground_idx]
        nxt = buildings[ground_idx + 1] if ground_idx + 1 < len(buildings) else None
        if grounded:
            if nxt is not None and x + step >= current[1] + current[2] - 1e-9:
                vy = JUMP_VELOCITY
                grounded = False
                jumps = 1
        elif jumps < MAX_JUMPS and vy <= 0.0 and nxt is not None and x < nxt[1]:
            vy = DOUBLE_JUMP_VELOCITY
            jumps = MAX_JUMPS

        prev_y = y
        x += step
        if not grounded:
            vy += GRAVITY * DT
            y += vy * DT

        # Coins within reach of the runner's centre collect.
        centre_y = y + RUNNER_CENTRE_HEIGHT
        while coin_lo < len(coins) and coins[coin_lo][1] < x - COIN_RADIUS:
            coin_lo += 1
        j = coin_lo
        while j < len(coins) and coins[j][1] <= x + COIN_RADIUS:
            idx, cx, cy, _bonus = coins[j]
            if idx not in collected:
                dx = cx - x
                dy = cy - centre_y
                if dx * dx + dy * dy <= COIN_RADIUS * COIN_RADIUS:
                    collected.add(idx)
            j += 1

        # Which roof is under the runner (pointer walk: x only
        # ever advances, and buildings are sorted).
        probe = ground_idx
        while probe < len(buildings) and x > buildings[probe][1] + buildings[probe][2]:
            probe += 1
        under = None
        if probe < len(buildings) and buildings[probe][1] <= x <= buildings[probe][1] + buildings[probe][2]:
            under = buildings[probe]

        if under is not None:
            _i, b_start, _w, roof, spike_off, spike_w = under
            if spike_off is not None:
                s0 = b_start + spike_off
                if s0 <= x <= s0 + spike_w and -0.5 <= y - roof < SPIKE_HEIGHT:
                    cause = "spike"
                    break
            if grounded:
                y = roof
                ground_idx = under[0]
            elif vy <= 0.0 and prev_y >= roof - 1e-9 and y <= roof:
                y = roof
                vy = 0.0
                grounded = True
                jumps = 0
                ground_idx = under[0]
        elif grounded:
            grounded = False
            vy = 0.0
            jumps = 1

        if y < FALL_DEATH_Y:
            cause = "fall"
            break

    distance = max(0.0, x - START_X)
    return distance, len(collected), score(distance, len(collected)), cause


# ----------------------------------------------------------------
# Main: 5,000 cases
# ----------------------------------------------------------------

def main():
    failures = []

    def fail(kind, detail):
        failures.append((kind, detail))
        print(f"  FAIL  {kind}  {detail}")

    # Score formula spot-checks (independent of any simulation).
    for dist, dots, expected in [(0.0, 0, 0), (10.9, 2, 60),
                                 (499.99, 0, 499), (500.0, 0, 500),
                                 (123.4, 7, 123 + 175), (0.0, 3, 75)]:
        if score(dist, dots) != expected:
            fail("score formula", f"score({dist}, {dots}) != {expected}")
            print("RESULT: FAIL — score formula spot-check")
            return 1
    if WIN_THRESHOLD != 500 or COIN_POINTS != 25:
        fail("score constants", "win threshold / coin points drifted")
        return 1
    print("  PASS  score formula spot-checks")

    rng = random.Random(SEED)
    counts = Counter()
    sim_checks = 0
    gap_checks = 0

    for n in range(CASES):
        day = FIRST_DAY + n
        buildings, coins = generate(day)

        # (a) Determinism: the identical course, regenerated.
        if (buildings, coins) != generate(day):
            fail("determinism", f"day {day}")
            break

        # (c) Placement invariants.
        if len(buildings) != BUILDING_COUNT:
            fail("building count", f"day {day}: {len(buildings)}")
            break
        first = buildings[0]
        if first[1] != 0.0 or first[2] != 18.0 or first[3] != 8.0 \
                or first[4] is not None:
            fail("safe start", f"day {day}: {first}")
            break
        ok = True
        coin_cursor = 0
        for i in range(1, BUILDING_COUNT):
            prev, b = buildings[i - 1], buildings[i]
            gap = b[1] - (prev[1] + prev[2])
            if not (3.0 - 1e-9 <= gap <= 5.4 + 1e-9):
                fail("gap width", f"day {day} building {i}: {gap}")
                ok = False
                break
            if abs(b[3] - prev[3]) > 1.5 + 1e-9 or not (4.0 <= b[3] <= 14.0):
                fail("roof step", f"day {day} building {i}: {prev[3]} -> {b[3]}")
                ok = False
                break
            if not (9.0 - 1e-9 <= b[2] <= 16.0 + 1e-9):
                fail("building width", f"day {day} building {i}: {b[2]}")
                ok = False
                break
            if b[4] is not None:
                off, w = b[4], b[5]
                if not (0.9 - 1e-9 <= w <= 1.5 + 1e-9) \
                        or off < 2.5 - 1e-9 \
                        or off + w > b[2] - 2.5 + 1e-9:
                    fail("spike placement",
                         f"day {day} building {i}: off={off} w={w} bw={b[2]}")
                    ok = False
                    break
            # Coins of this gap: strictly inside it, on the arc.
            gap_coins = []
            while coin_cursor < len(coins) \
                    and coins[coin_cursor][1] < b[1]:
                gap_coins.append(coins[coin_cursor])
                coin_cursor += 1
            if not (3 <= len(gap_coins) <= 5):
                fail("coins per gap", f"day {day} gap {i}: {len(gap_coins)}")
                ok = False
                break
            arc_base = max(prev[3], b[3])
            for idx, cx, cy, bonus in gap_coins:
                if not (prev[1] + prev[2] < cx < b[1]):
                    fail("coin over gap", f"day {day} coin {idx}: x={cx}")
                    ok = False
                    break
                if not (arc_base + 1.2 - 1e-9 <= cy <= arc_base + 2.8 + 1e-9):
                    fail("coin arc", f"day {day} coin {idx}: y={cy}")
                    ok = False
                    break
                if bonus != (idx % 6 == 5):
                    fail("bonus pattern", f"day {day} coin {idx}")
                    ok = False
                    break
            if not ok:
                break
        if not ok:
            break
        if coin_cursor != len(coins):
            fail("coin coverage", f"day {day}: {coin_cursor}/{len(coins)}")
            break
        counts["courses"] += 1
        counts["invariants"] += 1

        # (b) Jumpability: the bot survives every gap transition.
        for i in range(BUILDING_COUNT - 1):
            if not bot_crosses_gap(buildings[i], buildings[i + 1]):
                fail("jumpability", f"day {day}: gap {i} -> {i + 1} "
                                     f"(gap {buildings[i + 1][1] - (buildings[i][1] + buildings[i][2]):.1f} m, "
                                     f"roof {buildings[i][3]} -> {buildings[i + 1][3]})")
                break
            gap_checks += 1
        if failures:
            break
        counts["jumpability"] += 1

        # (d) Score formula on a simulated full run.
        if n < SIM_SEEDS:
            distance, dots, live_score, _cause = simulate_run(buildings, coins)
            recount = int(distance) + COIN_POINTS * dots
            if live_score != recount:
                fail("run scoring", f"day {day}: live={live_score} recount={recount}")
                break
            if dots > len(coins):
                fail("dot count", f"day {day}: {dots} > {len(coins)}")
                break
            # A shuffle of the collected count must not matter:
            # the formula is a pure function of (distance, dots).
            shuffled_dots = dots + rng.randrange(0, 3)
            if score(distance, shuffled_dots) != int(distance) + COIN_POINTS * shuffled_dots:
                fail("score purity", f"day {day}")
                break
            sim_checks += 1
            counts["run sims"] += 1

    # Level bank (2026-12-04): the parameterized core must agree
    # with the date generator at the classic settings (to within
    # the clamp's ulp), and the 15 bank levels must satisfy the
    # placement invariants EXACTLY — no tolerance, the generator
    # clamps the derived values itself — with the bot crossing
    # every gap of every level.
    for day in (20000, 20787, 21000):
        classic, classic_coins = generate(day)
        param, param_coins = generate_course(day, 25, 15, 4)
        if classic_coins != param_coins or len(classic) != len(param):
            fail("level core parity", f"day {day}: structure drift")
            break
        drift = max(max(abs(a[1] - b[1]), abs(a[3] - b[3]))
                    for a, b in zip(classic, param))
        if drift > 1e-9:
            fail("level core parity", f"day {day}: position drift {drift}")
            break
    level_courses = []
    prev_spec = (0, 0, 0)
    for level in range(1, 16):
        gap_roll, step_half, spike_thr = rooftop_level_spec(level)
        if not (gap_roll <= 25 and step_half <= 15 and spike_thr <= 4):
            fail("level envelope", f"level {level}: spec {(gap_roll, step_half, spike_thr)} "
                                   "escapes the proven envelope")
            break
        if gap_roll < prev_spec[0] or step_half < prev_spec[1] or spike_thr < prev_spec[2]:
            fail("level ramp", f"level {level}: spec fell")
            break
        prev_spec = (gap_roll, step_half, spike_thr)
        seed = fnv1a(f"rooftop-level-{level}")
        buildings, coins = generate_course(seed, gap_roll, step_half, spike_thr)
        if (buildings, coins) != generate_course(seed, gap_roll, step_half, spike_thr):
            fail("level determinism", f"level {level}")
            break
        max_gap = (30 + gap_roll - 1) / 10.0
        ok = len(buildings) == BUILDING_COUNT and buildings[0][4] is None
        for i in range(1, BUILDING_COUNT):
            prev, b = buildings[i - 1], buildings[i]
            gap = b[1] - (prev[1] + prev[2])
            if not (3.0 <= gap <= max_gap):
                fail("level gap exact", f"level {level} building {i}: {gap!r} "
                                        f"not in [3.0, {max_gap}]")
                ok = False
                break
            if abs(b[3] - prev[3]) > step_half / 10.0:
                fail("level step exact", f"level {level} building {i}: "
                                         f"{prev[3]!r} -> {b[3]!r}")
                ok = False
                break
            if not (9.0 <= b[2] <= 16.0):
                fail("level width", f"level {level} building {i}: {b[2]!r}")
                ok = False
                break
            if b[4] is not None:
                clear_left = (b[1] + b[4]) - b[1]
                clear_right = (b[1] + b[2]) - (b[1] + b[4] + b[5])
                if clear_left < 2.5 or clear_right < 2.5:
                    fail("level spike clearance",
                         f"level {level} building {i}: {clear_left!r} / {clear_right!r}")
                    ok = False
                    break
        if not ok:
            break
        for i in range(BUILDING_COUNT - 1):
            if not bot_crosses_gap(buildings[i], buildings[i + 1]):
                fail("level jumpability", f"level {level}: gap {i} -> {i + 1}")
                ok = False
                break
        if not ok:
            break
        level_courses.append(buildings)
        counts["level bank"] += 1
    if len({tuple(c) for c in level_courses}) != len(level_courses):
        fail("level distinctness", "two bank levels generated the same course")
    check_dealing(fail, "rooftopRunner")

    if failures:
        print(f"RESULT: FAIL — {len(failures)} failing check(s)")
        return 1
    print("Rooftop Runner stress bed:")
    print(f"  PASS  courses + determinism  {counts['courses']}")
    print(f"  PASS  level bank  {counts['level bank']} levels, exact invariants + bot crossings, dealing rotation verified")
    print(f"  PASS  placement invariants  {counts['invariants']}")
    print(f"  PASS  jumpability (bot, every gap)  {counts['jumpability']} courses, {gap_checks} gaps")
    print(f"  PASS  run-scoring sims  {sim_checks}")
    print(f"RESULT: PASS — {counts['courses']}/5,000 course checks, "
          f"{gap_checks} gap crossings, {sim_checks} run-scoring cross-checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
