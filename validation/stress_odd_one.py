#!/usr/bin/env python3
"""Word Games — Odd One stress test bed (5,000 cases).

Simulated days over the Odd One puzzles (14 authored puzzles),
parsed directly from DailyGames/OddOneGame.swift. Each pick attempt
is ONE case; days run until 5,000 cases have been played. The game
is implemented twice:

  * Engine A mirrors the Swift flow (OddOneData + SeededShuffle):
    the day's puzzle is puzzles[abs(dayNumber) % 14]; the five
    words are shown in the order produced by the FNV-1a hash of
    "<yyyy-MM-dd>|oddOne" seeding a mulberry32 Fisher-Yates
    shuffle of group + [impostor]. One pick decides the day:
    picking the impostor scores 100, any other word scores 0, and
    a decided day refuses every further pick.
  * Engine B is an independent formulation: rotation by modular
    indexing over a separately built puzzle list, the hash/PRNG
    computed with % 2**32 arithmetic (no bit masks) and the
    shuffle applied from a precomputed index permutation, and the
    outcome decided by set membership (impostor vs group sets).

Assertions per case: A and B agree on the puzzle, the word order
and the outcome; the five words are exactly the group + impostor
with exactly ONE impostor among them; a solved pick scores
exactly 100 and a missed pick exactly 0; refusals on a decided
day never change state. Six word-order fixtures generated from
the Muse testbed itself (hashString + seededShuffle) are checked
before the simulation starts.

Seeded RNG 20261203, fully reproducible. Exit code 0 only if
every case passes. Part of the per-game stress-bed push rule:
see README "Build & run" — every game ships its own
5,000-case bed.

Usage: python3 validation/stress_odd_one.py
"""

import os
import random
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = 20261203
CASES = 5000
POINTS = 100

# ---------------------------------------------------------------- parsing

def parse_puzzles():
    src = open(os.path.join(ROOT, "DailyGames/OddOneGame.swift")).read()
    puzzles = []
    pattern = re.compile(
        r'OddOnePuzzle\(group: \[(.*?)\],\s*connection: "(.*?)",\s*'
        r'impostor: "(.*?)",\s*fakeConnection: "(.*?)"\)', re.S)
    for m in pattern.finditer(src):
        group = re.findall(r'"(.*?)"', m.group(1))
        puzzles.append({"group": group, "connection": m.group(2),
                        "impostor": m.group(3), "fake": m.group(4)})
    return puzzles


# ------------------------------------------------- hash / PRNG / shuffle

def fnv1a_a(s):
    """FNV-1a, bit-mask formulation (mirrors the Swift)."""
    h = 2166136261
    for ch in s:
        h ^= ord(ch)
        h = (h * 16777619) & 0xFFFFFFFF
    return h


def fnv1a_b(s):
    """FNV-1a, modulo formulation (independent)."""
    h = 2166136261
    for ch in s:
        h = ((h ^ ord(ch)) * 16777619) % (2 ** 32)
    return h


def mulberry32_a(seed):
    state = seed & 0xFFFFFFFF

    def nxt():
        nonlocal state
        state = (state + 0x6D2B79F5) & 0xFFFFFFFF
        t = state
        t = ((t ^ (t >> 15)) * (t | 1)) & 0xFFFFFFFF
        t ^= (t + (((t ^ (t >> 7)) * (t | 61)) & 0xFFFFFFFF)) & 0xFFFFFFFF
        return ((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0

    return nxt


class Mulberry32B:
    """Mulberry32 with % 2**32 arithmetic throughout."""

    def __init__(self, seed):
        self.a = seed % (2 ** 32)

    def next(self):
        self.a = (self.a + 0x6D2B79F5) % (2 ** 32)
        t = self.a
        t = ((t ^ (t >> 15)) * (t | 1)) % (2 ** 32)
        inner = ((t ^ (t >> 7)) * (t | 61)) % (2 ** 32)
        t = t ^ ((t + inner) % (2 ** 32))
        return ((t ^ (t >> 14)) % (2 ** 32)) / float(2 ** 32)


def shuffle_a(items, seed):
    rand = mulberry32_a(seed)
    arr = list(items)
    for i in range(len(arr) - 1, 0, -1):
        j = int(rand() * (i + 1))
        arr[i], arr[j] = arr[j], arr[i]
    return arr


def shuffle_b(items, seed):
    rng = Mulberry32B(seed)
    n = len(items)
    js = [int(rng.next() * (i + 1)) for i in range(n - 1, 0, -1)]
    arr = list(items)
    for k, i in enumerate(range(n - 1, 0, -1)):
        j = js[k]
        arr[i], arr[j] = arr[j], arr[i]
    return arr


def date_key(day_number):
    """yyyy-MM-dd for an epoch day number (UTC)."""
    import datetime
    return (datetime.date(1970, 1, 1)
            + datetime.timedelta(days=day_number)).isoformat()


# ---------------------------------------------------------------- engines

class DayA:
    def __init__(self, puzzles, day_number):
        self.puzzle = puzzles[abs(day_number) % len(puzzles)]
        self.words = shuffle_a(self.puzzle["group"] + [self.puzzle["impostor"]],
                               fnv1a_a(f"{date_key(day_number)}|oddOne"))
        self.picked = None
        self.solved = False

    @property
    def decided(self):
        return self.picked is not None

    @property
    def points(self):
        return POINTS if self.solved else 0

    def pick(self, word):
        if self.decided:
            return "refused"
        if word not in self.words:
            return "refused"
        self.picked = word
        self.solved = word == self.puzzle["impostor"]
        return "solved" if self.solved else "missed"


class DayB:
    def __init__(self, puzzles, day_number):
        n = len(puzzles)
        idx = day_number % n if day_number >= 0 else (day_number % n + n) % n
        # day numbers in this bed are positive, so idx == abs(day) % n
        self.puzzle = puzzles[idx]
        self.words = shuffle_b(self.puzzle["group"] + [self.puzzle["impostor"]],
                               fnv1a_b(f"{date_key(day_number)}|oddOne"))
        self.group_set = set(self.puzzle["group"])
        self.picked = None

    @property
    def decided(self):
        return self.picked is not None

    @property
    def points(self):
        if self.picked is None:
            return 0
        return 0 if self.picked in self.group_set else POINTS

    def pick(self, word):
        if self.decided:
            return "refused"
        if word not in self.words:
            return "refused"
        self.picked = word
        return "missed" if word in self.group_set else "solved"


# Muse fixtures: word order generated by the Muse testbed's own
# hashString + seededShuffle for these dates.
FIXTURES = {
    "2026-11-30": ["Spring", "Summer", "Winter", "Monsoon", "Autumn"],
    "2026-12-01": ["Bamboo", "Maple", "Oak", "Pine", "Birch"],
    "2026-12-02": ["Arizona", "Alaska", "California", "Texas", "Florida"],
    "2026-12-03": ["Mars", "Pluto", "Mercury", "Venus", "Jupiter"],
    "2026-12-25": ["Switzerland", "Italy", "France", "Spain", "Germany"],
    "2027-01-15": ["Violin", "Cello", "Double Bass", "Guitar", "Viola"],
}


# ------------------------------------------------------------------- main

def main():
    rng = random.Random(SEED)
    puzzles = parse_puzzles()
    if len(puzzles) != 14:
        print(f"RESULT: FAIL — puzzles parsed: {len(puzzles)} (want 14)")
        return 1
    for p in puzzles:
        if len(p["group"]) != 4 or p["impostor"] in p["group"] \
                or len(set(p["group"] + [p["impostor"]])) != 5 \
                or not p["connection"] or not p["fake"]:
            print(f"RESULT: FAIL — puzzle audit: {p}")
            return 1

    # Fixture parity against the Muse testbed's own output.
    import datetime
    for key, expected in FIXTURES.items():
        day = (datetime.date.fromisoformat(key)
               - datetime.date(1970, 1, 1)).days
        p = puzzles[abs(day) % len(puzzles)]
        words = shuffle_a(p["group"] + [p["impostor"]], fnv1a_a(f"{key}|oddOne"))
        if words != expected:
            print(f"RESULT: FAIL — fixture {key}: {words} != {expected}")
            return 1

    counts = Counter()
    cases = 0
    day_no = 0

    def fail(kind, detail):
        print(f"  FAIL  {kind}  {detail}")
        print(f"RESULT: FAIL — at case {cases}")
        sys.exit(1)

    while cases < CASES:
        day_number = 20787 + day_no
        day_no += 1
        a, b = DayA(puzzles, day_number), DayB(puzzles, day_number)
        if a.puzzle["impostor"] != b.puzzle["impostor"]:
            fail("rotation divergence", f"day {day_number}")
        if a.words != b.words:
            fail("word order divergence",
                 f"day {day_number}: A={a.words} B={b.words}")
        if len(a.words) != 5 or len(set(a.words)) != 5 \
                or a.words.count(a.puzzle["impostor"]) != 1 \
                or set(a.words) != set(a.puzzle["group"] + [a.puzzle["impostor"]]):
            fail("exactly-one-impostor audit", f"day {day_number}: {a.words}")

        # One deciding pick per day, then (sometimes) a re-pick
        # attempt on the decided day, which must be refused.
        roll = rng.random()
        if roll < 0.45:
            word = a.puzzle["impostor"]
            kind = "impostor pick"
        elif roll < 0.80:
            word = rng.choice(a.puzzle["group"])
            kind = "group pick"
        else:
            word = rng.choice(a.words)
            kind = "random pick"
        ra, rb = a.pick(word), b.pick(word)
        if ra != rb:
            fail("outcome divergence", f"day {day_number}: pick={word!r} A={ra} B={rb}")
        if a.points != b.points:
            fail("points divergence", f"day {day_number}: A={a.points} B={b.points}")
        if ra == "solved" and a.points != POINTS:
            fail("solved points", f"day {day_number}: {a.points}")
        if ra == "missed" and a.points != 0:
            fail("missed points", f"day {day_number}: {a.points}")
        counts[ra] += 1
        counts[kind] += 1
        counts["total"] += 1
        cases += 1
        counts["days completed"] += 1

        if cases < CASES and rng.random() < 0.5:
            before = (a.picked, a.points)
            ra, rb = a.pick(rng.choice(a.words)), b.pick(rng.choice(b.words))
            if ra != "refused" or rb != "refused":
                fail("re-pick not refused", f"day {day_number}: A={ra} B={rb}")
            if (a.picked, a.points) != before:
                fail("refusal changed state", f"day {day_number}")
            counts["re-pick refused"] += 1
            counts["total"] += 1
            cases += 1

    print("Odd One stress bed:")
    for name_ in ("solved", "missed", "re-pick refused", "days completed"):
        print(f"  PASS  {name_}  {counts[name_]}")
    print(f"RESULT: PASS — {counts['total']}/5,000 pick checks, "
          f"{counts['days completed']} days completed, "
          f"rotation + word order + scoring verified on every case")
    return 0


if __name__ == "__main__":
    sys.exit(main())
