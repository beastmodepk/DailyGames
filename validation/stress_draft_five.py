#!/usr/bin/env python3
"""Word Games — Draft Five stress test bed (5,000 cases).

Simulated drafts over the expanded Draft Five banks (42 answers per
category), parsed directly from DailyGames/DraftFiveGame.swift. Each
submitted player action is ONE case; drafts run until 5,000 actions
have been submitted. The draft engine is implemented twice:

  * Engine A mirrors the Swift flow (DraftFiveView + DraftFiveEngine
    + AnswerMatcher): the House opens by taking the most obvious
    answer; a typed pick is matched exact/alias first, then by the
    core-name rule (a generic descriptor stripped, guarded — the
    shared matcher changed 2026-12-04 for Rare Six; Draft Five's
    banks barely use descriptors, and the matcher fixtures in
    main() pin the shared behaviour here too), then by the
    guarded fuzzy rule (<= 1 edit, first letter unchanged, typed
    length > 3, ambiguous fuzzy refused); a matched answer that is
    already taken is refused with no state change; an unmatched
    answer is refused with no state change; a pass records the
    "Passed" sentinel at 0 points; after every player action except
    the one completing the 5-pick lineup, the House takes the next
    most obvious remaining answer.
  * Engine B is an independent formulation: taken tracked as an
    ordered list, House picks found by index scan, matching via a
    precomputed normalised-form dictionary plus a full-matrix
    Levenshtein.

Assertions per case: A and B agree on the outcome (accepted with the
same canonical + points, or refused with the same reason class);
accepted points equal the bank tier of the matched entry; refusals
never change state; every House pick is the most obvious remaining
answer. The HOUSE scores the escalation (2026-12-03): its pick in
round r is worth 10 x r — exactly 10/20/30/40/50 in order, House
maximum 150 — NOT the answer's printed tier; the PLAYER still
scores the printed tiers. At each draft's end: exactly 5 player
actions, exactly 5 House picks, no canonical taken twice, player
total == sum of pick tiers (passes count 0), house points ==
[10, 20, 30, 40, 50] and house total == 150, and the game ends
exactly at the player's 5th action — never earlier.

Seeded RNG 20261201, fully reproducible. Exit code 0 only if every
case passes. Part of the per-game stress-bed push rule: see README
"Build & run" — every game ships its own 5,000-case bed.

Usage: python3 validation/stress_draft_five.py
"""

import os
import random
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = 20261201
CASES = 5000
PASS_MARKER = "Passed"

# ---------------------------------------------------------------- parsing

def parse_banks():
    src = open(os.path.join(ROOT, "DailyGames/DraftFiveGame.swift")).read()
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


# ------------------------------------------------- core-name rule
# Mirrors AnswerMatcher.coreName (2026-12-04): a canonical with a
# generic leading word ("Mount", "The") or trailing descriptor
# ("National Park", "Desert", "Falls", "Ocean", "Sea", "Bridge",
# "Tea", "Berry", "National Monument") also matches its stripped
# core, guarded: core >= 4 chars, a core shared by two entries is
# poisoned (refused), the descriptor alone never matches. "Mt"
# typed for "Mount" expands before matching.

LEADING_DESCRIPTORS = ["mount", "the"]
TRAILING_DESCRIPTORS = ["national park", "national monument", "desert",
                        "falls", "ocean", "sea", "bridge", "tea", "berry"]


def core_name(normalized):
    core = normalized
    for d in LEADING_DESCRIPTORS:
        if core.startswith(d + " "):
            core = core[len(d) + 1:]
            break
    for d in TRAILING_DESCRIPTORS:
        if core.endswith(" " + d):
            core = core[: -(len(d) + 1)]
            break
    if core == normalized or len(core) < 4:
        return None
    return core


def typed_forms(target):
    forms = [target]
    if target.startswith("mt "):
        forms.append("mount " + target[3:])
    return forms

def match_a(typed, bank):
    """AnswerMatcher mirror: exact/alias, core-name, guarded fuzzy."""
    target = normalize(typed)
    if not target:
        return None
    forms = typed_forms(target)
    canonicals = [normalize(e["answer"]) for e in bank]
    cores = [core_name(c) for c in canonicals]
    counts = Counter(c for c in cores if c)

    def live(i):
        return cores[i] if cores[i] and counts[cores[i]] == 1 else None

    for form in forms:
        for i, e in enumerate(bank):
            if canonicals[i] == form:
                return e
            if any(normalize(al) == form for al in e["aliases"]):
                return e
    hits = []
    for i, e in enumerate(bank):
        ec = live(i)
        hit = False
        for form in forms:
            if ec and form == ec:
                hit = True
            tc = core_name(form)
            if tc:
                if tc == canonicals[i]:
                    hit = True
                if ec and tc == ec:
                    hit = True
        if hit:
            hits.append(e)
    if len(hits) == 1:
        return hits[0]
    if len(hits) > 1:
        return None
    if len(target) <= 3:
        return None
    found = None
    for i, e in enumerate(bank):
        eforms = [e["answer"]] + e["aliases"]
        if live(i):
            eforms.append(live(i))
        for form in eforms:
            cand = normalize(form)
            if not cand or cand[0] != target[0]:
                continue
            if levenshtein_rows(target, cand) == 1:
                if found is not None and found["answer"] != e["answer"]:
                    return None
                found = e
    return found


class MatcherB:
    """Independent matcher: form dictionaries + full-matrix distance."""

    def __init__(self, bank):
        self.bank = bank
        self.forms = {}
        self.canonicals = {}
        for e in bank:
            self.canonicals.setdefault(normalize(e["answer"]), e)
            for form in [e["answer"]] + e["aliases"]:
                self.forms.setdefault(normalize(form), e)
        # Core names via a claims table: a core claimed by two
        # entries is poisoned and kept out of every form set.
        claimed = {}
        for e in bank:
            c = core_name(normalize(e["answer"]))
            if c:
                claimed.setdefault(c, []).append(e)
        self.cores = {c: es[0] for c, es in claimed.items() if len(es) == 1}
        # Fuzzy forms map a form to the SET of entries claiming it
        # (exact forms and live cores alike), so a one-edit hit on
        # two entries is refused exactly as Engine A refuses it.
        self.fuzzy_forms = {}
        for form, e in self.forms.items():
            self.fuzzy_forms.setdefault(form, set()).add(e["answer"])
        for c, e in self.cores.items():
            self.fuzzy_forms.setdefault(c, set()).add(e["answer"])

    def match(self, typed):
        target = normalize(typed)
        if not target:
            return None
        forms = typed_forms(target)
        for form in forms:
            if form in self.forms:
                return self.forms[form]
        hits = set()
        for form in forms:
            if form in self.cores:
                hits.add(self.cores[form]["answer"])
            tc = core_name(form)
            if tc:
                if tc in self.canonicals:
                    hits.add(self.canonicals[tc]["answer"])
                if tc in self.cores:
                    hits.add(self.cores[tc]["answer"])
        if len(hits) == 1:
            return next(e for e in self.bank if e["answer"] in hits)
        if len(hits) > 1:
            return None
        if len(target) <= 3:
            return None
        hits = set()
        for form, answers in self.fuzzy_forms.items():
            if form and form[0] == target[0] \
                    and levenshtein_matrix(target, form) == 1:
                hits |= answers
        if len(hits) != 1:
            return None
        return next(e for e in self.bank if e["answer"] in hits)

# ---------------------------------------------------------------- engines

class EngineA:
    def __init__(self, bank):
        self.bank = bank
        self.player = []   # (canonical, points)
        self.house = []    # (canonical, points)
        self._house_open()

    def taken(self):
        return {normalize(c) for c, _ in self.player + self.house
                if c != PASS_MARKER}

    def _next_house(self):
        taken = self.taken()
        for e in self.bank:
            if normalize(e["answer"]) not in taken:
                return e
        return None

    def _house_open(self):
        e = self._next_house()
        if e:
            # House escalation: round r scores 10 x r, not the tier.
            self.house.append((e["answer"], 10 * (len(self.house) + 1)))

    def _after_action(self):
        if len(self.player) < 5:
            e = self._next_house()
            if e:
                self.house.append((e["answer"], 10 * (len(self.house) + 1)))

    @property
    def finished(self):
        return len(self.player) >= 5

    def submit(self, typed):
        if self.finished:
            return ("finished", None)
        m = match_a(typed, self.bank)
        if m is None:
            return ("unknown", None)
        if normalize(m["answer"]) in self.taken():
            return ("taken", None)
        self.player.append((m["answer"], m["tier"]))
        self._after_action()
        return ("accepted", m)

    def pass_round(self):
        if self.finished:
            return ("finished", None)
        self.player.append((PASS_MARKER, 0))
        self._after_action()
        return ("pass", None)


class EngineB:
    def __init__(self, bank):
        self.bank = bank
        self.matcher = MatcherB(bank)
        self.player = []
        self.house = []
        self._house_open()

    def taken_list(self):
        return [normalize(c) for c, _ in self.player + self.house
                if c != PASS_MARKER]

    def _next_house(self):
        taken = self.taken_list()
        for idx, e in enumerate(self.bank):
            if normalize(e["answer"]) not in taken:
                return e
        return None

    def _house_open(self):
        e = self._next_house()
        if e:
            # House escalation: round r scores 10 x r, not the tier.
            self.house.append((e["answer"], 10 * (len(self.house) + 1)))

    def _after_action(self):
        if len(self.player) < 5:
            e = self._next_house()
            if e:
                self.house.append((e["answer"], 10 * (len(self.house) + 1)))

    @property
    def finished(self):
        return len(self.player) >= 5

    def submit(self, typed):
        if self.finished:
            return ("finished", None)
        m = self.matcher.match(typed)
        if m is None:
            return ("unknown", None)
        if normalize(m["answer"]) in self.taken_list():
            return ("taken", None)
        self.player.append((m["answer"], m["tier"]))
        self._after_action()
        return ("accepted", m)

    def pass_round(self):
        if self.finished:
            return ("finished", None)
        self.player.append((PASS_MARKER, 0))
        self._after_action()
        return ("pass", None)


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
    if len(banks) != 14 or any(len(b) != 42 for _, b in banks):
        print(f"RESULT: FAIL — banks parsed: {len(banks)} categories, "
              f"counts={[len(b) for _, b in banks]}")
        return 1

    counts = Counter()
    cases = 0
    draft_no = 0

    def fail(kind, detail):
        print(f"  FAIL  {kind}  {detail}")
        print(f"RESULT: FAIL — at case {cases}")
        sys.exit(1)

    # Matcher fixtures (2026-12-04): the shared AnswerMatcher
    # gained the core-name rule for Rare Six; these pin its effect
    # (and non-effect) on Draft Five's banks against BOTH engines.
    # Expected is (canonical, tier) or None.
    by_category = dict(banks)

    def fixture(category, typed, expected):
        bank = by_category[category]
        for label, got in (("A", match_a(typed, bank)),
                           ("B", MatcherB(bank).match(typed))):
            got_key = None if got is None else (got["answer"], got["tier"])
            if got_key != expected:
                fail("matcher fixture",
                     f"engine {label}: {category} typed={typed!r} "
                     f"got={got_key} want={expected}")
        counts["matcher fixtures verified"] += 1

    fixture("Board games", "game of life", ("The Game of Life", 25))
    fixture("Board games", "the game of life", ("The Game of Life", 25))
    fixture("Drinks", "bubble", ("Bubble Tea", 60))
    fixture("Drinks", "iced", ("Iced Tea", 40))
    fixture("Countries in Europe", "national park", None)
    fixture("Things that fly", "plane", ("Plane", 10))

    while cases < CASES:
        name, bank = banks[draft_no % len(banks)]
        draft_no += 1
        a, b = EngineA(bank), EngineB(bank)
        if a.house != b.house:
            fail("house open divergence", f"{name}: A={a.house} B={b.house}")
        while not a.finished and cases < CASES:
            taken_norms = a.taken()
            untaken = [e for e in bank
                       if normalize(e["answer"]) not in taken_norms]
            taken_entries = [e for e in bank
                             if normalize(e["answer"]) in taken_norms]
            roll = rng.random()
            before = (list(a.player), list(a.house))
            if roll < 0.15:
                ra, rb = a.pass_round(), b.pass_round()
                kind = "pass"
                if ra != rb:
                    fail("pass divergence", f"{name}: A={ra} B={rb}")
                counts["passes"] += 1
            else:
                if roll < 0.55:
                    typed = rng.choice(untaken)["answer"]
                    kind = "exact pick"
                elif roll < 0.65:
                    aliased = [e for e in untaken if e["aliases"]]
                    typed = rng.choice(rng.choice(aliased)["aliases"]) if aliased \
                        else rng.choice(untaken)["answer"]
                    kind = "alias pick"
                elif roll < 0.75:
                    base = rng.choice(untaken)["answer"]
                    typed = one_edit_variant(rng, base) or base
                    kind = "fuzzy pick"
                elif roll < 0.88 and taken_entries:
                    typed = rng.choice(taken_entries)["answer"]
                    kind = "taken attempt"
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
                elif ra[0] == "taken":
                    counts["refused taken"] += 1
                    if (list(a.player), list(a.house)) != before:
                        fail("taken refusal changed state", f"{name}: {typed!r}")
                elif ra[0] == "unknown":
                    counts["refused unknown"] += 1
                    if (list(a.player), list(a.house)) != before:
                        fail("unknown refusal changed state", f"{name}: {typed!r}")
                counts[kind] += 1
            cases += 1
            counts["total"] += 1
            # State agreement + house-pick correctness after every case.
            if a.player != b.player or a.house != b.house:
                fail("state divergence",
                     f"{name}: A player={a.player} house={a.house} | "
                     f"B player={b.player} house={b.house}")
            taken_now = a.taken()
            expected_house = []
            sim_taken = set()
            # Independent replay of the House sequence: the House's
            # picks are fully determined by the order in which answers
            # left the board — replay interleaved from both pick lists
            # is order-sensitive, so instead verify the invariant:
            # every house pick, at the moment it was made, was the
            # first untaken entry. Equivalent check: house picks are a
            # subsequence of the bank in order, and no untaken entry
            # sits before a house pick unless a player took it.
            house_norms = [normalize(c) for c, _ in a.house]
            bank_norms = [normalize(e["answer"]) for e in bank]
            if house_norms != [x for x in bank_norms if x in set(house_norms)]:
                fail("house picks out of bank order", f"{name}: {house_norms}")
            player_norms = {normalize(c) for c, _ in a.player
                            if c != PASS_MARKER}
            for hn in house_norms:
                hi = bank_norms.index(hn)
                for earlier in bank_norms[:hi]:
                    if earlier not in taken_now and earlier not in house_norms:
                        fail("house skipped an obvious answer",
                             f"{name}: {earlier} was free before {hn}")
            counts["house sequences verified"] += 1
            if [p for _, p in a.house] != [10 * (i + 1)
                                           for i in range(len(a.house))]:
                fail("house escalation broken",
                     f"{name}: house points {[p for _, p in a.house]}")
            counts["house escalation verified"] += 1
        if a.finished:
            counts["drafts completed"] += 1
            if len(a.player) != 5 or len(a.house) != 5:
                fail("draft length",
                     f"{name}: player={len(a.player)} house={len(a.house)}")
            all_taken = [normalize(c) for c, _ in a.player + a.house
                         if c != PASS_MARKER]
            if len(all_taken) != len(set(all_taken)):
                fail("canonical taken twice", f"{name}: {all_taken}")
            ptotal = sum(p for _, p in a.player)
            htotal = sum(p for _, p in a.house)
            tier_of = {normalize(e["answer"]): e["tier"] for e in bank}
            if ptotal != sum(tier_of[normalize(c)] if c != PASS_MARKER else 0
                             for c, _ in a.player):
                fail("player total mismatch", f"{name}: {ptotal}")
            if [p for _, p in a.house] != [10, 20, 30, 40, 50]:
                fail("house round points mismatch",
                     f"{name}: {[p for _, p in a.house]}")
            if htotal != 150:
                fail("house total mismatch", f"{name}: {htotal}")
            for c, p in a.player:
                if c == PASS_MARKER and p != 0:
                    fail("pass scored", f"{name}: pass worth {p}")

    # Deterministic taken-check scenarios (the user's 2026-12-02
    # screenshot: Professions, House holds Doctor, player holds
    # Scientist, warning over a fresh TEACHER entry). For EVERY
    # category, on a fresh engine (House has opened):
    #   * the House's exact answer is refused as taken;
    #   * a different, untaken bank answer is ACCEPTED for its
    #     tier (no false positive — the TEACHER case);
    #   * submitting that accepted answer again is refused;
    #   * an alias of the House's answer, where one exists, is
    #     refused as taken (the check runs on the matched
    #     canonical, never on the raw typed string).
    scenarios = 0
    for name, bank in banks:
        e = EngineA(bank)
        house_answer = e.house[0][0]
        r = e.submit(house_answer)
        if r[0] != "taken":
            fail("scenario: house answer not refused", f"{name}: {r}")
        other = next(x for x in bank
                     if normalize(x["answer"]) != normalize(house_answer))
        r = e.submit(other["answer"])
        if r[0] != "accepted" or r[1]["tier"] != other["tier"]:
            fail("scenario: untaken answer not accepted",
                 f"{name}: {other['answer']} -> {r}")
        r = e.submit(other["answer"])
        if r[0] != "taken":
            fail("scenario: own pick not refused", f"{name}: {r}")
        house_entry = next(x for x in bank if x["answer"] == house_answer)
        for alias in house_entry.get("aliases", []):
            r = e.submit(alias)
            if r[0] != "taken":
                fail("scenario: alias of taken not refused",
                     f"{name}: {alias} -> {r}")
        scenarios += 1
    counts["taken scenarios"] = scenarios

    print("Draft Five stress bed:")
    for name_ in ("accepted", "refused taken", "refused unknown", "passes",
                  "drafts completed"):
        print(f"  PASS  {name_}  {counts[name_]}")
    print(f"  PASS  taken scenarios  {counts['taken scenarios']} "
          f"(one per category: house answer refused, untaken accepted, "
          f"own pick refused, alias-of-taken refused)")
    print(f"RESULT: PASS — {counts['total']}/5,000 action checks, "
          f"{counts['drafts completed']} drafts completed, "
          f"house sequence verified after every action")
    return 0


if __name__ == "__main__":
    sys.exit(main())
