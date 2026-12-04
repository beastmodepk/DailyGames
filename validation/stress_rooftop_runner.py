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
      plain kind, no spikes, no rolls consumed.
    building i (1..39) — rolls consumed in this order:
      kind roll = randBelow(5): 0 plain, 1 water tower,
        2 antenna, 3 AC unit, 4 billboard (scenery only).
      elevation: mode roll = randBelow(10); a STAIR candidate
        iff roll < stairThreshold (classic 3). A candidate rolls
        direction (randBelow(2): 0 = up), tread count
        2 + randBelow(2), and per tread a rise of
        4 + randBelow(5) tenths (0.4..0.8 m) and a width of
        22 + randBelow(9) tenths (2.2..3.0 m). The stair stands
        iff the final roof (prev +/- total rise) stays inside
        4.0..14.0 m, else the transition is a plain step.
      gaps: a stair rolls TWO gaps (onto the first tread, off
        the last tread onto the roof), a plain transition ONE —
        each gapTenths = 30 + randBelow(gapRoll) (classic
        3.0..5.4 m); a plain transition's roof is
        clamp(prev + randBelow(2*stepHalf+1) - stepHalf, 40, 140).
      width: band roll = randBelow(100) — short (roll < 25):
        50 + randBelow(31) tenths (5.0..8.0 m); medium (< 75):
        90 + randBelow(71) (9.0..16.0 m); long:
        170 + randBelow(51) (17.0..22.0 m).
      spike roll = randBelow(10); a spike exists iff
        roll < spikeThreshold AND widthTenths >= 90 (short
        roofs never carry one — the clearances cannot fit)
        spikeWidthTenths  = 9 + randBelow(7)      (0.9..1.5 m)
        spikeOffsetTenths = 25 + randBelow(maxOffset - 25 + 1),
          maxOffset = widthTenths - spikeWidthTenths - 50
          (the spike keeps >= 2.5 m of clear roof on both sides)
      coins over the FIRST gap before this building:
        3 + randBelow(3) coins (3..5) spaced evenly across the
        gap on a sine arc peaking 1.2 + 1.6 m above the higher
        of the two surfaces it joins; every 6th coin of the
        course (global index % 6 == 5) is a bonus coin.

  TRAVERSABILITY: every segment of every transition sits inside
  the proven jump envelope — gaps 3.0..maxGap, each individual
  rise (plain step, single tread, or the hop off the last
  tread) at most the level's step cap, treads at most 0.8 m.
  A stair's TOTAL rise (up to 2.4 m) may exceed the single-step
  cap only by chaining capped rises; consecutive buildings may
  differ by more than the step cap ONLY across a stair run.
  Treads are contiguous (each starts where the previous ends).

  PHYSICS (mirrored numerically): run speed 9.0 m/s, gravity
  -30.0 m/s^2, jump velocity 11.0 m/s, double-jump velocity
  10.0 m/s, at most 2 jumps per airborne stretch, spike height
  1.0 m, coin radius 1.15 m around the runner's centre (feet
  + 0.9 m), a fall ends below y = -2.0. One physics step:
  x advances at run speed; if airborne vy += gravity*dt then
  y += vy*dt; coins collect; spikes kill; a falling runner
  lands when it crosses a SURFACE (roof or tread) from above;
  walking off an edge starts a fall with the first jump spent.

  SCORE: whole metres run (1 pt per metre) + 25 per dot.

Per-seed assertions (each seed = one case):
  (a) determinism — generating twice gives the identical course;
  (b) jumpability — a perfect-play bot searching a small grid
      of human-plausible lines (jump earlier or at the edge;
      double jump at the apex, while dropping to the target
      roof, or never) survives EVERY transition in the course,
      stair runs included;
  (c) placement invariants — the first building is a wide,
      spike-free start; every transition satisfies the segment
      contract above; spikes never sit on the first building,
      never on a roof under 9.0 m wide, and always leave
      >= 2.5 m of landable roof on both sides; coins float
      strictly over their gap on the specified arc, never over
      a roof or a tread;
  (d) variety tallies — across the 5,000 courses every building
      kind occurs, short AND long roofs occur, stair runs occur,
      and at least one stair chains a total rise past the
      classic 1.5 m single-step cap;
  (e) score formula — on simulated full runs (first 1,000 seeds)
      the live score is recomputed independently from the final
      distance and dot count and the two must agree, plus direct
      formula spot-checks.

LEVEL BANK (2026-12-04): the game now runs bank levels, not
date courses. The bank section below mirrors ArcadeLevels: the
parameterized core (seed + gap/step/spike/stair ranges) agrees
with the date generator at the classic settings; the 15 levels
are deterministic, pairwise distinct, ramped inside the proven
envelope, bot-crossable at every transition, and satisfy the
placement invariants EXACTLY (the generator clamps the derived
Double gap/rise into range itself — see THE ULP CLAMP in the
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

# Generator v2 classic settings + geometry bounds.
CLASSIC_GAP_ROLL = 25
CLASSIC_STEP_HALF = 15
CLASSIC_SPIKE_THRESHOLD = 4
CLASSIC_STAIR_THRESHOLD = 3
MAX_STAIR_RISE = 0.8
MIN_WIDTH = 5.0
MAX_WIDTH = 22.0
EPS = 1e-9


# ----------------------------------------------------------------
# Course generation (the reference implementation of the spec).
# One core, two placements: generate() places the raw integer
# tenths (the date checks below use 1e-9 tolerances, as before);
# generate_course() applies THE ULP CLAMP segment by segment,
# exactly like the Swift core, and the level checks assert the
# invariants with no tolerance.
# ----------------------------------------------------------------

def _clamp_start(x, from_end, max_gap):
    gap = x - from_end
    if gap < 3.0:
        x = from_end + 3.0
        while x - from_end < 3.0:
            x = math.nextafter(x, math.inf)
    elif gap > max_gap:
        x = from_end + max_gap
        while x - from_end > max_gap:
            x = math.nextafter(x, -math.inf)
    return x


def _clamp_roof(y, from_y, cap):
    while abs(y - from_y) > cap:
        y = math.nextafter(y, from_y)
    return y


def _generate_core(seed, gap_roll, step_half, spike_threshold,
                   stair_threshold, clamp):
    """Returns (buildings, steps, coins).

    buildings: (index, startX, width, roofY, spikeOffset|None,
    spikeWidth, kind) — steps: (startX, width, roofY, baseY) —
    coins: (index, x, y, isBonus). All metres.
    """
    state = seed & MASK

    def rand_below(n):
        nonlocal state
        state = (1664525 * state + 1013904223) & MASK
        return state % n

    buildings = [(0, 0.0, 18.0, 8.0, None, 0.0, 0)]
    steps = []
    coins = []
    prev_end_t = 180
    prev_roof_t = 80
    prev_end_x = 18.0     # model Double: last placed surface end
    prev_roof_y = 8.0     # model Double: last placed surface roof
    max_gap = (30 + gap_roll - 1) / 10.0
    max_step = step_half / 10.0

    for i in range(1, BUILDING_COUNT):
        kind = rand_below(5)

        is_stair = False
        sign = 1
        rises = []
        tread_widths = []
        final_roof_t = prev_roof_t
        if rand_below(10) < stair_threshold:
            up = rand_below(2) == 0
            tread_count = 2 + rand_below(2)
            for _ in range(tread_count):
                rises.append(4 + rand_below(5))
                tread_widths.append(22 + rand_below(9))
            target = prev_roof_t + sum(rises) if up else prev_roof_t - sum(rises)
            if 40 <= target <= 140:
                is_stair = True
                sign = 1 if up else -1
                final_roof_t = target
            else:
                rises = []
                tread_widths = []

        gap1_t = 30 + rand_below(gap_roll)
        gap2_t = 30 + rand_below(gap_roll) if is_stair else 0
        if is_stair:
            roof_t = final_roof_t
        else:
            roof_t = min(140, max(40, prev_roof_t
                                  + rand_below(2 * step_half + 1) - step_half))
        start_t = prev_end_t + gap1_t + sum(tread_widths) + gap2_t

        band = rand_below(100)
        if band < 25:
            width_t = 50 + rand_below(31)
        elif band < 75:
            width_t = 90 + rand_below(71)
        else:
            width_t = 170 + rand_below(51)

        spike_offset = None
        spike_width = 0.0
        if rand_below(10) < spike_threshold and width_t >= 90:
            spike_width_t = 9 + rand_below(7)
            max_offset_t = width_t - spike_width_t - 50
            spike_offset_t = 25 + rand_below(max_offset_t - 25 + 1)
            spike_offset = spike_offset_t / 10.0
            spike_width = spike_width_t / 10.0

        first_tread_roof_t = roof_t
        if is_stair:
            base_y = min(prev_roof_t, final_roof_t) / 10.0
            tread_start_t = prev_end_t + gap1_t
            cum = 0
            for j in range(len(tread_widths)):
                cum += rises[j]
                tread_roof_t = prev_roof_t + sign * cum
                if j == 0:
                    first_tread_roof_t = tread_roof_t
                if clamp:
                    if j == 0:
                        sx = _clamp_start(tread_start_t / 10.0,
                                          prev_end_x, max_gap)
                    else:
                        sx = prev_end_x   # contiguous, exactly
                    ry = _clamp_roof(tread_roof_t / 10.0,
                                     prev_roof_y, MAX_STAIR_RISE)
                else:
                    sx = tread_start_t / 10.0
                    ry = tread_roof_t / 10.0
                w = tread_widths[j] / 10.0
                steps.append((sx, w, ry, base_y))
                prev_end_x = sx + w
                prev_roof_y = ry
                tread_start_t += tread_widths[j]

        if clamp:
            start_x = _clamp_start(start_t / 10.0, prev_end_x, max_gap)
            roof_y = _clamp_roof(roof_t / 10.0, prev_roof_y,
                                 MAX_STAIR_RISE if is_stair else max_step)
        else:
            start_x = start_t / 10.0
            roof_y = roof_t / 10.0
        buildings.append((i, start_x, width_t / 10.0, roof_y,
                          spike_offset, spike_width, kind))
        prev_end_x = start_x + width_t / 10.0
        prev_roof_y = roof_y

        coin_count = 3 + rand_below(3)
        gap_start = prev_end_t / 10.0
        gap_width = gap1_t / 10.0
        arc_base = max(prev_roof_t, first_tread_roof_t) / 10.0
        for k in range(coin_count):
            frac = (k + 1) / (coin_count + 1)
            coin_index = len(coins)
            coins.append((coin_index,
                          gap_start + frac * gap_width,
                          arc_base + 1.2 + math.sin(math.pi * frac) * 1.6,
                          coin_index % 6 == 5))

        prev_end_t = start_t + width_t
        prev_roof_t = roof_t

    return buildings, steps, coins


def generate(day_number):
    """The date path at the classic settings, raw tenths."""
    return _generate_core(day_number, CLASSIC_GAP_ROLL, CLASSIC_STEP_HALF,
                          CLASSIC_SPIKE_THRESHOLD, CLASSIC_STAIR_THRESHOLD,
                          clamp=False)


def generate_course(seed, gap_roll, step_half, spike_threshold, stair_threshold):
    """The parameterized generator core (the Swift
    course(seed:gapRoll:stepHalf:spikeThreshold:stairThreshold:)),
    INCLUDING the derived-value ulp clamp."""
    return _generate_core(seed, gap_roll, step_half, spike_threshold,
                          stair_threshold, clamp=True)


def score(distance_metres, dots):
    return max(0, int(distance_metres)) + COIN_POINTS * dots


def surfaces_of(buildings, steps):
    """All landable surfaces, sorted by startX:
    (start, width, roof, spikeOffset|None, spikeWidth)."""
    surfs = [(b[1], b[2], b[3], b[4], b[5]) for b in buildings]
    surfs += [(s[0], s[1], s[2], None, 0.0) for s in steps]
    surfs.sort(key=lambda s: s[0])
    return surfs


# ----------------------------------------------------------------
# (b) The perfect-play bot, one transition at a time.
#
# A single fixed jump rule cannot play stairs: jumping at the
# last moment overshoots a narrow tread on a steep staircase,
# and any one double-jump timing is wrong for some staircase
# shape. So the bot SEARCHES a small grid of human-plausible
# lines — one jump tap per gap at a chosen moment, one
# double-jump tap per airborne stretch at a chosen trigger —
# and the transition counts as traversable iff SOME line in
# the grid ends grounded on the far building. Every strategy
# is something a player can actually do (tap earlier or later,
# double jump at the apex or while dropping to the target
# roof, or not at all); the grid contains no physics a player
# doesn't have.
# ----------------------------------------------------------------

BOT_STRATEGIES = (
    [(0.0, "apex"), (0.6, "never"), (1.2, "never"), (0.0, "drop0.0"),
     (1.8, "never"), (0.6, "drop0.0"), (0.0, "drop0.5"), (2.4, "never"),
     (1.2, "drop0.0"), (3.0, "never"), (0.6, "apex"), (1.8, "drop0.0"),
     (2.4, "drop0.0"), (3.0, "drop0.0"), (1.2, "apex"), (1.8, "apex"),
     (2.4, "apex"), (3.0, "apex"), (0.6, "drop0.5"), (1.2, "drop0.5"),
     (1.8, "drop0.5"), (2.4, "drop0.5"), (3.0, "drop0.5"), (0.0, "never")]
)


def _bot_attempt(surfaces, jump_offset, dj_mode):
    """One line through one transition: surfaces =
    [(start, width, roof)], launch building first, target
    building last, any stair treads between. The bot runs
    (contiguous treads are simply run up or down), jumps when
    it comes within jump_offset of the end of its surface
    before a REAL gap, and double-jumps per dj_mode. True iff
    it ends grounded on the LAST surface."""
    step = RUN_SPEED * DT

    def surface_at(x):
        for s in surfaces:
            if s[0] - EPS <= x <= s[0] + s[1] + EPS:
                return s
        return None

    first = surfaces[0]
    last = surfaces[-1]
    x = first[0] + first[1] - 4.0
    y = first[2]
    vy = 0.0
    grounded = True
    jumps = 0

    for _ in range(1200):
        # Bot decisions (between physics steps, like a tap).
        if grounded:
            cur = surface_at(x)
            if cur is not None:
                cur_end = cur[0] + cur[1]
                nxt = None
                for s in surfaces:
                    if s[0] >= cur_end - EPS:
                        nxt = s
                        break
                if nxt is not None and nxt[0] > cur_end + EPS \
                        and x + step >= cur_end - jump_offset - EPS:
                    vy = JUMP_VELOCITY
                    grounded = False
                    jumps = 1
        elif jumps < MAX_JUMPS:
            fire = False
            if dj_mode == "apex":
                fire = vy <= 0.0
            elif dj_mode != "never" and vy <= 0.0 \
                    and surface_at(x) is None:
                tgt = None
                for s in surfaces:
                    if s[0] > x:
                        tgt = s
                        break
                margin = 0.5 if dj_mode == "drop0.5" else 0.0
                if tgt is not None and y <= tgt[2] + margin + EPS:
                    fire = True
            if fire:
                vy = DOUBLE_JUMP_VELOCITY
                jumps = MAX_JUMPS

        prev_y = y
        x += step
        if not grounded:
            vy += GRAVITY * DT
            y += vy * DT

        s = surface_at(x)
        if s is None:
            if grounded:
                grounded = False
                vy = 0.0
                jumps = 1
        elif grounded:
            y = s[2]
            if s is last:
                return True
        elif vy <= 0.0 and prev_y >= s[2] - EPS and y <= s[2]:
            y = s[2]
            vy = 0.0
            grounded = True
            jumps = 0
            if s is last:
                return True

        if y < FALL_DEATH_Y:
            return False
    return False


def bot_crosses_transition(surfaces):
    """True iff SOME line in the strategy grid crosses the
    transition (spikes ignored — this asserts the GEOMETRY;
    spike placement is asserted separately)."""
    return any(_bot_attempt(surfaces, offset, mode)
               for offset, mode in BOT_STRATEGIES)


# ----------------------------------------------------------------
# (e) A simulated full run (bot + spikes + coins, the whole core)
# ----------------------------------------------------------------

def simulate_run(buildings, steps, coins):
    """Runs the bot over the whole course with the full physics
    core — spikes kill, coins collect — and returns
    (distance, dots, live_score, cause). The bot jumps gaps and
    nothing else, so a run may end on a spike: the score check
    holds whatever the cause."""
    surfs = surfaces_of(buildings, steps)
    x = START_X
    y = surfs[0][2]
    vy = 0.0
    grounded = True
    jumps = 0
    ground_idx = 0
    collected = set()
    coin_lo = 0
    step = RUN_SPEED * DT
    cause = "timeout"

    for _ in range(30000):
        current = surfs[ground_idx]
        nxt = surfs[ground_idx + 1] if ground_idx + 1 < len(surfs) else None
        if grounded:
            if nxt is not None and nxt[0] > current[0] + current[1] + EPS \
                    and x + step >= current[0] + current[1] - EPS:
                vy = JUMP_VELOCITY
                grounded = False
                jumps = 1
        elif jumps < MAX_JUMPS and vy <= 0.0:
            probe = ground_idx
            while probe < len(surfs) and x > surfs[probe][0] + surfs[probe][1] + EPS:
                probe += 1
            over_gap = not (probe < len(surfs)
                            and surfs[probe][0] - EPS <= x
                            <= surfs[probe][0] + surfs[probe][1] + EPS)
            if over_gap:
                tgt = None
                for s in surfs[ground_idx + 1:]:
                    if s[0] > x:
                        tgt = s
                        break
                if tgt is not None and y <= tgt[2] + EPS:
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

        # Which surface is under the runner (pointer walk: x
        # only ever advances, and surfaces are sorted).
        probe = ground_idx
        while probe < len(surfs) and x > surfs[probe][0] + surfs[probe][1] + EPS:
            probe += 1
        under = None
        if probe < len(surfs) and surfs[probe][0] - EPS <= x \
                <= surfs[probe][0] + surfs[probe][1] + EPS:
            under = surfs[probe]

        if under is not None:
            b_start, _w, roof, spike_off, spike_w = under
            if spike_off is not None:
                s0 = b_start + spike_off
                if s0 <= x <= s0 + spike_w and -0.5 <= y - roof < SPIKE_HEIGHT:
                    cause = "spike"
                    break
            if grounded:
                y = roof
                ground_idx = probe
            elif vy <= 0.0 and prev_y >= roof - EPS and y <= roof:
                y = roof
                vy = 0.0
                grounded = True
                jumps = 0
                ground_idx = probe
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
# Level bank (2026-12-04, the user's order: 15 levels saved up,
# a NEW one dealt every play instead of the same course all
# day). Mirrors DailyGames/ArcadeLevels.swift + the level path
# of RooftopCourseGenerator: a level's course is the generator
# core run on the level's fixed seed with its ramped ranges
# (gap roll / roof-step half / spike threshold / stair
# threshold — never beyond the date generator's proven
# envelope).
#
# THE ULP CLAMP: positions are generated in integer tenths, but
# the app model derives a gap by SUBTRACTING Doubles
# (next.startX - prev.endX), which can land an ulp outside the
# generated range (CI, universes push: gaps of
# 5.400000000000006 and 2.999999999999943 against the strict
# [3.0, 5.4] unit-test invariant). The generator therefore
# clamps INSIDE itself: after placing each surface it
# recomputes the derived gap and rise from the model's own
# Doubles and nudges startX / roofY by ulps until both hold
# EXACTLY. generate_course above does the same (math.nextafter
# == Swift's nextUp/nextDown), and the level checks below
# assert the invariants with NO tolerance.
# ----------------------------------------------------------------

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
    9->15, spike threshold 2->4, stair threshold 1->3 across
    the bank."""
    return (13 + (level - 1) * 12 // 14,
            9 + (level - 1) * 6 // 14,
            2 + (level - 1) * 2 // 14,
            1 + (level - 1) * 2 // 14)


# ----------------------------------------------------------------
# The transition contract, shared by the date and level checks.
# tol = 1e-9 for the raw date placement, 0 for the clamped
# level placement (whose derived gaps/rises hold exactly; the
# tread RISE band keeps a 1e-9 floor tolerance in both, since
# the clamp enforces only the cap).
# ----------------------------------------------------------------

def transition_treads(steps, prev, b):
    """The stair treads standing between buildings prev and b."""
    prev_end = prev[1] + prev[2]
    return [s for s in steps
            if s[0] >= prev_end - EPS and s[0] + s[1] <= b[1] + EPS]


def check_transition(fail, label, prev, b, treads, max_gap, max_step, tol):
    """Asserts the segment contract for one transition. Returns
    the stair run's total rise (0.0 for a plain transition)."""
    prev_end = prev[1] + prev[2]
    if not treads:
        gap = b[1] - prev_end
        if not (3.0 - tol <= gap <= max_gap + tol):
            fail("gap width", f"{label}: plain gap {gap}")
            return None
        if abs(b[3] - prev[3]) > max_step + tol:
            fail("roof step", f"{label}: plain step {prev[3]} -> {b[3]} "
                              f"exceeds the cap with no stair run")
            return None
        return 0.0
    if not (2 <= len(treads) <= 3):
        fail("stair treads", f"{label}: {len(treads)} treads")
        return None
    gap_on = treads[0][0] - prev_end
    gap_off = b[1] - (treads[-1][0] + treads[-1][1])
    if not (3.0 - tol <= gap_on <= max_gap + tol):
        fail("stair entry gap", f"{label}: {gap_on}")
        return None
    if not (3.0 - tol <= gap_off <= max_gap + tol):
        fail("stair exit gap", f"{label}: {gap_off}")
        return None
    chain = prev[3]
    total = 0.0
    sign = 0.0
    for j, t in enumerate(treads):
        if j > 0:
            tread_gap = t[0] - (treads[j - 1][0] + treads[j - 1][1])
            if abs(tread_gap) > tol:
                fail("tread contiguity", f"{label}: tread {j} gap {tread_gap}")
                return None
        if not (2.2 - EPS <= t[1] <= 3.0 + EPS):
            fail("tread width", f"{label}: tread {j} width {t[1]}")
            return None
        rise = t[2] - chain
        if abs(rise) > MAX_STAIR_RISE + tol or abs(rise) < 0.4 - EPS:
            fail("tread rise", f"{label}: tread {j} rise {rise}")
            return None
        if sign == 0.0:
            sign = 1.0 if rise > 0 else -1.0
        elif (rise > 0) != (sign > 0):
            fail("stair direction", f"{label}: tread {j} reverses the run")
            return None
        total += rise
        chain = t[2]
    exit_rise = b[3] - chain
    if abs(exit_rise) > MAX_STAIR_RISE + tol:
        fail("stair exit rise", f"{label}: {exit_rise}")
        return None
    total += exit_rise
    if abs(total - (b[3] - prev[3])) > 1e-6:
        fail("stair chain", f"{label}: rises sum {total} != roof diff "
                            f"{b[3] - prev[3]}")
        return None
    return abs(total)


def check_course(fail, label, buildings, steps, coins,
                 max_gap, max_step, tol, tallies):
    """The placement invariants (c) for one whole course.
    Returns False on the first failure."""
    if len(buildings) != BUILDING_COUNT:
        fail("building count", f"{label}: {len(buildings)}")
        return False
    first = buildings[0]
    if first[1] != 0.0 or first[2] != 18.0 or first[3] != 8.0 \
            or first[4] is not None or first[6] != 0:
        fail("safe start", f"{label}: {first}")
        return False
    coin_cursor = 0
    for i in range(1, BUILDING_COUNT):
        prev, b = buildings[i - 1], buildings[i]
        if not (MIN_WIDTH - tol <= b[2] <= MAX_WIDTH + tol):
            fail("building width", f"{label} building {i}: {b[2]}")
            return False
        tallies["kinds"][b[6]] += 1
        if b[2] < 8.5:
            tallies["short roofs"] += 1
        elif b[2] > 16.5:
            tallies["long roofs"] += 1
        treads = transition_treads(steps, prev, b)
        total = check_transition(fail, f"{label} building {i}",
                                 prev, b, treads, max_gap, max_step, tol)
        if total is None:
            return False
        if treads:
            tallies["stair runs"] += 1
            tallies["best stair total"] = max(tallies["best stair total"], total)
        if b[4] is not None:
            off, w = b[4], b[5]
            if b[2] < 9.0 - tol:
                fail("spike on short roof",
                     f"{label} building {i}: width {b[2]}")
                return False
            if not (0.9 - EPS <= w <= 1.5 + EPS) \
                    or off < 2.5 - tol \
                    or off + w > b[2] - 2.5 + tol:
                fail("spike placement",
                     f"{label} building {i}: off={off} w={w} bw={b[2]}")
                return False
        # Coins of this transition: strictly inside its FIRST
        # gap (before the first tread, or before the building),
        # on the arc over the higher of the two joined surfaces.
        first_surface_start = treads[0][0] if treads else b[1]
        first_surface_roof = treads[0][2] if treads else b[3]
        gap_coins = []
        while coin_cursor < len(coins) \
                and coins[coin_cursor][1] < first_surface_start:
            gap_coins.append(coins[coin_cursor])
            coin_cursor += 1
        if not (3 <= len(gap_coins) <= 5):
            fail("coins per gap", f"{label} gap {i}: {len(gap_coins)}")
            return False
        arc_base = max(prev[3], first_surface_roof)
        for idx, cx, cy, bonus in gap_coins:
            if not (prev[1] + prev[2] < cx < first_surface_start):
                fail("coin over gap", f"{label} coin {idx}: x={cx}")
                return False
            if not (arc_base + 1.2 - EPS <= cy <= arc_base + 2.8 + EPS):
                fail("coin arc", f"{label} coin {idx}: y={cy}")
                return False
            if bonus != (idx % 6 == 5):
                fail("bonus pattern", f"{label} coin {idx}")
                return False
    if coin_cursor != len(coins):
        fail("coin coverage", f"{label}: {coin_cursor}/{len(coins)}")
        return False
    return True


def transition_surfaces(buildings, steps, i):
    """The bot's surface list for transition i -> i+1:
    [(start, width, roof)] launch, treads, target."""
    prev, b = buildings[i], buildings[i + 1]
    surfs = [(prev[1], prev[2], prev[3])]
    surfs += [(t[0], t[1], t[2]) for t in transition_treads(steps, prev, b)]
    surfs.append((b[1], b[2], b[3]))
    return surfs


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
    tallies = {"kinds": Counter(), "short roofs": 0, "long roofs": 0,
               "stair runs": 0, "best stair total": 0.0}
    sim_checks = 0
    gap_checks = 0

    for n in range(CASES):
        day = FIRST_DAY + n
        buildings, steps, coins = generate(day)

        # (a) Determinism: the identical course, regenerated.
        if (buildings, steps, coins) != generate(day):
            fail("determinism", f"day {day}")
            break

        # (c) Placement invariants.
        if not check_course(fail, f"day {day}", buildings, steps, coins,
                            max_gap=5.4, max_step=1.5, tol=EPS,
                            tallies=tallies):
            break
        counts["courses"] += 1
        counts["invariants"] += 1

        # (b) Jumpability: the bot survives every transition.
        for i in range(BUILDING_COUNT - 1):
            if not bot_crosses_transition(transition_surfaces(buildings, steps, i)):
                prev, b = buildings[i], buildings[i + 1]
                fail("jumpability", f"day {day}: transition {i} -> {i + 1} "
                                    f"(roof {prev[3]} -> {b[3]}, "
                                    f"{len(transition_treads(steps, prev, b))} treads)")
                break
            gap_checks += 1
        if failures:
            break
        counts["jumpability"] += 1

        # (e) Score formula on a simulated full run.
        if n < SIM_SEEDS:
            distance, dots, live_score, _cause = simulate_run(buildings, steps, coins)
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

    # (d) Variety tallies over the 5,000 date courses.
    if not failures:
        for kind in range(5):
            if tallies["kinds"][kind] == 0:
                fail("variety", f"building kind {kind} never occurred")
        if tallies["short roofs"] == 0 or tallies["long roofs"] == 0:
            fail("variety", f"roof bands missing: short={tallies['short roofs']} "
                            f"long={tallies['long roofs']}")
        if tallies["stair runs"] == 0:
            fail("variety", "no stair runs in 5,000 courses")
        if tallies["best stair total"] <= 1.5:
            fail("variety", f"no stair chained past the 1.5 m step cap "
                            f"(best {tallies['best stair total']})")

    # Level bank (2026-12-04): the parameterized core must agree
    # with the date generator at the classic settings (to within
    # the clamp's ulp), and the 15 bank levels must satisfy the
    # placement invariants EXACTLY — no tolerance on the derived
    # gaps, the generator clamps them itself — with the bot
    # crossing every transition of every level.
    if not failures:
        for day in (20000, 20787, 21000):
            raw_b, raw_s, raw_c = generate(day)
            par_b, par_s, par_c = generate_course(
                day, CLASSIC_GAP_ROLL, CLASSIC_STEP_HALF,
                CLASSIC_SPIKE_THRESHOLD, CLASSIC_STAIR_THRESHOLD)
            if raw_c != par_c or len(raw_b) != len(par_b) or len(raw_s) != len(par_s):
                fail("level core parity", f"day {day}: structure drift")
                break
            if [b[6] for b in raw_b] != [b[6] for b in par_b]:
                fail("level core parity", f"day {day}: kind drift")
                break
            drift = max(max(abs(a[1] - b[1]), abs(a[3] - b[3]))
                        for a, b in zip(raw_b, par_b))
            if raw_s:
                drift = max(drift, max(max(abs(a[0] - b[0]), abs(a[2] - b[2]))
                                       for a, b in zip(raw_s, par_s)))
            if drift > EPS:
                fail("level core parity", f"day {day}: position drift {drift}")
                break
    level_courses = []
    level_tallies = {"kinds": Counter(), "short roofs": 0, "long roofs": 0,
                     "stair runs": 0, "best stair total": 0.0}
    prev_spec = (0, 0, 0, 0)
    if not failures:
        for level in range(1, 16):
            gap_roll, step_half, spike_thr, stair_thr = rooftop_level_spec(level)
            spec = (gap_roll, step_half, spike_thr, stair_thr)
            if not (gap_roll <= CLASSIC_GAP_ROLL and step_half <= CLASSIC_STEP_HALF
                    and spike_thr <= CLASSIC_SPIKE_THRESHOLD
                    and stair_thr <= CLASSIC_STAIR_THRESHOLD):
                fail("level envelope", f"level {level}: spec {spec} "
                                       "escapes the proven envelope")
                break
            if any(spec[k] < prev_spec[k] for k in range(4)):
                fail("level ramp", f"level {level}: spec fell")
                break
            prev_spec = spec
            seed = fnv1a(f"rooftop-level-{level}")
            buildings, steps, coins = generate_course(
                seed, gap_roll, step_half, spike_thr, stair_thr)
            if (buildings, steps, coins) != generate_course(
                    seed, gap_roll, step_half, spike_thr, stair_thr):
                fail("level determinism", f"level {level}")
                break
            max_gap = (30 + gap_roll - 1) / 10.0
            if not check_course(fail, f"level {level}", buildings, steps, coins,
                                max_gap=max_gap, max_step=step_half / 10.0,
                                tol=0.0, tallies=level_tallies):
                break
            ok = True
            for i in range(BUILDING_COUNT - 1):
                if not bot_crosses_transition(transition_surfaces(buildings, steps, i)):
                    fail("level jumpability", f"level {level}: transition {i} -> {i + 1}")
                    ok = False
                    break
            if not ok:
                break
            level_courses.append(buildings)
            counts["level bank"] += 1
        if len(level_courses) == 15:
            if rooftop_level_spec(15) != (CLASSIC_GAP_ROLL, CLASSIC_STEP_HALF,
                                          CLASSIC_SPIKE_THRESHOLD,
                                          CLASSIC_STAIR_THRESHOLD):
                fail("level classic", "level 15 must equal the classic settings")
            if rooftop_level_spec(1) != (13, 9, 2, 1):
                fail("level one", "level 1 must stay the gentlest spec")
            if level_tallies["stair runs"] == 0:
                fail("level variety", "no stair runs in the bank")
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
    print(f"  PASS  jumpability (bot, every transition)  {counts['jumpability']} courses, {gap_checks} transitions")
    print(f"  PASS  variety  kinds {dict(tallies['kinds'])}, short roofs {tallies['short roofs']}, "
          f"long roofs {tallies['long roofs']}, stair runs {tallies['stair runs']}, "
          f"best stair total {tallies['best stair total']:.1f} m")
    print(f"  PASS  run-scoring sims  {sim_checks}")
    print(f"RESULT: PASS — {counts['courses']}/5,000 course checks, "
          f"{gap_checks} transition crossings, {sim_checks} run-scoring cross-checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
