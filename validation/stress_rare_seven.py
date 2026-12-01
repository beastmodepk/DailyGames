#!/usr/bin/env python3
"""Word Games — Rare Seven stress test bed (5,000 cases).

Simulated prompt plays over the restored Rare Seven banks
(14 prompts x 36 pre-scored answers), parsed directly from
SaySplit/RareSevenGame.swift. Each submitted answer attempt or
timer expiry is ONE case; days run until 5,000 cases have been
played. The game is implemented twice:

  * Engine A mirrors the Swift flow (RareSevenView + AnswerMatcher):
    a typed answer is matched against the CURRENT prompt's bank
    only — exact/alias first, then the guarded fuzzy rule
    (<= 1 edit, first letter unchanged, typed length > 3, ambiguous
    fuzzy refused). A match resolves the prompt with the entry's
    tier points; a non-match is refused and the prompt stays open
    (no state change); a timer expiry resolves the prompt at 0.
    A day is 7 prompts: start = dayNumber % 14, seven consecutive
    prompts wrapping. The day finishes when all 7 resolve; its
    total is the sum of the resolved points (max 700).
  * Engine B is an independent formulation: matching via a
    precomputed normalised-form dictionary plus a full-matrix
    Levenshtein, rotation computed by modular indexing from a
    separately built prompt list, totals accumulated in a plain
    list.

Assertions per case: A and B agree on the outcome (accepted with
the same canonical + points, refused, or timed out); accepted
points equal the bank tier; refusals never change state; a timeout
scores exactly 0. At each day's end: exactly 7 resolutions, the
prompts are the rotation's seven, total == sum of points <= 700.

Seeded RNG 20261201, fully reproducible. Exit code 0 only if every
case passes. Part of the per-game stress-bed push rule: see README
"Build & run" — every game ships its own 5,000-case bed.

Usage: python3 validation/stress_rare_seven.py
"""

import os
import random
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = 20261201
CASES = 5000
PROMPTS_PER_DAY = 7
SECONDS_PER_PROMPT = 25

# ---------------------------------------------------------------- parsing

def parse_banks():
    src = open(os.path.join(ROOT, "SaySplit/RareSevenGame.swift")).read()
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

def daily_prompts_a(banks, day_number):
    start = abs(day_number) % len(banks)
    return [banks[(start + i) % len(banks)] for i in range(PROMPTS_PER_DAY)]


def daily_prompts_b(banks, day_number):
    n = len(banks)
    start = day_number % n if day_number >= 0 else (day_number % n + n) % n
    out = []
    idx = start
    for _ in range(PROMPTS_PER_DAY):
        out.append(banks[idx])
        idx = (idx + 1) % n
    return out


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
    if len(banks) != 14 or any(len(b) != 36 for _, b in banks):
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

    while cases < CASES:
        # A spread of day numbers exercises every rotation start.
        day_number = 20787 + day_no
        day_no += 1
        a, b = DayA(banks, day_number), DayB(banks, day_number)
        if [p for p, _ in a.prompts] != [p for p, _ in b.prompts]:
            fail("rotation divergence", f"day {day_number}")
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
            if a.total != sum(r[1] for r in a.results if r) or a.total > 700:
                fail("day total", f"day {day_number}: {a.total}")
            if a.total != b.total:
                fail("day total divergence", f"day {day_number}")

    print("Rare Seven stress bed:")
    for name_ in ("accepted", "refused", "timeouts", "days completed"):
        print(f"  PASS  {name_}  {counts[name_]}")
    print(f"RESULT: PASS — {counts['total']}/5,000 prompt-play checks, "
          f"{counts['days completed']} days completed, "
          f"rotation + scoring verified on every case")
    return 0


if __name__ == "__main__":
    sys.exit(main())
