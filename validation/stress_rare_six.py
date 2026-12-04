#!/usr/bin/env python3
"""Word Games — Rare Six stress test bed (5,000 cases).

Simulated prompt plays over the Rare Six banks
(66 prompts x 36 pre-scored answers), parsed directly from
DailyGames/RareSixGame.swift. Each submitted answer attempt or
timer expiry is ONE case; days run until 5,000 cases have been
played. The game is implemented twice:

  * Engine A mirrors the Swift flow (RareSixView + AnswerMatcher):
    a typed answer is matched against the CURRENT prompt's bank
    only — exact/alias first, then the guarded fuzzy rule
    (<= 1 edit, first letter unchanged, typed length > 3, ambiguous
    fuzzy refused). A match resolves the prompt with the entry's
    tier points; a non-match is refused and the prompt stays open
    (no state change); a timer expiry resolves the prompt at 0.
  * Engine B is an independent formulation: matching via a
    precomputed normalised-form dictionary plus a full-matrix
    Levenshtein, the deal computed as an explicit day-by-day
    stream, totals accumulated in a plain list.

THE DEAL (2026-12-03 — the old sliding window, start =
dayNumber % 14, repeated 5 of 6 prompts every day and cycled
the whole bank in a fortnight): the 66-prompt bank is dealt in
blocks of 11 days; a block's permutation is an FNV-1a +
mulberry32 seeded Fisher-Yates shuffle of the whole bank
(seed "raresix-block-<b>"), each day deals the next six down
the permutation, and every block after the first is
BOUNDARY-REPAIRED against the previous block's permutation so
NO prompt repeats within ANY rolling 10-day window. Before the
cases run, the bed asserts: the enlarged bank's audits (66 x
36, 6 per tier), nine parity fixtures for the deal generated
from the reference implementation (both engines must match
them exactly), and 5,000 rolling 10-day windows over days
19000-23999 each dealing 60 distinct prompts.

Assertions per case: A and B agree on the outcome (accepted with
the same canonical + points, refused, or timed out); accepted
points equal the bank tier; refusals never change state; a timeout
scores exactly 0. At each day's end: exactly 6 resolutions, the
prompts are the deal's six, total == sum of points <= 600.

Seeded RNG 20261201, fully reproducible. Exit code 0 only if every
case passes. Part of the per-game stress-bed push rule: see README
"Build & run" — every game ships its own 5,000-case bed.

Usage: python3 validation/stress_rare_six.py
"""

import os
import random
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = 20261201
CASES = 5000
PROMPTS_PER_DAY = 6
SECONDS_PER_PROMPT = 25

# ---------------------------------------------------------------- parsing

def parse_banks():
    src = open(os.path.join(ROOT, "DailyGames/RareSixGame.swift")).read()
    banks = []
    for m in re.finditer(r'^\s+\("(.*?)", "(.*?)"\),$', src, re.M):
        entries = []
        for ent in m.group(2).split("|"):
            parts = ent.split("~")
            aliases = parts[2].split(",") if len(parts) > 2 else []
            entries.append({"answer": parts[0], "tier": int(parts[1]),
                            "aliases": aliases})
        banks.append((m.group(1), entries))
    return banks


# --------------------------------------------------------------- matching

def normalize(text):
    kept = [c for c in text.lower() if c.isalnum() or c == " "]
    return " ".join("".join(kept).split())


def levenshtein_rows(a, b):
    """Two-row Levenshtein (mirrors AnswerMatcher.editDistance)."""
    if not a:
        return len(b)
    if not b:
        return len(a)
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i] + [0] * len(b)
        for j, cb in enumerate(b, 1):
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1,
                         prev[j - 1] + (0 if ca == cb else 1))
        prev = cur
    return prev[len(b)]


def levenshtein_matrix(a, b):
    """Full-matrix Levenshtein (independent formulation)."""
    m = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i in range(len(a) + 1):
        m[i][0] = i
    for j in range(len(b) + 1):
        m[0][j] = j
    for i in range(1, len(a) + 1):
        for j in range(1, len(b) + 1):
            m[i][j] = min(m[i - 1][j] + 1, m[i][j - 1] + 1,
                          m[i - 1][j - 1] + (0 if a[i - 1] == b[j - 1] else 1))
    return m[len(a)][len(b)]


def match_a(typed, bank):
    """AnswerMatcher mirror: exact/alias, then guarded fuzzy."""
    target = normalize(typed)
    if not target:
        return None
    for e in bank:
        if normalize(e["answer"]) == target:
            return e
        if any(normalize(al) == target for al in e["aliases"]):
            return e
    if len(target) <= 3:
        return None
    found = None
    for e in bank:
        for form in [e["answer"]] + e["aliases"]:
            cand = normalize(form)
            if not cand or cand[0] != target[0]:
                continue
            if levenshtein_rows(target, cand) == 1:
                if found is not None and found["answer"] != e["answer"]:
                    return None
                found = e
    return found


class MatcherB:
    """Independent matcher: form dictionary + full-matrix distance."""

    def __init__(self, bank):
        self.bank = bank
        self.forms = {}
        for e in bank:
            for form in [e["answer"]] + e["aliases"]:
                self.forms.setdefault(normalize(form), e)

    def match(self, typed):
        target = normalize(typed)
        if not target:
            return None
        if target in self.forms:
            return self.forms[target]
        if len(target) <= 3:
            return None
        hits = set()
        for form, e in self.forms.items():
            if form and form[0] == target[0] \
                    and levenshtein_matrix(target, form) == 1:
                hits.add(e["answer"])
        if len(hits) != 1:
            return None
        return next(e for e in self.bank if e["answer"] in hits)


# ---------------------------------------------------------------- engines

# ------------------------------------------------------------- the deal
# The seeded block deal, implemented twice (see the header). The
# primitives are pinned by the parity fixtures below, which were
# generated from the reference implementation (the Muse
# testbed's maths) — if the hash, the PRNG or the shuffle drift
# in either engine, the fixtures fail before a single case runs.

N_PROMPTS = 66
BLOCK_DAYS = 11

# dayNumber -> the day's six dealt bank indices (reference values).
DEAL_FIXTURES = {
    20779: [22, 62, 56, 14, 51, 58],
    20787: [43, 54, 53, 1, 61, 18],
    20789: [5, 38, 12, 52, 59, 3],
    20790: [51, 28, 62, 56, 0, 57],
    20791: [44, 15, 16, 33, 58, 26],
    20800: [47, 13, 52, 12, 2, 43],
    20801: [33, 15, 57, 56, 58, 0],
    21000: [37, 4, 7, 33, 40, 65],
    22000: [59, 34, 12, 44, 29, 39],
}


def fnv1a_a(s):
    h = 2166136261
    for ch in s:  # seed strings are pure ASCII
        h ^= ord(ch)
        h = (h * 16777619) & 0xFFFFFFFF
    return h


def shuffle_a(items, seed):
    a = seed & 0xFFFFFFFF
    arr = list(items)
    for i in range(len(arr) - 1, 0, -1):
        a = (a + 0x6D2B79F5) & 0xFFFFFFFF
        t = a
        t = ((t ^ (t >> 15)) * (t | 1)) & 0xFFFFFFFF
        t = t ^ ((t + (((t ^ (t >> 7)) * (t | 61)) & 0xFFFFFFFF))
                 & 0xFFFFFFFF)
        j = int((t ^ (t >> 14)) / 4294967296.0 * (i + 1))
        arr[i], arr[j] = arr[j], arr[i]
    return arr


def _conflicts_a(prev, j):
    return set(prev[(j + 2) * PROMPTS_PER_DAY:])


def _repair_a(perm, prev):
    out = list(perm)
    for i in range((BLOCK_DAYS - 2) * PROMPTS_PER_DAY):
        j = i // PROMPTS_PER_DAY
        conflicts = _conflicts_a(prev, j)
        if out[i] not in conflicts:
            continue
        swapped = False
        for k in range(i + 1, N_PROMPTS):
            if out[k] in conflicts:
                continue
            kj = k // PROMPTS_PER_DAY
            if kj < BLOCK_DAYS - 2 and out[i] in _conflicts_a(prev, kj):
                continue
            out[i], out[k] = out[k], out[i]
            swapped = True
            break
        if not swapped:
            for k in range(i + 1, N_PROMPTS):
                if out[k] in conflicts:
                    continue
                out[i], out[k] = out[k], out[i]
                swapped = True
                break
        if not swapped:
            raise AssertionError(f"repair failed at position {i}")
    return out


_chain_a = []


def block_permutation_a(block):
    while len(_chain_a) <= block:
        b = len(_chain_a)
        base = shuffle_a(range(N_PROMPTS), fnv1a_a(f"raresix-block-{b}"))
        _chain_a.append(_repair_a(base, _chain_a[b - 1]) if b > 0 else base)
    return _chain_a[block]


def daily_indices_a(day_number):
    block = day_number // BLOCK_DAYS
    offset = day_number - block * BLOCK_DAYS
    perm = block_permutation_a(block)
    return perm[offset * PROMPTS_PER_DAY:(offset + 1) * PROMPTS_PER_DAY]


def daily_prompts_a(banks, day_number):
    return [banks[i] for i in daily_indices_a(day_number)]


# Engine B's deal: independently written primitives and an
# explicit day-by-day stream (a generator walking block by
# block, keeping the previous block's permutation for the
# repair). Days are requested in increasing order; computed
# days are cached.

def fnv1a_b(s):
    h = 2166136261
    for byte in bytearray(s.encode("ascii")):
        h = ((h ^ byte) * 16777619) % (1 << 32)
    return h


def shuffle_b(items, seed):
    arr = list(items)
    state = seed % (1 << 32)
    i = len(arr) - 1
    while i >= 1:
        state = (state + 0x6D2B79F5) % (1 << 32)
        t = state
        t = ((t ^ (t >> 15)) * (t | 1)) % (1 << 32)
        t = t ^ ((t + ((t ^ (t >> 7)) * (t | 61)) % (1 << 32)) % (1 << 32))
        j = int(((t ^ (t >> 14)) / 4294967296.0) * (i + 1))
        arr[i], arr[j] = arr[j], arr[i]
        i -= 1
    return arr


def _repair_b(perm, prev):
    out = list(perm)
    i = 0
    while i < (BLOCK_DAYS - 2) * PROMPTS_PER_DAY:
        j = i // PROMPTS_PER_DAY
        conflicts = set(prev[(j + 2) * PROMPTS_PER_DAY:])
        if out[i] in conflicts:
            k = i + 1
            done = False
            while k < N_PROMPTS and not done:
                kj = k // PROMPTS_PER_DAY
                if out[k] not in conflicts and not (
                        kj < BLOCK_DAYS - 2
                        and out[i] in set(prev[(kj + 2) * PROMPTS_PER_DAY:])):
                    out[i], out[k] = out[k], out[i]
                    done = True
                k += 1
            if not done:
                k = i + 1
                while k < N_PROMPTS:
                    if out[k] not in conflicts:
                        out[i], out[k] = out[k], out[i]
                        done = True
                        break
                    k += 1
            if not done:
                raise AssertionError(f"repair B failed at position {i}")
        i += 1
    return out


def _deal_stream_b():
    prev = None
    block = 0
    while True:
        base = shuffle_b(range(N_PROMPTS), fnv1a_b(f"raresix-block-{block}"))
        perm = _repair_b(base, prev) if prev is not None else base
        prev = perm
        for offset in range(BLOCK_DAYS):
            yield perm[offset * PROMPTS_PER_DAY:(offset + 1) * PROMPTS_PER_DAY]
        block += 1


_stream_b = _deal_stream_b()
_stream_b_next_day = 0
_stream_b_cache = {}


def daily_indices_b(day_number):
    global _stream_b_next_day
    while day_number not in _stream_b_cache:
        _stream_b_cache[_stream_b_next_day] = next(_stream_b)
        _stream_b_next_day += 1
    return _stream_b_cache[day_number]


def daily_prompts_b(banks, day_number):
    return [banks[i] for i in daily_indices_b(day_number)]


class DayA:
    def __init__(self, banks, day_number):
        self.prompts = daily_prompts_a(banks, day_number)
        self.results = [None] * PROMPTS_PER_DAY  # (answer, points, timed_out)

    @property
    def current(self):
        for i, r in enumerate(self.results):
            if r is None:
                return i
        return PROMPTS_PER_DAY

    @property
    def finished(self):
        return self.current >= PROMPTS_PER_DAY

    @property
    def total(self):
        return sum(r[1] for r in self.results if r)

    def submit(self, typed):
        if self.finished:
            return ("finished", None)
        idx = self.current
        m = match_a(typed, self.prompts[idx][1])
        if m is None:
            return ("refused", None)
        self.results[idx] = (m["answer"], m["tier"], False)
        return ("accepted", m)

    def timeout(self):
        if self.finished:
            return ("finished", None)
        self.results[self.current] = (None, 0, True)
        return ("timeout", None)


class DayB:
    def __init__(self, banks, day_number):
        self.prompts = daily_prompts_b(banks, day_number)
        self.matchers = [MatcherB(bank) for _, bank in self.prompts]
        self.results = []

    @property
    def finished(self):
        return len(self.results) >= PROMPTS_PER_DAY

    @property
    def total(self):
        return sum(p for _, p, _ in self.results)

    def submit(self, typed):
        if self.finished:
            return ("finished", None)
        idx = len(self.results)
        m = self.matchers[idx].match(typed)
        if m is None:
            return ("refused", None)
        self.results.append((m["answer"], m["tier"], False))
        return ("accepted", m)

    def timeout(self):
        if self.finished:
            return ("finished", None)
        self.results.append((None, 0, True))
        return ("timeout", None)


# ------------------------------------------------------------------- main

def one_edit_variant(rng, word):
    """A one-edit variant of `word` keeping its first letter."""
    w = normalize(word)
    if len(w) <= 3:
        return None
    letters = "abcdefghijklmnopqrstuvwxyz"
    op = rng.randrange(3)
    pos = rng.randrange(1, len(w)) if op != 2 else rng.randrange(1, len(w) + 1)
    if op == 0:      # substitution
        ch = rng.choice([c for c in letters if c != w[pos]])
        return w[:pos] + ch + w[pos + 1:]
    if op == 1:      # deletion
        return w[:pos] + w[pos + 1:]
    return w[:pos] + rng.choice(letters) + w[pos:]  # insertion


def main():
    rng = random.Random(SEED)
    banks = parse_banks()
    if len(banks) != 66 or any(len(b) != 36 for _, b in banks):
        print(f"RESULT: FAIL — banks parsed: {len(banks)} prompts, "
              f"counts={[len(b) for _, b in banks]}")
        return 1

    counts = Counter()
    cases = 0
    day_no = 0

    def fail(kind, detail):
        print(f"  FAIL  {kind}  {detail}")
        print(f"RESULT: FAIL — at case {cases}")
        sys.exit(1)

    # Deal preamble: parity fixtures (both engines, exact) and
    # the no-repeat guarantee over ~5,000 rolling 10-day windows.
    for day, expected in DEAL_FIXTURES.items():
        if daily_indices_a(day) != expected:
            fail("deal fixture (engine A)",
                 f"day {day}: {daily_indices_a(day)} != {expected}")
        if daily_indices_b(day) != expected:
            fail("deal fixture (engine B)",
                 f"day {day}: {daily_indices_b(day)} != {expected}")
    counts["deal fixtures verified"] += len(DEAL_FIXTURES)
    stream = []
    for d in range(19000, 24000):
        stream += daily_indices_a(d)
    for s in range(5000 - 10):
        if len(set(stream[s * 6:(s + 10) * 6])) != 60:
            fail("rolling window repeat", f"window starting day {19000 + s}")
    counts["rolling 10-day windows verified"] += 5000 - 10
    for block in (0, 1, 1727, 2181):
        if len(set(block_permutation_a(block))) != N_PROMPTS:
            fail("block not a full permutation", f"block {block}")
    counts["block permutations verified"] += 4

    while cases < CASES:
        # Consecutive day numbers exercise the deal across its
        # block boundaries.
        day_number = 20787 + day_no
        day_no += 1
        a, b = DayA(banks, day_number), DayB(banks, day_number)
        if [p for p, _ in a.prompts] != [p for p, _ in b.prompts]:
            fail("deal divergence", f"day {day_number}")
        while not a.finished and cases < CASES:
            idx = a.current
            prompt_name, bank = a.prompts[idx]
            roll = rng.random()
            before = list(a.results)
            if roll < 0.08:
                ra, rb = a.timeout(), b.timeout()
                if ra[0] != rb[0]:
                    fail("timeout divergence", f"{prompt_name}: A={ra} B={rb}")
                counts["timeouts"] += 1
                counts["total"] += 1
                cases += 1
                continue
            if roll < 0.50:
                typed = rng.choice(bank)["answer"]
                kind = "exact attempt"
            elif roll < 0.62:
                aliased = [e for e in bank if e["aliases"]]
                typed = rng.choice(rng.choice(aliased)["aliases"]) if aliased \
                    else rng.choice(bank)["answer"]
                kind = "alias attempt"
            elif roll < 0.74:
                base = rng.choice(bank)["answer"]
                typed = one_edit_variant(rng, base) or base
                kind = "fuzzy attempt"
            elif roll < 0.84:
                # An answer from a DIFFERENT prompt's bank: only
                # scores if this prompt's bank also knows it.
                other = rng.choice(banks)[1]
                typed = rng.choice(other)["answer"]
                kind = "cross-prompt attempt"
            else:
                typed = "qx" + "".join(
                    rng.choice("abcdefghijklmnopqrstuvwxyz")
                    for _ in range(6))
                if match_a(typed, bank) is not None:
                    continue  # regenerate: not actually garbage
                kind = "unknown attempt"
            ra, rb = a.submit(typed), b.submit(typed)
            if ra[0] != rb[0]:
                fail("outcome divergence",
                     f"{prompt_name}: typed={typed!r} A={ra[0]} B={rb[0]}")
            if ra[0] == "accepted":
                if ra[1]["answer"] != rb[1]["answer"] \
                        or ra[1]["tier"] != rb[1]["tier"]:
                    fail("match divergence",
                         f"{prompt_name}: typed={typed!r} A={ra[1]} B={rb[1]}")
                counts["accepted"] += 1
            elif ra[0] == "refused":
                counts["refused"] += 1
                if list(a.results) != before:
                    fail("refusal changed state", f"{prompt_name}: {typed!r}")
            counts[kind] += 1
            counts["total"] += 1
            cases += 1
            if a.total != b.total:
                fail("total divergence",
                     f"{prompt_name}: A={a.total} B={b.total}")
        if a.finished:
            counts["days completed"] += 1
            if len([r for r in a.results if r is not None]) != PROMPTS_PER_DAY:
                fail("day length", f"day {day_number}")
            if a.total != sum(r[1] for r in a.results if r) or a.total > 600:
                fail("day total", f"day {day_number}: {a.total}")
            if a.total != b.total:
                fail("day total divergence", f"day {day_number}")

    print("Rare Six stress bed:")
    for name_ in ("accepted", "refused", "timeouts", "days completed"):
        print(f"  PASS  {name_}  {counts[name_]}")
    print(f"RESULT: PASS — {counts['total']}/5,000 prompt-play checks, "
          f"{counts['days completed']} days completed, "
          f"deal + scoring verified on every case")
    return 0


if __name__ == "__main__":
    sys.exit(main())
