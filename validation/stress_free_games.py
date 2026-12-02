#!/usr/bin/env python3
"""Word Games — free-games model stress test bed (synthetic histories).

Mirrors the Swift PremiumAccess model (WordGame.swift) after the
2026-12-02 change from 15 free DAYS to 20 free GAMES:

  * One free game = the first recorded play of one game on one
    date, stored as a "gameId|yyyy-MM-dd" entry. Replays of the
    same (game, date) never recount; all games share the pool of
    20. canPlay(game, date) = Pro, or the entry is counted, or
    fewer than 20 are used.
  * Migration derives the pool ONCE from what an old account's
    records prove: per-game "<game>.recorded.<date>" flags (Word
    Trio's carry a difficulty suffix and dedupe per date), Group
    Four's "connections.<date>.<field>" progress keys, and
    finished-game history entries — never 1 day = 1 game.

Engine A mirrors the Swift set-based store. Engine B is an
independent formulation: an append-only event log, with counts
and access computed by scanning + deduping the raw log at query
time, and a regex-based migration parser. Fixed scenarios assert
the exact expected counts from the change spec; a randomised
sweep (5,000 operations) asserts A and B agree after every step.
"""

import random
import re
import sys

LIMIT = 20
GAMES = ["wordTrio", "groupFour", "draftFive", "rareSix", "rareSeven"]
DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")


def is_date_key(s):
    return bool(DATE_RE.match(s or ""))


# ---------------------------------------------------------------- Engine A
class PoolA:
    """Set-based store, mirroring PremiumAccess."""

    def __init__(self):
        self.entries = set()

    def record(self, game, date):
        self.entries.add(f"{game}|{date}")

    def can_play(self, game, date, pro=False):
        if pro:
            return True
        if f"{game}|{date}" in self.entries:
            return True
        return len(self.entries) < LIMIT

    @property
    def used(self):
        return len(self.entries)


def migrate_a(keys, history, ns):
    """Mirror of PremiumAccess.migratePlayedGamesIfNeeded."""
    entries = set()
    recorded = [
        ("wordle.recorded.", "wordTrio"),
        ("draftfive.recorded.", "draftFive"),
        ("raresix.recorded.", "rareSix"),
        ("sevenskies.recorded.", "rareSeven"),
    ]
    for key in keys:
        if not key.startswith(ns):
            continue
        rest = key[len(ns):]
        for prefix, game in recorded:
            if rest.startswith(prefix):
                date = rest[len(prefix):][:10]
                if is_date_key(date):
                    entries.add(f"{game}|{date}")
        if rest.startswith("connections."):
            date = rest[len("connections."):][:10]
            if is_date_key(date):
                entries.add(f"groupFour|{date}")
    for date_key, game_name in history:
        game = None
        if game_name.startswith("Word Trio"):
            game = "wordTrio"
        elif game_name.startswith("Group Four"):
            game = "groupFour"
        elif game_name == "Draft Five":
            game = "draftFive"
        elif game_name == "Rare Six":
            game = "rareSix"
        elif game_name == "Seven Skies":
            game = "rareSeven"
        if game and is_date_key(date_key):
            entries.add(f"{game}|{date_key}")
    return entries


# ---------------------------------------------------------------- Engine B
class PoolB:
    """Append-only log; every query rescans and dedupes the log."""

    def __init__(self):
        self.log = []

    def record(self, game, date):
        self.log.append((game, date))

    def _set(self):
        return {f"{g}|{d}" for g, d in self.log}

    def can_play(self, game, date, pro=False):
        s = self._set()
        return pro or f"{game}|{date}" in s or len(s) < LIMIT

    @property
    def used(self):
        return len(self._set())


KEY_PATTERNS = [
    (re.compile(r"^wordle\.recorded\.(\d{4}-\d{2}-\d{2})\.[^.]+$"), "wordTrio"),
    (re.compile(r"^draftfive\.recorded\.(\d{4}-\d{2}-\d{2})$"), "draftFive"),
    (re.compile(r"^raresix\.recorded\.(\d{4}-\d{2}-\d{2})$"), "rareSix"),
    (re.compile(r"^sevenskies\.recorded\.(\d{4}-\d{2}-\d{2})$"), "rareSeven"),
    (re.compile(r"^connections\.(\d{4}-\d{2}-\d{2})\.[^.]+$"), "groupFour"),
]
HISTORY_GAMES = {
    "Group Four": "groupFour", "Group Four Pro": "groupFour",
    "Draft Five": "draftFive", "Rare Six": "rareSix",
    "Seven Skies": "rareSeven",
}


def migrate_b(keys, history, ns):
    entries = set()
    for key in keys:
        if not key.startswith(ns):
            continue
        rest = key[len(ns):]
        for pattern, game in KEY_PATTERNS:
            m = pattern.match(rest)
            if m:
                entries.add(f"{game}|{m.group(1)}")
    for date_key, game_name in history:
        game = HISTORY_GAMES.get(game_name)
        if game is None and game_name.startswith("Word Trio"):
            game = "wordTrio"
        if game and is_date_key(date_key):
            entries.add(f"{game}|{date_key}")
    return entries


# ---------------------------------------------------------------- scenarios
def check(cond, label):
    if not cond:
        print(f"FAIL: {label}")
        sys.exit(1)


def fixed_scenarios():
    # 1. Five different games on ONE date use exactly five.
    a, b = PoolA(), PoolB()
    for game in GAMES:
        a.record(game, "2026-12-01")
        b.record(game, "2026-12-01")
    check(a.used == 5 and b.used == 5, "5 games on one day = exactly 5")
    # Replays never recount.
    a.record("wordTrio", "2026-12-01")
    b.record("wordTrio", "2026-12-01")
    check(a.used == 5 and b.used == 5, "replay of a counted game+date recounts nothing")
    # 2. The same game on 3 dates uses 3.
    a2, b2 = PoolA(), PoolB()
    for date in ["2026-11-28", "2026-11-29", "2026-11-30"]:
        a2.record("rareSix", date)
        b2.record("rareSix", date)
    check(a2.used == 3 and b2.used == 3, "same game on 3 dates = 3")
    # 3. The cap: 20 accepted, the 21st distinct (game, date)
    # refused both as a new game on a played date and on a fresh
    # date; a counted replay at the cap stays open; Pro unlocks.
    a3, b3 = PoolA(), PoolB()
    base = [f"2026-11-{d:02d}" for d in range(10, 30)]  # 20 dates
    for date in base:
        a3.record("wordTrio", date)
        b3.record("wordTrio", date)
    check(a3.used == 20 and b3.used == 20, "20 games fill the pool exactly")
    for pool in (a3, b3):
        check(not pool.can_play("groupFour", base[0]),
              "21st: new game on a played date is refused")
        check(not pool.can_play("wordTrio", "2026-12-05"),
              "21st: same game on a fresh date is refused")
        check(pool.can_play("wordTrio", base[0]),
              "a counted game+date stays playable at the cap")
        check(pool.can_play("groupFour", base[0], pro=True),
              "Pro unlocks the refused play")
    # 4. Migration on the spec's synthetic multi-game history.
    ns = "acct.test."
    keys = [
        ns + "wordle.recorded.2026-11-20.easy",
        ns + "wordle.recorded.2026-11-20.hard",   # same date: dedupe
        ns + "wordle.recorded.2026-11-21.easy",
        ns + "draftfive.recorded.2026-11-20",     # shares a date with Word Trio: counts separately
        ns + "connections.2026-11-22.mistakes",
        ns + "premium.playedDates",               # not a source: proves nothing per game
        "acct.other.wordle.recorded.2026-11-20.easy",  # another account: ignored
    ]
    history = [("2026-11-23", "Rare Six")]
    expected = {
        "wordTrio|2026-11-20", "wordTrio|2026-11-21",
        "draftFive|2026-11-20", "groupFour|2026-11-22",
        "rareSix|2026-11-23",
    }
    check(migrate_a(keys, history, ns) == expected, "migration A exact on synthetic history")
    check(migrate_b(keys, history, ns) == expected, "migration B exact on synthetic history")
    print("fixed scenarios: PASS (cap, replay, one-day-five, migration fixture)")


def sweep():
    rng = random.Random(20261202)
    dates = [f"2026-{m:02d}-{d:02d}" for m in (11, 12) for d in range(1, 29)]
    a, b = PoolA(), PoolB()
    ops = 0
    while ops < 5000:
        game = rng.choice(GAMES)
        date = rng.choice(dates)
        if rng.random() < 0.7:
            a.record(game, date)
            b.record(game, date)
        check(a.used == b.used, f"sweep op {ops}: used counts agree")
        check(a.can_play(game, date) == b.can_play(game, date),
              f"sweep op {ops}: canPlay agrees")
        check(a.can_play(game, date, pro=True) and b.can_play(game, date, pro=True),
              f"sweep op {ops}: Pro always plays")
        ops += 1
    # Randomised migration agreement.
    keyspace = []
    for game_prefix in ("wordle", "draftfive", "raresix", "sevenskies"):
        for date in dates[:20]:
            suffix = ".easy" if game_prefix == "wordle" else ""
            keyspace.append(f"acct.r.{game_prefix}.recorded.{date}{suffix}")
    for date in dates[:20]:
        keyspace.append(f"acct.r.connections.{date}.solved")
    names = ["Word Trio Easy", "Word Trio Hard", "Group Four",
             "Group Four Pro", "Draft Five", "Rare Six", "Seven Skies"]
    for trial in range(300):
        keys = rng.sample(keyspace, rng.randrange(0, 25))
        history = [(rng.choice(dates), rng.choice(names))
                   for _ in range(rng.randrange(0, 8))]
        check(migrate_a(keys, history, "acct.r.") == migrate_b(keys, history, "acct.r."),
              f"migration trial {trial}: engines agree")
    print(f"sweep: PASS (5,000 record/query ops + 300 migration trials, engines agree)")


def main():
    fixed_scenarios()
    sweep()
    print("RESULT: PASS — free-games model: 20-game cap keyed on (game, date), "
          "replays free, migration exact")
    return 0


if __name__ == "__main__":
    sys.exit(main())
