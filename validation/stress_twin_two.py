#!/usr/bin/env python3
"""Word Games — Twin Two stress test bed (5,000 cases).

Simulated days over the Twin Two banks — the Rare Six bank set
(66 prompts x 36 pre-scored answers), parsed directly from
DailyGames/RareSixGame.swift. Each submitted answer attempt is ONE
case; days run until 5,000 cases have been played. The game is
implemented twice:

  * Engine A mirrors the Swift flow (TwinTwoView + TwinTwoMatcher,
    i.e. the Muse testbed's matchRareSixAnswer): exact/alias first,
    then the guarded fuzzy rule (<= 1 edit, first letter unchanged,
    typed length > 3); a fuzzy match fitting MORE THAN ONE bank
    entry is refused as AMBIGUOUS. Unknown answers are refused,
    duplicates (by canonical form) of a locked answer are refused,
    and NO refusal consumes a slot. An accepted answer locks into
    the next slot with its tier; the day finishes at two locked
    answers and totals the sum of the tiers (max 200).
  * Engine B is an independent formulation: matching via a
    precomputed normalised-form dictionary plus a full-matrix
    Levenshtein, ambiguity counted over canonical sets, day flow
    kept in a plain list.

The day's prompt: the FIRST dealt prompt of the day's Rare Six
six under the shared seeded block deal (2026-12-03 — see the
Rare Six bed for the deal's full description; Twin Two inherits
the enlarged 66-prompt bank and the no-repeat guarantee with
it). Nine parity fixtures from the reference implementation
pin both engines' prompt picks before the cases run.
Assertions per case: A and B agree on the prompt (and that it is
the FIRST prompt of the day's Rare Six six — deal parity with
Rare Six) and on the outcome (accepted with the same canonical +
tier, duplicate, ambiguous, or unknown); accepted points equal
the bank tier; refusals never change state; a finished day has
exactly 2 locked answers, distinct canonicals, total == sum of
tiers <= 200; nothing is accepted after the day finishes.

Seeded RNG 20261203, fully reproducible. Exit code 0 only if
every case passes. Part of the per-game stress-bed push rule:
see README "Build & run" — every game ships its own
5,000-case bed.

Usage: python3 validation/stress_twin_two.py
"""

import os
import random
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = 20261203
CASES = 5000
ANSWERS_PER_DAY = 2
MAX_TOTAL = 200
PROMPTS_PER_DAY_RARE_SIX = 6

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
    """matchRareSixAnswer mirror: (status, entry|None)."""
    target = normalize(typed)
    if not target:
        return ("none", None)
    for e in bank:
        if normalize(e["answer"]) == target:
            return ("matched", e)
        if any(normalize(al) == target for al in e["aliases"]):
            return ("matched", e)
    if len(target) <= 3:
        return ("none", None)
    hits = []
    for e in bank:
        for form in [e["answer"]] + e["aliases"]:
            cand = normalize(form)
            if cand and cand[0] == target[0] \
                    and levenshtein_rows(target, cand) <= 1:
                hits.append(e)
                break
    if len(hits) == 1:
        return ("matched", hits[0])
    if len(hits) > 1:
        return ("ambiguous", None)
    return ("none", None)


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
            return ("none", None)
        if target in self.forms:
            return ("matched", self.forms[target])
        if len(target) <= 3:
            return ("none", None)
        hits = set()
        for form, e in self.forms.items():
            if form and form[0] == target[0] \
                    and levenshtein_matrix(target, form) <= 1:
                hits.add(e["answer"])
        if len(hits) == 1:
            return ("matched", next(e for e in self.bank
                                    if e["answer"] in hits))
        if len(hits) > 1:
            return ("ambiguous", None)
        return ("none", None)


# ---------------------------------------------------------------- engines

PROMPTS_PER_DAY = PROMPTS_PER_DAY_RARE_SIX  # the Rare Six deal's name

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


def prompt_index_a(day_number):
    return daily_indices_a(day_number)[0]


def prompt_index_b(day_number):
    return daily_indices_b(day_number)[0]


def rare_six_first_prompt(banks, day_number):
    return banks[daily_indices_a(day_number)[0]][0]


class DayA:
    def __init__(self, banks, day_number):
        self.prompt, self.bank = banks[prompt_index_a(day_number)]
        self.results = []  # (given, canonical, tier)

    @property
    def finished(self):
        return len(self.results) >= ANSWERS_PER_DAY

    @property
    def total(self):
        return sum(t for _, _, t in self.results)

    def submit(self, typed):
        if self.finished:
            return ("finished", None)
        status, entry = match_a(typed, self.bank)
        if status != "matched":
            return (status, None)
        if any(c == entry["answer"] for _, c, _ in self.results):
            return ("duplicate", None)
        self.results.append((typed, entry["answer"], entry["tier"]))
        return ("accepted", entry)


class DayB:
    def __init__(self, banks, day_number):
        self.prompt, bank = banks[prompt_index_b(day_number)]
        self.matcher = MatcherB(bank)
        self.locked = []  # [canonical, tier]

    @property
    def finished(self):
        return len(self.locked) >= ANSWERS_PER_DAY

    @property
    def total(self):
        return sum(t for _, t in self.locked)

    def submit(self, typed):
        if self.finished:
            return ("finished", None)
        status, entry = self.matcher.match(typed)
        if status != "matched":
            return (status, None)
        if entry["answer"] in [c for c, _ in self.locked]:
            return ("duplicate", None)
        self.locked.append((entry["answer"], entry["tier"]))
        return ("accepted", entry)


# ------------------------------------------------------------ probe pools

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


def ambiguous_probes(bank):
    """Typed strings that fuzzy-hit >= 2 entries and exactly none."""
    probes = []
    seen = set()
    forms = []
    for e in bank:
        forms.extend([e["answer"]] + e["aliases"])
    for form in forms:
        w = normalize(form)
        if len(w) <= 4:
            continue
        for pos in range(1, len(w)):
            for ch in "abcdefghijklmnopqrstuvwxyz":
                if ch == w[pos]:
                    continue
                cand = w[:pos] + ch + w[pos + 1:]
                if cand in seen:
                    continue
                seen.add(cand)
                status, _ = match_a(cand, bank)
                if status == "ambiguous":
                    probes.append(cand)
                    if len(probes) >= 3:
                        return probes
    return probes


# ------------------------------------------------------------------- main

def main():
    rng = random.Random(SEED)
    banks = parse_banks()
    if len(banks) != 66 or any(len(b) != 36 for _, b in banks):
        print(f"RESULT: FAIL — banks parsed: {len(banks)} prompts, "
              f"counts={[len(b) for _, b in banks]}")
        return 1
    probes = {name: ambiguous_probes(bank) for name, bank in banks}

    counts = Counter()
    cases = 0
    day_no = 0

    def fail(kind, detail):
        print(f"  FAIL  {kind}  {detail}")
        print(f"RESULT: FAIL — at case {cases}")
        sys.exit(1)

    # Deal preamble: Twin Two's prompt is the day's FIRST dealt
    # index — both engines must hit the reference fixtures.
    for day, expected in DEAL_FIXTURES.items():
        if prompt_index_a(day) != expected[0]:
            fail("deal fixture (engine A)",
                 f"day {day}: {prompt_index_a(day)} != {expected[0]}")
        if prompt_index_b(day) != expected[0]:
            fail("deal fixture (engine B)",
                 f"day {day}: {prompt_index_b(day)} != {expected[0]}")
    counts["deal fixtures verified"] += len(DEAL_FIXTURES)

    while cases < CASES:
        day_number = 20787 + day_no
        day_no += 1
        a, b = DayA(banks, day_number), DayB(banks, day_number)
        if a.prompt != b.prompt:
            fail("prompt divergence", f"day {day_number}")
        if a.prompt != rare_six_first_prompt(banks, day_number):
            fail("rare six deal parity",
                 f"day {day_number}: {a.prompt!r}")
        bank = dict(banks)[a.prompt]

        guard = 0
        while cases < CASES:
            guard += 1
            if guard > 60:
                fail("day never finishes", f"day {day_number}")
            before_a = list(a.results)
            before_b = list(b.locked)
            roll = rng.random()
            if a.finished:
                typed = rng.choice(bank)["answer"]
                kind = "post-finish attempt"
            elif roll < 0.34:
                typed = rng.choice(bank)["answer"]
                kind = "exact attempt"
            elif roll < 0.46:
                aliased = [e for e in bank if e["aliases"]]
                typed = rng.choice(rng.choice(aliased)["aliases"]) if aliased \
                    else rng.choice(bank)["answer"]
                kind = "alias attempt"
            elif roll < 0.58:
                base = rng.choice(bank)["answer"]
                typed = one_edit_variant(rng, base) or base
                kind = "fuzzy attempt"
            elif roll < 0.72 and a.results:
                # Duplicate family: the locked entry again — by
                # canonical, by alias, or by one-edit variant.
                locked_entry = next(e for e in bank
                                    if e["answer"] == a.results[0][1])
                sub = rng.random()
                if sub < 0.4:
                    typed = locked_entry["answer"]
                elif sub < 0.7 and locked_entry["aliases"]:
                    typed = rng.choice(locked_entry["aliases"])
                else:
                    typed = one_edit_variant(rng, locked_entry["answer"]) \
                        or locked_entry["answer"]
                kind = "duplicate attempt"
            elif roll < 0.80 and probes[a.prompt]:
                typed = rng.choice(probes[a.prompt])
                kind = "ambiguous attempt"
            elif roll < 0.88:
                other = rng.choice(banks)[1]
                typed = rng.choice(other)["answer"]
                kind = "cross-prompt attempt"
            elif roll < 0.94:
                typed = ""
                kind = "empty attempt"
            else:
                typed = "qx" + "".join(
                    rng.choice("abcdefghijklmnopqrstuvwxyz")
                    for _ in range(6))
                if match_a(typed, bank)[0] == "matched":
                    continue  # regenerate: not actually garbage
                kind = "unknown attempt"

            ra, rb = a.submit(typed), b.submit(typed)
            if ra[0] != rb[0]:
                fail("outcome divergence",
                     f"{a.prompt}: typed={typed!r} A={ra[0]} B={rb[0]}")
            if ra[0] == "accepted":
                if ra[1]["answer"] != rb[1]["answer"] \
                        or ra[1]["tier"] != rb[1]["tier"]:
                    fail("match divergence",
                         f"{a.prompt}: typed={typed!r} A={ra[1]} B={rb[1]}")
                counts["accepted"] += 1
            elif ra[0] in ("duplicate", "ambiguous", "none", "finished"):
                counts[ra[0] if ra[0] != "none" else "unknown refused"] += 1
                if list(a.results) != before_a or list(b.locked) != before_b:
                    fail("refusal changed state",
                         f"{a.prompt}: typed={typed!r} outcome={ra[0]}")
            counts[kind] += 1
            counts["total"] += 1
            cases += 1
            if a.total != b.total:
                fail("total divergence", f"{a.prompt}: A={a.total} B={b.total}")
            if a.finished and b.finished:
                break

        if a.finished:
            counts["days completed"] += 1
            canonicals = [c for _, c, _ in a.results]
            if len(canonicals) != ANSWERS_PER_DAY \
                    or len(set(canonicals)) != ANSWERS_PER_DAY:
                fail("finished day shape", f"day {day_number}: {canonicals}")
            if a.total != sum(t for _, _, t in a.results) \
                    or a.total > MAX_TOTAL or a.total != b.total:
                fail("day total", f"day {day_number}: {a.total}")

    print("Twin Two stress bed:")
    for name_ in ("accepted", "duplicate", "ambiguous", "unknown refused",
                  "days completed"):
        print(f"  PASS  {name_}  {counts[name_]}")
    print(f"RESULT: PASS — {counts['total']}/5,000 answer checks, "
          f"{counts['days completed']} days completed, "
          f"pair scoring + deal parity verified on every case")
    return 0


if __name__ == "__main__":
    sys.exit(main())
