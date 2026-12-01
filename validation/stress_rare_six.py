#!/usr/bin/env python3
"""Word Games — Rare Six stress test bed (5,000 cases).

Simulated hunts over the Rare Six banks (14 categories x 30
pre-scored answers), parsed directly from SaySplit/RareSixGame.swift.
Each submitted answer or Finish action is ONE case; hunts run until
5,000 actions have been taken. The game is implemented twice:

  * Engine A mirrors the Swift flow (RareSixView + AnswerMatcher):
    one category per day (dayNumber % 14); a typed answer is matched
    against the category bank — exact/alias first, then the guarded
    fuzzy rule (<= 1 edit, first letter unchanged, typed length > 3,
    ambiguous fuzzy refused). A match whose canonical answer already
    sits in a slot is refused as a duplicate (no state change); a
    non-match is refused (no state change, slot NOT consumed); an
    accepted answer locks into the next slot at its tier points.
    The sixth accepted answer finishes the hunt automatically;
    Finish ends it at any time with the slots filled so far (empty
    slots score 0). Total = sum of slot points, max 600.
  * Engine B is an independent formulation: matching via a
    precomputed normalised-form dictionary plus a full-matrix
    Levenshtein, picks tracked as an ordered list, totals summed
    from the bank afresh at every check.

Assertions per case: A and B agree on the outcome (accepted with
the same canonical + points, duplicate refusal, unknown refusal,
or finish); accepted points equal the bank tier; refusals never
change state; slots never hold a canonical twice. At each hunt's
end: picks <= 6, total == sum of pick tiers <= 600, and a hunt
that finished by filling all six holds exactly 6 picks.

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
SLOTS = 6

# ---------------------------------------------------------------- parsing

def parse_banks():
    src = open(os.path.join(ROOT, "SaySplit/RareSixGame.swift")).read()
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

class HuntA:
    def __init__(self, bank):
        self.bank = bank
        self.picks = []        # (canonical, points)
        self.finished = False

    @property
    def total(self):
        return sum(p for _, p in self.picks)

    def submit(self, typed):
        if self.finished:
            return ("finished", None)
        m = match_a(typed, self.bank)
        if m is None:
            return ("unknown", None)
        if any(c == m["answer"] for c, _ in self.picks):
            return ("duplicate", None)
        self.picks.append((m["answer"], m["tier"]))
        if len(self.picks) >= SLOTS:
            self.finished = True
        return ("accepted", m)

    def finish(self):
        if self.finished:
            return ("finished", None)
        self.finished = True
        return ("finish", None)


class HuntB:
    def __init__(self, bank):
        self.bank = bank
        self.matcher = MatcherB(bank)
        self.picks = []
        self.finished = False

    @property
    def total(self):
        tier_of = {e["answer"]: e["tier"] for e in self.bank}
        return sum(tier_of[c] for c, _ in self.picks)

    def submit(self, typed):
        if self.finished:
            return ("finished", None)
        m = self.matcher.match(typed)
        if m is None:
            return ("unknown", None)
        if m["answer"] in [c for c, _ in self.picks]:
            return ("duplicate", None)
        self.picks.append((m["answer"], m["tier"]))
        if len(self.picks) >= SLOTS:
            self.finished = True
        return ("accepted", m)

    def finish(self):
        if self.finished:
            return ("finished", None)
        self.finished = True
        return ("finish", None)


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
    if len(banks) != 14 or any(len(b) != 30 for _, b in banks):
        print(f"RESULT: FAIL — banks parsed: {len(banks)} categories, "
              f"counts={[len(b) for _, b in banks]}")
        return 1

    counts = Counter()
    cases = 0
    hunt_no = 0

    def fail(kind, detail):
        print(f"  FAIL  {kind}  {detail}")
        print(f"RESULT: FAIL — at case {cases}")
        sys.exit(1)

    while cases < CASES:
        name, bank = banks[hunt_no % len(banks)]
        hunt_no += 1
        a, b = HuntA(bank), HuntB(bank)
        while not a.finished and cases < CASES:
            roll = rng.random()
            before = list(a.picks)
            if roll < 0.12:
                ra, rb = a.finish(), b.finish()
                if ra[0] != rb[0]:
                    fail("finish divergence", f"{name}: A={ra} B={rb}")
                counts["finish-early" if len(a.picks) < SLOTS else "finish-full"] += 1
                counts["total"] += 1
                cases += 1
                break
            if roll < 0.52:
                unpicked = [e for e in bank
                            if e["answer"] not in [c for c, _ in a.picks]]
                typed = rng.choice(unpicked)["answer"] if unpicked else "zzz"
                kind = "exact attempt"
            elif roll < 0.62:
                aliased = [e for e in bank if e["aliases"]
                           and e["answer"] not in [c for c, _ in a.picks]]
                typed = rng.choice(rng.choice(aliased)["aliases"]) if aliased \
                    else rng.choice(bank)["answer"]
                kind = "alias attempt"
            elif roll < 0.72:
                base = rng.choice(bank)["answer"]
                typed = one_edit_variant(rng, base) or base
                kind = "fuzzy attempt"
            elif roll < 0.86 and a.picks:
                typed = rng.choice(a.picks)[0]
                kind = "duplicate attempt"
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
                     f"{name}: typed={typed!r} A={ra[0]} B={rb[0]}")
            if ra[0] == "accepted":
                if ra[1]["answer"] != rb[1]["answer"] \
                        or ra[1]["tier"] != rb[1]["tier"]:
                    fail("match divergence",
                         f"{name}: typed={typed!r} A={ra[1]} B={rb[1]}")
                counts["accepted"] += 1
            elif ra[0] in ("duplicate", "unknown"):
                counts[f"refused {ra[0]}"] += 1
                if list(a.picks) != before:
                    fail(f"{ra[0]} refusal changed state",
                         f"{name}: {typed!r}")
            counts[kind] += 1
            counts["total"] += 1
            cases += 1
            if a.picks != b.picks or a.total != b.total:
                fail("state divergence",
                     f"{name}: A={a.picks} ({a.total}) B={b.picks} ({b.total})")
            canons = [c for c, _ in a.picks]
            if len(canons) != len(set(canons)):
                fail("canonical slotted twice", f"{name}: {canons}")
        if a.finished:
            counts["hunts completed"] += 1
            if len(a.picks) > SLOTS:
                fail("too many picks", f"{name}: {len(a.picks)}")
            tier_of = {e["answer"]: e["tier"] for e in bank}
            if a.total != sum(tier_of[c] for c, _ in a.picks) or a.total > 600:
                fail("hunt total", f"{name}: {a.total}")
            if len(a.picks) == SLOTS:
                counts["full-six hunts"] += 1

    print("Rare Six stress bed:")
    for name_ in ("accepted", "refused duplicate", "refused unknown",
                  "finish-early", "hunts completed", "full-six hunts"):
        print(f"  PASS  {name_}  {counts[name_]}")
    print(f"RESULT: PASS — {counts['total']}/5,000 action checks, "
          f"{counts['hunts completed']} hunts completed, "
          f"slot accounting + totals verified on every case")
    return 0


if __name__ == "__main__":
    sys.exit(main())
