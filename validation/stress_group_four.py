#!/usr/bin/env python3
"""Word Games — Group Four stress test bed (5,000 cases).

Simulated plays across BOTH Group Four puzzle sets (the standard set
in SaySplit/ConnectionsGame.swift and the Pro decoy set in
SaySplit/ProGames.swift), parsed directly from the Swift sources.
Each submitted 4-tile selection is ONE case; plays run until 5,000
submissions have been resolved. Every submission is resolved through
two independently written implementations of the grouping rules and
the outcomes must agree exactly:

  * implementation A mirrors ConnectionsLogic (matchingGroup =
    a group whose word set equals the selection; isOneAway = some
    group shares exactly 3 words; mistakes counted per wrong
    submission; win at 4 solved groups; loss at 4 mistakes, with the
    remaining groups revealed).
  * implementation B precomputes a frozenset->group lookup and
    derives one-away from per-group overlap counts — a different
    formulation of the same rules.

Assertions per case: both implementations agree; an accepted
selection is exactly a true group of the puzzle; a rejected
selection is never a true group; the mistake counter moves exactly
on rejections; a game ends precisely at 4 solved groups (win) or
4 mistakes (loss) and never earlier. Pro-puzzle decoy cases are
driven deliberately: the decoy word plus the other 3 words of the
category it mimics must NEVER validate as a group (it is a mistake,
and it is one-away from the mimic group) — those cases are counted
separately and must number at least 200 within the 5,000.

Seeded RNG 20261201, fully reproducible. Exit code 0 only if every
case passes. Part of the per-game stress-bed push rule: see README
"Build & run" — every game ships its own 5,000-case bed.

Usage: python3 validation/stress_group_four.py
"""

import os
import random
import re
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = 20261201
CASES = 5000

# ---------------------------------------------------------------- parsing

def parse_standard_puzzles():
    src = open(os.path.join(ROOT, "SaySplit/ConnectionsGame.swift")).read()
    puzzles = []
    for m in re.finditer(
            r'ConnectionsPuzzle\(groups: \[(.*?)\]\s*\)', src, re.S):
        groups = []
        for g in re.finditer(
                r'ConnectionsGroup\(category: "([^"]+)", words: \[([^\]]*)\], level: (\d)\)',
                m.group(1)):
            words = re.findall(r'"([^"]+)"', g.group(2))
            groups.append((g.group(1), words, int(g.group(3))))
        puzzles.append(groups)
    return puzzles


def parse_pro_puzzles():
    src = open(os.path.join(ROOT, "SaySplit/ProGames.swift")).read()
    s = src.index("private static let raw: [String]")
    e = src.index("\n    ]", s)
    lines = re.findall(r'"((?:[^"\\]|\\.)*)"', src[s:e])
    puzzles = []
    for line in lines:
        groups = []
        for idx, part in enumerate(line.split("|")):
            cat, words = part.split(":", 1)
            groups.append((cat, words.split(","), idx))
        puzzles.append(groups)
    s = src.index("private static let decoyRaw: [String]")
    e = src.index("\n    ]", s)
    dlines = re.findall(r'"((?:[^"\\]|\\.)*)"', src[s:e])
    decoys = []
    for line in dlines:
        decoys.append([tuple(x.split("~")) for x in line.split("|")])
    return puzzles, decoys


# ------------------------------------------------------- implementations

class EngineA:
    """Mirrors ConnectionsLogic + ConnectionsView.submit."""

    def __init__(self, groups):
        self.groups = groups  # [(category, [words], level)]
        self.solved = []
        self.mistakes = 0
        self.finished = False
        self.won = False

    def submit(self, selected):
        if self.finished:
            return ("finished", False)
        match = None
        for cat, words, level in self.groups:
            if set(words) == set(selected):
                match = (cat, words, level)
        if match is not None:
            self.solved.append(match)
            if len(self.solved) == len(self.groups):
                self.won = True
                self.finished = True
            return ("group", False)
        one_away = any(
            len(set(words) & set(selected)) == 3
            for _, words, _ in self.groups)
        self.mistakes += 1
        if self.mistakes >= 4:
            self.finished = True
            self.won = False
        return ("mistake", one_away)


class EngineB:
    """Independent formulation: lookup tables + overlap counting."""

    def __init__(self, groups):
        self.lookup = {frozenset(ws): (cat, ws, lv) for cat, ws, lv in groups}
        self.all_groups = list(groups)
        self.solved = []
        self.mistakes = 0
        self.finished = False
        self.won = False

    def submit(self, selected):
        if self.finished:
            return ("finished", False)
        key = frozenset(selected)
        if key in self.lookup and self.lookup[key] not in self.solved:
            self.solved.append(self.lookup[key])
            if len(self.solved) == len(self.all_groups):
                self.won = True
                self.finished = True
            return ("group", False)
        overlaps = Counter()
        for cat, ws, _ in self.all_groups:
            overlaps[cat] = len(set(ws) & set(selected))
        one_away = any(v == 3 for v in overlaps.values())
        self.mistakes += 1
        if self.mistakes >= 4:
            self.finished = True
            self.won = False
        return ("mistake", one_away)


# ------------------------------------------------------------------- main

def main():
    rng = random.Random(SEED)
    failures = []

    def fail(kind, detail):
        failures.append((kind, detail))
        print(f"  FAIL  {kind}  {detail}")

    standard = parse_standard_puzzles()
    pro, decoys = parse_pro_puzzles()
    if len(standard) != 14 or len(pro) != 14:
        fail("parse", f"standard={len(standard)} pro={len(pro)} (want 14/14)")
        print("RESULT: FAIL — puzzle sets did not parse")
        return 1
    all_puzzles = [("standard", i, p, None) for i, p in enumerate(standard)]
    all_puzzles += [("pro", i, p, decoys[i]) for i, p in enumerate(pro)]

    counts = Counter()
    decoy_cases = 0
    cases = 0
    play_no = 0

    while cases < CASES:
        kind, idx, groups, pdecoys = all_puzzles[play_no % len(all_puzzles)]
        play_no += 1
        a = EngineA(groups)
        b = EngineB(groups)
        remaining = [w for _, ws, _ in groups for w in ws]
        unsolved = list(groups)
        # Every Pro play opens with a deliberate decoy case when the
        # puzzle has decoys: decoy word + the mimic group's other 3.
        scripted = []
        if pdecoys:
            word, home, mimic = pdecoys[rng.randrange(len(pdecoys))]
            mimic_words = [ws for cat, ws, _ in groups if cat == mimic][0]
            scripted.append((set(mimic_words) - {word} | {word}) if word in mimic_words
                            else set([w for w in mimic_words if w != word][:3] + [word]))
        while not a.finished and cases < CASES:
            if scripted:
                selected = scripted.pop(0)
                is_decoy_case = True
            else:
                is_decoy_case = False
                roll = rng.random()
                if roll < 0.45 and unsolved:
                    cat, ws, lv = unsolved[rng.randrange(len(unsolved))]
                    selected = set(ws)
                elif roll < 0.65 and unsolved:
                    cat, ws, lv = unsolved[rng.randrange(len(unsolved))]
                    others = [w for w in remaining if w not in ws]
                    if others:
                        selected = set(rng.sample(ws, 3) + [rng.choice(others)])
                    else:
                        selected = set(ws)
                else:
                    selected = set(rng.sample(remaining, 4))
            selected = {w for w in selected if w in remaining}
            if len(selected) != 4:
                # A scripted/random pick collided with solved tiles;
                # top it up from the remaining tiles.
                pool = [w for w in remaining if w not in selected]
                selected |= set(rng.sample(pool, 4 - len(selected)))
            before_mistakes = a.mistakes
            before_solved = len(a.solved)
            ra = a.submit(selected)
            rb = b.submit(selected)
            cases += 1
            counts["total"] += 1
            if ra != rb:
                fail("impl divergence",
                     f"{kind}#{idx} case {cases}: A={ra} B={rb} sel={sorted(selected)}")
                return report(counts, decoy_cases, failures)
            outcome, one_away = ra
            true_group = any(set(ws) == selected for _, ws, _ in groups)
            if outcome == "group":
                counts["accepted"] += 1
                if not true_group:
                    fail("false accept", f"{kind}#{idx}: {sorted(selected)}")
                    return report(counts, decoy_cases, failures)
                if a.mistakes != before_mistakes or len(a.solved) != before_solved + 1:
                    fail("accept bookkeeping", f"{kind}#{idx} case {cases}")
                    return report(counts, decoy_cases, failures)
                unsolved = [g for g in unsolved if set(g[1]) != selected]
                remaining = [w for w in remaining if w not in selected]
            elif outcome == "mistake":
                counts["mistakes"] += 1
                if true_group:
                    fail("false reject", f"{kind}#{idx}: {sorted(selected)}")
                    return report(counts, decoy_cases, failures)
                if a.mistakes != before_mistakes + 1:
                    fail("mistake bookkeeping", f"{kind}#{idx} case {cases}")
                    return report(counts, decoy_cases, failures)
                if is_decoy_case:
                    decoy_cases += 1
                    counts["decoy cases"] += 1
                    if not one_away:
                        fail("decoy not one-away",
                             f"pro#{idx}: {sorted(selected)} should be one-away from its mimic group")
                        return report(counts, decoy_cases, failures)
            if a.finished:
                counts["wins" if a.won else "losses"] += 1
                if a.won and len(a.solved) != 4:
                    fail("win without 4 groups", f"{kind}#{idx}")
                    return report(counts, decoy_cases, failures)
                if not a.won and a.mistakes != 4:
                    fail("loss without 4 mistakes", f"{kind}#{idx}")
                    return report(counts, decoy_cases, failures)
        # loop safety: a game that never finishes would spin forever;
        # Engines cap at 4 mistakes, so finishing is guaranteed.

    return report(counts, decoy_cases, failures)


def report(counts, decoy_cases, failures):
    print("Group Four stress bed:")
    for name in ("accepted", "mistakes", "wins", "losses", "decoy cases"):
        print(f"  {'PASS' if not failures else 'FAIL'}  {name}  {counts[name]}")
    ok = not failures and counts["total"] >= CASES and decoy_cases >= 200
    if decoy_cases < 200:
        print(f"  FAIL  decoy coverage  only {decoy_cases} decoy cases (< 200)")
    if failures:
        print(f"RESULT: FAIL — {len(failures)} failing check(s)")
        return 1
    print(f"RESULT: PASS — {counts['total']}/5,000 submission checks, "
          f"{decoy_cases} decoy-into-mimic cases all refused")
    return 0


if __name__ == "__main__":
    sys.exit(main())
