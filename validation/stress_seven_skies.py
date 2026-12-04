#!/usr/bin/env python3
"""Word Games — Seven Skies stress test bed (5,000 cases).

The seeded sky generator is implemented here as the reference and
run over 5,000 distinct date seeds (dayNumbers 20000-24999). The
generator spec — identical in the Muse testbed (TS), the iOS app
(Swift) and this bed:

  PRNG: LCG, state = (1664525*state + 1013904223) mod 2^32, seeded
  with dayNumber. randBelow(n): advance once, return state % n.
  All times are integer deciseconds; the flight is 600 ds (60 s);
  lanes are 0..4.
  Specials: exactly 7 — tier multiset [40,40,60,60,85,85,100]
  shuffled by Fisher-Yates (i = 6..1, j = randBelow(i+1)); special i
  spawns at 60 + i*75 + randBelow(60), lane randBelow(5) (offset
  rolled before lane).
  Commons: t from 10 while t < 590: tier = 25 if randBelow(4) == 0
  else 10; lane = randBelow(5); emit; t += 8 + randBelow(9).
  Nudge: a common sharing a special's exact (time, lane) moves to
  lane (lane+1) % 5. Output sorted by (time, specials first).

Per-seed assertions (each seed = one case): generating twice gives
an identical schedule (determinism); exactly 7 specials whose tiers
are exactly the multiset; every spawn time is within [0, 600);
every lane is in 0..4; every tier is in {10,25,40,60,85,100};
the schedule is sorted as specified; commons exist.

Three fixture dates pin this implementation to the Muse reference
implementation's published output (the same fixtures are embedded
in the iOS unit tests, pinning Swift to the same schedules):
dayNumbers 20787, 20788, 20812 — full schedules compared exactly.

Catch-scoring simulations (additional cross-checks, in the spirit
of the Word Trio bed's scoring cross-checks): for the first 1,000
seeds, a random-walk flight path (lane per decisecond) is flown
through the generated sky; a phenomenon is caught when the path's
lane equals its lane at its crossing time (spawn + 40 ds; the
100-tier crosses faster, + 25 ds). The flight total is accumulated
two independent ways — a running sum over catches in time order and
a recount from the recorded catch list grouped by tier — and the
two must agree, with per-tier counts consistent.

STORM HAZARD (2026-12-02, the user's order: "make the storm cloud
lose points not add"): a tier-60 contact is a HIT, never a catch —
it subtracts 25 points from the flight total, floored at 0, and
never enters the catch list (so it can never be a best catch or a
rare catch either). The sims apply exactly that rule and assert a
storm index never appears among the catches. The generator itself
is untouched: the parity fixtures above still pin the schedule,
storm cells included.

Progression cross-checks (2026-12-02, reworked the same day):
the plane levels up on SCORE, not grabs — stage = min(score //
100, 5), speed = 1 + 0.1 * stage, where score is the live
hazard-rule score (catches minus 25 per storm hit, floored at
0). For every simulated flight, the stage/speed pair is asserted
at every contact prefix (contacts walked in crossing order; the
stage is counted independently as the number of hundred-
thresholds crossed), plus a full 0..1000 score sweep. A storm
hit can drop the plane a stage — intended, and covered by the
prefix walk. The ladder is presentation pacing only: it never
touches the generator, crossings or scoring above.

LEVEL BANK (2026-12-04): the game now flies bank levels, not
date skies. The bank section below mirrors ArcadeLevels: the
parameterized generator core (seed + tier multiset) must agree
with the date generator on the classic multiset; the 15 levels
are deterministic, pairwise distinct, and ramped (storm count
and rare count non-decreasing, specials exactly the level's
multiset); and the dealing rotation (seeded shuffle of 1..15
per cycle) deals every level exactly once per block.

Seeded RNG 20261201, fully reproducible. Exit code 0 only if every
check passes. Part of the per-game stress-bed push rule: see README
"Build & run" — every game ships its own 5,000-case bed.

Usage: python3 validation/stress_seven_skies.py
"""

import random
import sys
from collections import Counter

SEED = 20261201
CASES = 5000
FIRST_DAY = 20000
SIM_SEEDS = 1000
MASK = 0xFFFFFFFF
SPECIAL_TIERS = [40, 40, 60, 60, 85, 85, 100]
ALLOWED_TIERS = {10, 25, 40, 60, 85, 100}

FIXTURES = {
    20787: "10-10-2-C,24-10-1-C,36-25-0-C,48-10-4-C,59-10-4-C,72-10-2-C,84-25-3-C,93-10-0-C,105-10-4-C,108-100-2-S,115-10-1-C,126-25-3-C,135-10-2-C,143-10-4-C,156-10-0-C,167-25-4-C,175-10-0-C,185-60-2-S,185-10-4-C,199-10-2-C,211-25-3-C,225-10-1-C,237-10-0-C,242-85-0-S,247-10-3-C,263-25-3-C,275-10-3-C,285-10-1-C,298-10-4-C,306-25-2-C,319-85-1-S,321-10-0-C,330-10-3-C,344-10-1-C,352-25-2-C,362-10-2-C,374-10-2-C,376-60-0-S,390-10-3-C,402-25-2-C,410-10-0-C,419-10-1-C,430-10-4-C,442-25-4-C,450-10-0-C,460-10-0-C,473-10-1-C,485-40-0-S,488-25-2-C,503-10-4-C,519-10-0-C,535-10-0-C,538-40-1-S,550-25-4-C,560-10-4-C,572-10-4-C,588-10-4-C",
    20788: "10-10-1-C,22-25-4-C,36-10-0-C,49-10-2-C,59-10-1-C,67-25-3-C,79-10-1-C,85-40-0-S,95-10-1-C,105-10-4-C,114-25-2-C,129-10-1-C,140-10-2-C,154-10-2-C,166-60-3-S,170-25-0-C,186-10-3-C,196-10-0-C,212-10-3-C,223-25-2-C,236-10-3-C,243-85-2-S,246-10-1-C,258-10-3-C,268-25-3-C,283-10-0-C,298-10-2-C,312-40-1-S,313-10-4-C,329-25-1-C,339-10-0-C,350-10-1-C,364-10-2-C,380-25-0-C,389-10-0-C,397-85-0-S,399-10-1-C,413-10-0-C,424-25-3-C,435-10-0-C,448-10-0-C,458-100-1-S,461-10-3-C,474-25-2-C,490-10-0-C,506-10-0-C,515-10-2-C,526-25-2-C,541-10-0-C,550-10-1-C,562-10-4-C,567-60-0-S,575-25-4-C,586-10-1-C",
    20812: "10-10-3-C,24-25-3-C,33-10-1-C,41-10-4-C,56-10-4-C,66-25-1-C,77-85-4-S,79-10-0-C,89-10-1-C,103-10-4-C,111-25-4-C,124-10-2-C,134-10-2-C,144-10-0-C,155-25-4-C,163-10-0-C,177-10-2-C,178-60-0-S,187-10-3-C,197-25-3-C,211-85-2-S,212-10-4-C,223-10-1-C,237-10-3-C,253-25-3-C,266-10-4-C,276-10-4-C,290-10-1-C,305-25-0-C,313-10-3-C,324-40-2-S,324-10-0-C,335-10-2-C,349-25-0-C,358-10-4-C,368-10-4-C,382-10-0-C,395-25-4-C,401-100-4-S,408-10-1-C,423-10-3-C,435-10-4-C,445-25-3-C,460-10-0-C,466-60-0-S,468-10-0-C,478-10-4-C,492-25-0-C,508-10-2-C,517-10-0-C,529-10-3-C,539-25-1-C,548-10-4-C,551-40-4-S,559-10-1-C,569-10-1-C,579-25-3-C",
}


def generate(day_number):
    state = day_number & MASK

    def rand_below(n):
        nonlocal state
        state = (1664525 * state + 1013904223) & MASK
        return state % n

    tiers = list(SPECIAL_TIERS)
    for i in range(6, 0, -1):
        j = rand_below(i + 1)
        tiers[i], tiers[j] = tiers[j], tiers[i]
    specials = []
    for i in range(7):
        spawn = 60 + i * 75 + rand_below(60)
        lane = rand_below(5)
        specials.append((spawn, tiers[i], lane, "S"))
    commons = []
    t = 10
    while t < 590:
        tier = 25 if rand_below(4) == 0 else 10
        lane = rand_below(5)
        commons.append((t, tier, lane, "C"))
        t += 8 + rand_below(9)
    spec_keys = {(s[0], s[2]) for s in specials}
    fixed = []
    for (t, tier, lane, k) in commons:
        if (t, lane) in spec_keys:
            lane = (lane + 1) % 5
        fixed.append((t, tier, lane, k))
    out = specials + fixed
    out.sort(key=lambda e: (e[0], 0 if e[3] == "S" else 1))
    return out


def encode(schedule):
    return ",".join(f"{t}-{tier}-{lane}-{k}" for t, tier, lane, k in schedule)


# ----------------------------------------------------------------
# Level bank (2026-12-04, the user's order: 15 levels saved up,
# a NEW one dealt every play instead of the same sky all day).
# Mirrors DailyGames/ArcadeLevels.swift + the level path of
# SevenSkiesGenerator: a level's sky is the SAME generator core
# run on the level's fixed seed with its ramped special-tier
# multiset. Dealing mirrors ArcadeLevelRotation: a seeded
# shuffle of 1..15 per cycle (SeededShuffle = FNV-1a +
# mulberry32 Fisher-Yates), no repeat inside a block, fresh
# shuffle on exhaustion.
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


def seven_skies_level_tiers(level):
    """ArcadeLevels.sevenSkiesLevel: storms 1->3, rares 2->4,
    100s take half the rares (rounded down), 40s fill the rest."""
    ramp = (level - 1) * 2 // 14
    storms = 1 + ramp
    rares = 2 + ramp
    hundreds = rares // 2
    eighty_fives = rares - hundreds
    forties = 7 - storms - rares
    return [40] * forties + [60] * storms + [85] * eighty_fives + [100] * hundreds


def generate_level(seed, tiers_in):
    """The generator core with an explicit seed + tier multiset
    (the Swift schedule(seed:specialTiers:)). generate(day) above
    is this with the classic multiset — the bank checks assert
    the two agree on the fixture days."""
    state = seed & MASK

    def rand_below(n):
        nonlocal state
        state = (1664525 * state + 1013904223) & MASK
        return state % n

    tiers = list(tiers_in)
    for i in range(len(tiers) - 1, 0, -1):
        j = rand_below(i + 1)
        tiers[i], tiers[j] = tiers[j], tiers[i]
    specials = []
    for i in range(len(tiers)):
        spawn = 60 + i * 75 + rand_below(60)
        lane = rand_below(5)
        specials.append((spawn, tiers[i], lane, "S"))
    commons = []
    t = 10
    while t < 590:
        tier = 25 if rand_below(4) == 0 else 10
        lane = rand_below(5)
        commons.append((t, tier, lane, "C"))
        t += 8 + rand_below(9)
    spec_keys = {(s[0], s[2]) for s in specials}
    fixed = []
    for (t, tier, lane, k) in commons:
        if (t, lane) in spec_keys:
            lane = (lane + 1) % 5
        fixed.append((t, tier, lane, k))
    out = specials + fixed
    out.sort(key=lambda e: (e[0], 0 if e[3] == "S" else 1))
    return out


def main():
    failures = []

    def fail(kind, detail):
        failures.append((kind, detail))
        print(f"  FAIL  {kind}  {detail}")

    # Fixtures first: this implementation must reproduce the Muse
    # reference implementation's published schedules exactly.
    for day, expected in FIXTURES.items():
        got = encode(generate(day))
        if got != expected:
            fail("fixture mismatch", f"day {day}")
    if failures:
        print("RESULT: FAIL — fixture mismatch (generator drift)")
        return 1
    print("  PASS  fixtures  3 reference dates reproduced exactly")

    rng = random.Random(SEED)
    counts = Counter()
    sim_checks = 0

    for n in range(CASES):
        day = FIRST_DAY + n
        sched = generate(day)
        if sched != generate(day):
            fail("determinism", f"day {day}")
            break
        specials = [e for e in sched if e[3] == "S"]
        if len(specials) != 7 or \
                sorted(e[1] for e in specials) != SPECIAL_TIERS:
            fail("specials", f"day {day}: {[(e[0], e[1]) for e in specials]}")
            break
        if any(not (0 <= e[0] < 600) for e in sched):
            fail("time window", f"day {day}")
            break
        if any(not (0 <= e[2] <= 4) for e in sched):
            fail("lane range", f"day {day}")
            break
        if any(e[1] not in ALLOWED_TIERS for e in sched):
            fail("tier set", f"day {day}")
            break
        keys = [(e[0], 0 if e[3] == "S" else 1) for e in sched]
        if keys != sorted(keys):
            fail("sort order", f"day {day}")
            break
        if not any(e[3] == "C" for e in sched):
            fail("no commons", f"day {day}")
            break
        counts["schedules"] += 1

        if n < SIM_SEEDS:
            # Random-walk flight path: one lane per decisecond.
            lane = rng.randrange(5)
            path = []
            for _ in range(640):
                if rng.random() < 0.06:
                    lane = max(0, min(4, lane + rng.choice([-1, 1])))
                path.append(lane)
            caught = []
            hits = 0
            gross = 0
            for idx, (t, tier, pl, kind) in enumerate(sched):
                crossing = t + (25 if tier == 100 else 40)
                if crossing < len(path) and path[crossing] == pl:
                    if tier == 60:
                        hits += 1  # storm HIT — a hazard, not a catch
                    else:
                        caught.append(idx)
                        gross += tier
            # The hazard rule, applied identically three ways:
            # gross catches minus 25 per storm hit, floored at 0.
            running = max(0, gross - 25 * hits)
            recount = max(0, sum(sched[i][1] for i in caught) - 25 * hits)
            by_tier = Counter(sched[i][1] for i in caught)
            grouped = max(0, sum(tier * c for tier, c in by_tier.items())
                          - 25 * hits)
            if running != recount or recount != grouped:
                fail("scoring", f"day {day}: running={running} "
                                 f"recount={recount} grouped={grouped}")
                break
            if len(caught) != len(set(caught)):
                fail("double catch", f"day {day}")
                break
            if any(sched[i][1] == 60 for i in caught):
                fail("storm caught", f"day {day}: a storm cell "
                                     "entered the catch list")
                break
            # Progression per 100 points: walk the flight's
            # contacts in CROSSING order, accumulating the live
            # hazard-rule score, and at every prefix assert the
            # stage is exactly the number of whole-hundred
            # thresholds the score has crossed (counted
            # independently of the stage formula), capped at 5,
            # with speed exactly 1 + 0.1 * stage. A storm hit can
            # DROP the score — and the stage with it; the walk
            # covers that, so no monotonicity is asserted here
            # (speed monotonicity in score is swept below).
            events = []
            for idx, (t, tier, pl, kind) in enumerate(sched):
                crossing = t + (25 if tier == 100 else 40)
                if crossing < len(path) and path[crossing] == pl:
                    events.append((crossing, idx, tier))
            events.sort()
            gross_p = 0
            hits_p = 0
            for _crossing, _idx, tier in events:
                if tier == 60:
                    hits_p += 1
                else:
                    gross_p += tier
                score_p = max(0, gross_p - 25 * hits_p)
                stage = min(score_p // 100, 5)
                speed = 1.0 + 0.1 * stage
                thresholds = sum(1 for h in (100, 200, 300, 400, 500)
                                 if score_p >= h)
                if stage != thresholds or \
                        abs(speed - (1.0 + 0.1 * thresholds)) > 1e-9:
                    fail("progression", f"day {day}: score={score_p} "
                                        f"stage={stage} speed={speed}")
                    break
            if failures:
                break
            sim_checks += 1
            counts["flight sims"] += 1
            counts["progression"] += 1

    # Full stage sweep: every score 0..1000 sits at exactly the
    # number of hundred-thresholds it has crossed (cap 5), and
    # speed is monotone non-decreasing in score.
    prev_speed = 0.0
    for s in range(1001):
        expect = sum(1 for h in (100, 200, 300, 400, 500) if s >= h)
        speed = 1.0 + 0.1 * min(s // 100, 5)
        if min(s // 100, 5) != expect or speed < prev_speed:
            fail("progression sweep", f"score={s}")
            break
        prev_speed = speed

    # Level bank (2026-12-04): the parameterized core must agree
    # with the date generator on the classic multiset, and the 15
    # bank levels must be 15 distinct, deterministic skies whose
    # special multisets match the ramp (storms and rares rising,
    # never falling), all inside the generator's invariants.
    for day in FIXTURES:
        if generate_level(day, SPECIAL_TIERS) != generate(day):
            fail("level core parity", f"day {day}: parameterized core "
                                      "disagrees with the date generator")
            break
    level_encodings = []
    prev_storms, prev_rares = 0, 0
    for level in range(1, 16):
        tiers = seven_skies_level_tiers(level)
        seed = fnv1a(f"sevenskies-level-{level}")
        sched = generate_level(seed, tiers)
        if sched != generate_level(seed, tiers):
            fail("level determinism", f"level {level}")
            break
        specials = [e for e in sched if e[3] == "S"]
        if sorted(e[1] for e in specials) != sorted(tiers):
            fail("level specials", f"level {level}: "
                                   f"{sorted(e[1] for e in specials)} != {sorted(tiers)}")
            break
        storms = sum(1 for e in specials if e[1] == 60)
        rares = sum(1 for e in specials if e[1] >= 85)
        if storms < prev_storms or rares < prev_rares:
            fail("level ramp", f"level {level}: storms {storms} / rares {rares} fell")
            break
        prev_storms, prev_rares = storms, rares
        if any(not (0 <= e[0] < 600) or not (0 <= e[2] <= 4)
               or e[1] not in ALLOWED_TIERS for e in sched):
            fail("level invariants", f"level {level}")
            break
        if sched != sorted(sched, key=lambda e: (e[0], 0 if e[3] == "S" else 1)):
            fail("level sort", f"level {level}")
            break
        level_encodings.append(encode(sched))
        counts["level bank"] += 1
    if len(set(level_encodings)) != 15:
        fail("level distinctness", f"{len(set(level_encodings))} distinct skies of 15")
    check_dealing(fail, "sevenSkies")

    if failures:
        print(f"RESULT: FAIL — {len(failures)} failing check(s)")
        return 1
    print("Seven Skies stress bed:")
    print(f"  PASS  schedules  {counts['schedules']}")
    print(f"  PASS  level bank  {counts['level bank']} levels, distinct + ramped, dealing rotation verified")
    print(f"  PASS  flight-scoring sims  {sim_checks}")
    print(f"  PASS  progression per-100  {counts['progression']} sims + 0..1000 score sweep")
    print(f"RESULT: PASS — {counts['schedules']}/5,000 schedule checks, "
          f"{sim_checks} flight-scoring cross-checks")
    return 0


if __name__ == "__main__":
    sys.exit(main())
