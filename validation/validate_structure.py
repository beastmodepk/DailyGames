import json, os, re, sys, plistlib
import xml.etree.ElementTree as ET
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
pbx_path = os.path.join(ROOT, "DailyGames.xcodeproj/project.pbxproj")
pbx = open(pbx_path).read()
results = []
def check(name, ok, detail=""):
    results.append((name, ok, detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name}  {detail}")

# 1. conflict markers anywhere
bad = []
for dirpath, dirs, files in os.walk(ROOT):
    if ".git" in dirpath: continue
    dirs[:] = [d for d in dirs if d != ".git"]
    for f in files:
        p = os.path.join(dirpath, f)
        try: t = open(p, encoding="utf-8", errors="strict").read()
        except Exception: continue
        markers = ("<" * 7, ">" * 7, "\n" + "=" * 7 + "\n")
        if any(m in t for m in markers):
            bad.append(p)
check("no conflict markers", not bad, str(bad))

# 2. pbxproj object definitions: ID followed by optional comment then '= {'
defs = re.findall(r"^\t\t([0-9A-F]{24})(?: /\*[^*]*\*/)? = \{", pbx, re.M)
defcount = Counter(defs)
dups = {k: v for k, v in defcount.items() if v > 1}
check("pbxproj: every object defined exactly once (duplicate-definition check)",
      not dups, f"{len(defs)} definitions, {len(defcount)} unique, dups={dups}")

# 3. dangling references: every 24-hex token used must be defined.
# rootObject and section ids are definitions; remoteGlobalIDString must resolve too.
tokens = set(re.findall(r"\b([0-9A-F]{24})\b", pbx))
dangling = tokens - set(defcount)
check("pbxproj: no dangling references", not dangling, f"{len(tokens)} distinct ids referenced, dangling={dangling}")

# 4. balanced braces/parens in pbxproj (comments stripped not needed: ids/comments balanced too)
check("pbxproj: balanced braces", pbx.count("{") == pbx.count("}"), f"{{={pbx.count('{')} }}={pbx.count('}')}")
check("pbxproj: balanced parens", pbx.count("(") == pbx.count(")"), f"(={pbx.count('(')} )={pbx.count(')')}")

# 4b. pbxproj: full grammar parse (OpenStep plist). The regex/count checks
# above cannot see a missing ';' — balanced braces still balance — which is
# exactly how the 2026-12-01 Release breakage shipped (six object definitions
# lost their terminating ';' and xcodebuild rejected the project as damaged).
# This recursive-descent parse enforces the real grammar: every dict entry
# must end with ';', every array entry with ','.
def _pbx_tokens(text):
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c in " \t\r\n":
            i += 1; continue
        if text.startswith("//", i):
            j = text.find("\n", i); i = n if j < 0 else j + 1; continue
        if text.startswith("/*", i):
            j = text.find("*/", i + 2)
            if j < 0: raise ValueError(f"unterminated comment at offset {i}")
            i = j + 2; continue
        if c in "{}()=;,":
            yield c; i += 1; continue
        if c == '"':
            j = i + 1
            while j < n and text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            if j >= n: raise ValueError(f"unterminated string at offset {i}")
            yield text[i:j + 1]; i = j + 1; continue
        j = i
        while j < n and text[j] not in " \t\r\n{}()=;,\"":
            if text.startswith("/*", j) or text.startswith("//", j): break
            j += 1
        if j == i: raise ValueError(f"unexpected character {text[j]!r} at offset {j}")
        yield text[i:j]; i = j

def _pbx_parse(text):
    toks = list(_pbx_tokens(text)); pos = [0]
    def peek():
        return toks[pos[0]] if pos[0] < len(toks) else None
    def take():
        t = peek(); pos[0] += 1; return t
    def value():
        t = peek()
        if t == "{":
            take()
            while peek() != "}":
                if peek() is None: raise ValueError("EOF inside dict")
                k = take()
                if k in "{}()=;,": raise ValueError(f"bad dict key {k!r}")
                if take() != "=": raise ValueError(f"expected '=' after key {k!r}")
                value()
                if take() != ";": raise ValueError(f"missing ';' after value for key {k!r}")
            take()
        elif t == "(":
            take()
            while peek() != ")":
                if peek() is None: raise ValueError("EOF inside array")
                value()
                if take() != ",": raise ValueError("missing ',' in array")
            take()
        elif t is None or t in "{}()=;,":
            raise ValueError(f"unexpected token {t!r}")
        else:
            take()
    value()
    if pos[0] != len(toks): raise ValueError("trailing tokens after root object")

try:
    _pbx_parse(pbx)
    check("pbxproj: full grammar parse (OpenStep plist)", True, "parses clean")
except Exception as e:
    check("pbxproj: full grammar parse (OpenStep plist)", False, str(e))

# 5. group children are pure references (no '= {' on a child line)
child_lines = re.findall(r"^\t\t\t\t([0-9A-F]{24}) /\*[^*]*\*/,", pbx, re.M)
inline_defs_in_groups = [c for c in child_lines if re.search(rf"^\t\t\t\t{c}[^\n]*= \{{", pbx, re.M)]
check("pbxproj: group listings hold references only", not inline_defs_in_groups, f"{len(child_lines)} child entries")

# 6. referenced files exist on disk
refs = re.findall(r"([0-9A-F]{24}) /\* ([^*]+) \*/ = \{isa = PBXFileReference;[^}]*path = ([^;]+); sourceTree = ([^;]+);", pbx)
missing = []
for rid, name, path, tree in refs:
    if tree.strip() == "BUILT_PRODUCTS_DIR":
        continue
    # figure folder from group path: app files under DailyGames/, tests under DailyGamesTests/
    cands = [os.path.join(ROOT, "DailyGames", path), os.path.join(ROOT, "DailyGamesTests", path),
             os.path.join(ROOT, "DailyGamesWidget", path)]
    if not any(os.path.exists(c) for c in cands):
        missing.append((name, path))
check("pbxproj: every referenced file exists on disk", not missing, f"{len(refs)} file refs, missing={missing}")

# 7. swift file set in project == on disk
proj_swift = sorted({name for _, name, path, tree in refs if name.endswith(".swift")})
disk_swift = []
for dirpath, dirs, files in os.walk(ROOT):
    dirs[:] = [d for d in dirs if d not in (".git",)]
    for f in files:
        if f.endswith(".swift"):
            disk_swift.append(f)
disk_swift = sorted(set(disk_swift))
check("swift file set in project == on disk", proj_swift == disk_swift, f"project={proj_swift} disk={disk_swift}")

# 8. swift brace/paren/bracket balance per file (naive; string literals reviewed if a file fails)
imb = []
for dirpath, dirs, files in os.walk(ROOT):
    dirs[:] = [d for d in dirs if d != ".git"]
    for f in files:
        if f.endswith(".swift"):
            t = open(os.path.join(dirpath, f)).read()
            for a, b in [("{","}"),("(",")"),("[","]")]:
                if t.count(a) != t.count(b):
                    imb.append((f, a, t.count(a), b, t.count(b)))
check("swift files: brace/paren/bracket balance", not imb, str(imb))

# 9. Info.plist parses and contains required usage descriptions
with open(os.path.join(ROOT, "DailyGames/Info.plist"), "rb") as fh:
    info = plistlib.load(fh)
check("Info.plist parses (plistlib)", True, f"{len(info)} keys")
check("Info.plist: stale mic/speech usage strings REMOVED (App Store readiness, 2026-12-04: SpeechRecognizer.swift is an empty shell and no code path requests the mic or speech recognition — App Review must not ask why a word game wants the mic)", "NSMicrophoneUsageDescription" not in info and "NSSpeechRecognitionUsageDescription" not in info, "")

# 10. asset catalog JSON parses
json_files = []
for dirpath, dirs, files in os.walk(os.path.join(ROOT, "DailyGames/Assets.xcassets")):
    for f in files:
        if f == "Contents.json":
            p = os.path.join(dirpath, f)
            json.load(open(p)); json_files.append(p)
check("asset catalog Contents.json files parse as JSON", True, f"{len(json_files)} files")

# 11. scheme XML parses and its BlueprintIdentifiers exist in pbxproj
scheme = open(os.path.join(ROOT, "DailyGames.xcodeproj/xcshareddata/xcschemes/DailyGames.xcscheme")).read()
ET.fromstring(scheme)
blueprints = set(re.findall(r'BlueprintIdentifier = "([0-9A-F]{24})"', scheme))
check("scheme XML parses; blueprint ids defined in pbxproj", blueprints <= set(defcount) and len(blueprints) == 3, f"blueprints={blueprints}")
check("scheme has Testables for DailyGamesTests", "DailyGamesTests.xctest" in scheme and "<Testables>" in scheme, "")

# 12. CI workflow sanity
wf = open(os.path.join(ROOT, ".github/workflows/build.yml")).read()
check("CI workflow: macos runner + xcodebuild + signing disabled",
      "runs-on: xcode-27" in wf and "xcodebuild build" in wf and "CODE_SIGNING_ALLOWED=NO" in wf, "")
check("CI workflows: Xcode 27.2 pinned + iOS 27 SDK proven (90725)",
      'xcode-version: "27.2"' in wf and "show-sdk-version" in wf
      and 'xcode-version: "27.2"' in open(os.path.join(ROOT, ".github/workflows/release.yml")).read()
      and "runs-on: xcode-27" in open(os.path.join(ROOT, ".github/workflows/release.yml")).read()
      and "vtool -show-build" in open(os.path.join(ROOT, ".github/workflows/release.yml")).read(), "")

# 13. build settings spot checks
for token in ["IPHONEOS_DEPLOYMENT_TARGET = 17.0", "PRODUCT_BUNDLE_IDENTIFIER = com.parthey.dailygames;",
              "INFOPLIST_FILE = DailyGames/Info.plist;", "GENERATE_INFOPLIST_FILE = NO;",
              "TARGETED_DEVICE_FAMILY = 1;", "TEST_HOST"]:
    check(f"build setting present: {token.split('=')[0].strip()}", token in pbx, "")

# 14. word data: EXACT token audit of the space-joined word strings.
# Parse the Swift string literals exactly as the compiler concatenates
# them (+ inserts NOTHING between literals), split on spaces, and compare
# whole TOKENS — never substrings. (Build 111 shipped literals whose
# missing trailing spaces merged boundary words into 10-letter tokens —
# HEART+HEAST=HEARTHEAST — destroying 1,732 dictionary words and 37
# answer-bank words while substring checks kept passing.)
def exact_tokens(path, start_marker, end_marker):
    t = open(path).read()
    s = t.index(start_marker); e = t.index(end_marker, s)
    lits = re.findall(r'"((?:[^"\\]|\\.)*)"', t[s:e])
    return "".join(lits).split(" "), lits

dict_src = open(os.path.join(ROOT, "DailyGames/WordDictionary.swift")).read()
rw = dict_src.index("static let rawWords")
q1 = dict_src.index('"""', rw) + 3
q2 = dict_src.index('"""', q1)
dict_content = dict_src[q1:q2]
dict_region = dict_src[rw:q2]
# Swift strips the closing delimiter's indentation (8 spaces) per line.
dict_lines = [l[8:] if l.startswith("        ") else l for l in dict_content.split("\n")]
dict_tokens = " ".join(dict_lines).split()
dict_set = set(dict_tokens)
check("word dictionary: stored as ONE multiline literal (no + chain — merges impossible)",
      '" +' not in dict_region and "split(whereSeparator" in dict_src, "")
check("word dictionary: exactly 21,664 unique tokens, all 5 letters",
      len(dict_tokens) == 21664 and len(dict_set) == 21664 and all(len(t) == 5 for t in dict_tokens),
      f"tokens={len(dict_tokens)} unique={len(dict_set)}")
must_pass = "EARTH TREAD AUDIO HEART WORLD PLANT BRAVE WATER HOUSE LIGHT SOUND POINT THING STORY LEARN WRITE SPEAK WATCH YOUNG CLEAN DIRTY HAPPY QUICK MOIST CRANE SLATE ADIEU".split()
check("word dictionary: all 27 must-pass words present as whole tokens",
      all(w in dict_set for w in must_pass),
      f"missing={[w for w in must_pass if w not in dict_set]}")

wg_text = open(os.path.join(ROOT, "DailyGames/WordGame.swift")).read()
all_answers = set()
banks_ok = True; bank_detail = []
for raw, letn, exp in [("easyAnswersRaw", "easyAnswers", 300),
                       ("mediumAnswersRaw", "mediumAnswers", 300),
                       ("hardAnswersRaw", "hardAnswers", 200)]:
    s = wg_text.index(f"private static let {raw}"); e = wg_text.index(f"\n    static let {letn}:", s)
    lits = re.findall(r'"((?:[^"\\]|\\.)*)"', wg_text[s:e])
    toks = "".join(lits).split(" ")
    all_answers |= set(toks)
    ok = (len(toks) == exp and len(set(toks)) == exp and all(len(x) == 5 for x in toks)
          and all(l.endswith(" ") for l in lits[:-1]))
    banks_ok = banks_ok and ok
    bank_detail.append(f"{raw}={len(toks)}")
check("answer banks: exact token counts 300/300/200, all 5 letters, boundaries safe",
      banks_ok, ", ".join(bank_detail))
check("answer banks: every answer is a dictionary token",
      all_answers <= dict_set,
      f"missing={sorted(a for a in all_answers if a not in dict_set)[:10]}")

# 15. typed-answer game banks (Draft Five): EXACT token
# audit of the compact bank strings embedded in the Swift sources.
# Format: ("Name", "Canonical~points~alias1,alias2|Canonical~points|...")
# — parsed field-by-field and compared whole-token, never substring.
# The banks are embedded verbatim from the Muse testbed's exported
# bank files (~/workspace/word-games-banks/), so the audit also pins
# the cross-platform reference points Muse verified live.
# (Rare Six's banks are audited in section 15c below: Rare Six is
# the timed prompt game — it took over the format and banks of
# the removed Rare Seven with six prompts a day. Seven Skies,
# which keeps the deepcuts slot, is checked via the
# seeded-schedule parity fixtures in section 15b.)
import unicodedata
def norm_token(s):
    s = s.lower()
    s = "".join(ch for ch in s if ch.isalnum() or ch == " ")
    return " ".join(s.split())

def parse_answer_bank(raw):
    entries = []
    for entry in raw.split("|"):
        parts = entry.split("~")
        entries.append({
            "answer": parts[0],
            "tier": int(parts[1]),
            "aliases": parts[2].split(",") if len(parts) > 2 else [],
        })
    return entries

def load_game_banks(filename):
    t = open(os.path.join(ROOT, "DailyGames", filename)).read()
    return [(name, parse_answer_bank(raw)) for name, raw in
            re.findall(r'^\s+\("(.*?)", "(.*?)"\),$', t, re.M)]

TIERS = {10, 25, 40, 60, 85, 100}

df_banks = load_game_banks("DraftFiveGame.swift")
df_expected = {10: 8, 25: 8, 40: 8, 60: 7, 85: 6, 100: 5}
df_ok = len(df_banks) == 14
df_detail = []
for name, bank in df_banks:
    dist = Counter(a["tier"] for a in bank)
    tiers_in_order = [a["tier"] for a in bank]
    ok = (len(bank) == 42 and all(dist[t] == n for t, n in df_expected.items())
          and tiers_in_order == sorted(tiers_in_order)
          and all(a["tier"] in TIERS and a["answer"] for a in bank))
    df_ok = df_ok and ok
    df_detail.append(f"{len(bank)}")
check("Draft Five banks: 14 categories x 42 answers (expanded, Item 8), tiers [10x8 25x8 40x8 60x7 85x6 100x5], most-obvious first (tiers non-decreasing)",
      df_ok, f"counts={df_detail}")

def banks_clean(banks):
    for name, bank in banks:
        seen = set()
        for a in bank:
            canon = norm_token(a["answer"])
            if canon in seen: return False, f"{name}: duplicate {a['answer']}"
            seen.add(canon)
        for a in bank:
            for alias in a["aliases"]:
                na = norm_token(alias)
                if na in seen and na != norm_token(a["answer"]):
                    return False, f"{name}: alias collision {alias}"
                seen.add(na)
    return True, ""

df_clean, df_clean_detail = banks_clean(df_banks)
check("Draft Five banks: no duplicate canonical answers, no alias collisions (normalised)",
      df_clean, df_clean_detail)

# Cross-platform reference point (verified live against the Muse
# testbed for 2026-11-30, dayNumber 20787, 20787 % 14 == 11): the
# Draft category at index 11 is "Board games" and its most obvious
# answer — the House's opening pick — is "Monopoly".
ref_ok = (len(df_banks) == 14 and df_banks[11][0] == "Board games"
          and df_banks[11][1][0]["answer"] == "Monopoly")
check("new-game banks: cross-platform reference point (index 11 = Board games / Monopoly)",
      ref_ok, "")

# 15b. Seven Skies (replaces Rare Seven): the question game is fully
# removed (no RareSevenGame.swift, no RareSevenData / DEEP_CUTS
# references anywhere in the app sources); the flying game is
# present with the documented seeded generator (LCG constants +
# special tier multiset); the internal slot id stays "rareSeven"
# (OptionalGame case, DailyStatus id) while the display name is
# "Seven Skies"; and the schedule fixtures embedded in the Swift
# unit tests match THIS validator's own reference generator exactly
# (the same fixtures pin the Muse TS generator — three-way parity).
skies_path = os.path.join(ROOT, "DailyGames", "SevenSkiesGame.swift")
skies_src = open(skies_path).read() if os.path.exists(skies_path) else ""
check("Seven Skies: game file present, Rare Seven game file removed",
      bool(skies_src) and not os.path.exists(os.path.join(ROOT, "DailyGames", "RareSevenGame.swift")),
      "")
all_swift = ""
for fn in os.listdir(os.path.join(ROOT, "DailyGames")):
    if fn.endswith(".swift"):
        all_swift += open(os.path.join(ROOT, "DailyGames", fn)).read()
check("Seven Skies: no RareSevenData / RareSevenView / RareSevenProgress / rareAnswers / DEEP_CUTS references in app sources (Rare Seven fully removed)",
      "RareSevenData" not in all_swift and "DEEP_CUTS" not in all_swift
      and "RareSevenView" not in all_swift and "RareSevenProgress" not in all_swift
      and "rareAnswers" not in all_swift,
      "")
check("Seven Skies: seeded generator present (LCG 1664525/1013904223, special multiset, 600 ds flight)",
      "1664525" in skies_src and "1013904223" in skies_src
      and "[40, 40, 60, 60, 85, 85, 100]" in skies_src
      and "flightDs = 600" in skies_src,
      "")
content_src = open(os.path.join(ROOT, "DailyGames", "ContentView.swift")).read()
access_src = open(os.path.join(ROOT, "DailyGames", "GameAccess.swift")).read()
daily_src = open(os.path.join(ROOT, "DailyGames", "DailyStatus.swift")).read()
check("Seven Skies: display name updated, internal id 'rareSeven' stable (tab, Profile, widget status)",
      'Label("Seven Skies", systemImage: "airplane")' in content_src
      and 'case .rareSeven: return "Seven Skies"' in access_src
      and 'id: "rareSeven", title: "Seven Skies"' in daily_src
      and "SevenSkiesProgress.hasRecordedFlight" in daily_src,
      "")

def skies_generate(day_number):
    state = day_number & 0xFFFFFFFF
    def rand_below(n):
        nonlocal state
        state = (1664525 * state + 1013904223) & 0xFFFFFFFF
        return state % n
    tiers = [40, 40, 60, 60, 85, 85, 100]
    for i in range(6, 0, -1):
        j = rand_below(i + 1)
        tiers[i], tiers[j] = tiers[j], tiers[i]
    specials = []
    for k in range(7):
        specials.append((60 + k * 75 + rand_below(60), tiers[k], rand_below(5), "S"))
    commons = []
    t = 10
    while t < 590:
        tier = 25 if rand_below(4) == 0 else 10
        lane = rand_below(5)
        commons.append((t, tier, lane, "C"))
        t += 8 + rand_below(9)
    spec_keys = {(s[0], s[2]) for s in specials}
    out = list(specials)
    for (t, tier, lane, k) in commons:
        if (t, lane) in spec_keys:
            lane = (lane + 1) % 5
        out.append((t, tier, lane, k))
    out.sort(key=lambda e: (e[0], 0 if e[3] == "S" else 1))
    return ",".join(f"{t}-{tier}-{lane}-{k}" for t, tier, lane, k in out)

tests_src = open(os.path.join(ROOT, "DailyGamesTests", "DailyGamesTests.swift")).read()
fixture_days = [20787, 20788, 20812]
fixtures_ok = True
for day in fixture_days:
    expected = skies_generate(day)
    if expected not in tests_src:
        fixtures_ok = False
check("Seven Skies: Swift-test schedule fixtures match the reference generator (3 dates, three-way parity)",
      fixtures_ok and "testSevenSkiesScheduleFixtures" in tests_src
      and "testSevenSkiesRecordingRule" in tests_src,
      "")
# On-device failure (2026-12-01, Build 271): the flight rendered one
# frozen frame — timer pinned at 60s, drags did nothing — because the
# engine (an ObservableObject in the parent's plain @State) was never
# OBSERVED, so its @Published ticks invalidated nothing. The flight
# now lives in SevenSkiesFlightView with @ObservedObject, the drag
# gesture sits on the canvas with a full-rectangle content shape,
# and the canvas fills the space the compressed header leaves it
# (no fixed 380pt height).
check("Seven Skies: flight view OBSERVES the engine (@ObservedObject) so ticks re-render the canvas",
      "struct SevenSkiesFlightView: View" in skies_src
      and "@ObservedObject var engine: SevenSkiesEngine" in skies_src,
      "")
check("Seven Skies: drag gesture wired to the sky canvas (full-rect content shape, zero minimum distance)",
      ".contentShape(Rectangle())" in skies_src
      and "DragGesture(minimumDistance: 0)" in skies_src
      and "engine.targetY" in skies_src,
      "")
check("Seven Skies: sky canvas fills the available height (no fixed 380pt frame)",
      ".frame(height: 380)" not in skies_src
      and ".frame(maxWidth: .infinity, maxHeight: .infinity)" in skies_src,
      "")
# FULL SCREEN (user, three asks, final 2026-12-02): the sky is
# full-bleed in every state — the scaffold does NOT pad this tab
# (ContentView hands the view its insets instead), the flight
# view ignores the safe area, the canvas has NO rounded-card
# clip or border stroke, and the title/pager/HUD are overlays.
check("Seven Skies FULL SCREEN: scaffold leaves the tab unpadded (insets handed to the view); flight view ignores safe area; no card clip/frame on the canvas",
      "SevenSkiesView(selectedDate: $selectedDate," in content_src
      and "safeTopInset: resolvedSafeTop(geometryTop: proxy.safeAreaInsets.top)" in content_src
      and "SevenSkiesView(selectedDate: $selectedDate)\n                        .padding(.top" not in content_src
      and ".ignoresSafeArea()" in skies_src
      and "clipShape(RoundedRectangle" not in skies_src
      and 'Text("✈️")' not in skies_src,
      "")
check("Seven Skies HUD: mono readouts (SCORE / STAGE left, TIME countdown + BEST right) are chips overlaid on the sky; pager hidden in flight (flight view has no DatePagerView)",
      'hudChip("SCORE \\(engine.score)")' in skies_src
      and 'hudChip("BEST \\(max(personalBest, engine.score))")' in skies_src
      and "private var hud: some View" in skies_src
      and "DatePagerView" not in skies_src.split("struct SevenSkiesFlightView")[1],
      "")
# Storm = HAZARD (user, 2026-12-02: "make the storm cloud lose
# points not add"): a tier-60 contact is a HIT, never a catch —
# it lands in the engine's stormHits (never `caught`, never the
# recorded flight's caughtIndices), costs stormPenalty = 25 in
# BOTH the live score and the recorded total (one formula,
# floored at 0), keeps its turbulence wobble, floats a red −25,
# and wears a big dark menacing look. The flight record carries
# the hit count with a legacy-safe decode (pre-hazard flights
# have no stormHits key and read as 0).
check("Seven Skies: storm cells are HAZARDS — hit subtracts 25 floored at 0, never a catch, turbulence kept, menacing dark look, legacy-safe flight record",
      "stormHits.append(idx)" in skies_src
      and "turbulenceUntilDs = elapsedDs + 6" in skies_src
      and "static let stormPenalty = 25" in skies_src
      and "max(0, gross - Self.stormPenalty * stormHits)" in skies_src
      and "stormHits: stormHits.count" in skies_src
      and "decodeIfPresent(Int.self, forKey: .stormHits) ?? 0" in skies_src
      and "Color(red: 0.16, green: 0.19, blue: 0.26)" in skies_src
      and "testSevenSkiesStormHazard" in tests_src,
      "")
# The end screen's Rare catches % excludes storms from BOTH
# sides (they are hazards now, not rare catches).
check("Seven Skies: Rare catches % excludes storm cells from numerator AND denominator",
      "sched.filter { $0.tier >= 40 && $0.tier != 60 }" in skies_src
      and "flight.caughtIndices.filter { sched[$0].tier >= 40 && sched[$0].tier != 60 }" in skies_src,
      "")
# Bring back the plane (user, Build 411): the sprite was drawn
# every frame but READ as gone — white fuselage + pale metal +
# a 0.65-strength outline over a pale sky gradient is no
# contrast at stage 0. The sprite now carries a slate drop
# shadow, deepened metal, a full-strength outline and a 1.2x
# scale; it is drawn LAST in the flight canvas (over the
# phenomena); and a rasterising unit test counts real non-sky
# pixels for every stage — rendering is proven, not presumed.
_flight_blk = skies_src.split("struct SevenSkiesFlightView")[1]
check("Seven Skies: the plane actually renders — drop shadow + deepened metal + full outline on the LARGER sprite (1.55x, red fin), drawn last in the flight canvas, rasterising pixel-count unit test for all stages",
      "shadow.fill(fuselage, with: .color(slate.opacity(0.22)))" in skies_src
      and "Color(red: 0.42, green: 0.55, blue: 0.66)" in skies_src
      and "ctx.stroke(fuselage, with: .color(slate), lineWidth: 1.6)" in skies_src
      and "ctx.scaleBy(x: 1.55, y: 1.55)" in skies_src
      and _flight_blk.index("drawPhenomenon(&context, p, center:")
          < _flight_blk.index("PlaneSprite.draw(&context, center: planePoint")
      and "testSevenSkiesPlaneActuallyRenders" in tests_src
      and "ImageRenderer" in tests_src,
      "")
# Drawn plane + progression + personal best (user, 2026-12-02):
# PlaneSprite replaces the emoji; the 6-stage ladder (SCORE ->
# stage -> speed x1.0..x1.5 — per 100 points since the user's
# same-day rework, replacing the per-grab ladder) drives the
# engine clock only; crossing a threshold mid-flight fires the
# stage-up flourish; the personal best is recomputed from the
# recorded-flight store.
check("Seven Skies: drawn PlaneSprite (banking, ladder stages) + per-100-points SevenSkiesProgression drives the engine clock + stage-up flourish; schedule untouched",
      "enum PlaneSprite" in skies_src
      and "PlaneSprite.draw(&context" in skies_src
      and "enum SevenSkiesProgression" in skies_src
      and "static func stage(forScore score: Int) -> Int" in skies_src
      and "stage(forGrabs" not in skies_src
      and "elapsedDs += dt * 10 * speedMultiplier" in skies_src
      and "stageUpUntilDs" in skies_src
      and "STAGE UP!" in skies_src
      and "testSevenSkiesProgressionPerHundred" in tests_src,
      "")
check("Seven Skies: personal best from the recorded-flight store, shown on ready/results + HUD, new-best history row",
      "static func personalBest() -> Int" in skies_src
      and "SevenSkiesProgress.personalBest()" in skies_src
      and '"New personal best — \\(total) pts"' in skies_src
      and "Your best flight: \\(personalBest) pts" in skies_src
      and "testSevenSkiesPersonalBest" in tests_src,
      "")

# 16. home-screen widget (Item 7): the extension target exists in
# the project and is embedded in the app; both sides carry the App
# Group entitlement; the deep-link scheme is registered; the
# widget's own files are on disk; the scheme builds the widget.
pbx = open(os.path.join(ROOT, "DailyGames.xcodeproj", "project.pbxproj")).read()
check("widget: DailyGamesWidget app-extension target exists in the project",
      "DailyGamesWidget" in pbx and "com.apple.product-type.app-extension" in pbx
      and "com.parthey.dailygames.widget" in pbx, "")
check("widget: app target embeds the extension (Embed App Extensions phase + dependency)",
      "Embed App Extensions" in pbx and "dstSubfolderSpec = 13" in pbx
      and "DailyGamesWidget.appex in Embed App Extensions" in pbx, "")
app_ent = open(os.path.join(ROOT, "DailyGames", "DailyGames.entitlements")).read()
wgt_ent_path = os.path.join(ROOT, "DailyGamesWidget", "DailyGamesWidget.entitlements")
wgt_ent = open(wgt_ent_path).read() if os.path.exists(wgt_ent_path) else ""
check("widget: App Group group.com.parthey.dailygames in BOTH app and widget entitlements",
      "group.com.parthey.dailygames" in app_ent and "group.com.parthey.dailygames" in wgt_ent, "")
info_plist = open(os.path.join(ROOT, "DailyGames", "Info.plist")).read()
scheme_xml = open(os.path.join(ROOT, "DailyGames.xcodeproj", "xcshareddata",
                                 "xcschemes", "DailyGames.xcscheme")).read()
check("widget: wordgames URL scheme registered, widget files on disk, scheme builds the widget",
      "<string>wordgames</string>" in info_plist
      and os.path.exists(os.path.join(ROOT, "DailyGamesWidget", "DailyGamesWidget.swift"))
      and os.path.exists(os.path.join(ROOT, "DailyGamesWidget", "Info.plist"))
      and "DailyGamesWidget.appex" in scheme_xml, "")

# 17. Pro content (Item C): the Word Trio Pro Hard bank, ported
# verbatim from the Muse testbed (server/src/progames.ts), audited
# exactly, token by token. Group Four's decoy puzzles used to be
# audited here as the Pro set; since 2026-12-02 they are THE
# standard Group Four set and are audited from ConnectionsGame.swift
# (the same exact audits, on the daily set).
pro_src = open(os.path.join(ROOT, "DailyGames", "ProGames.swift")).read()
conn_audit_src = open(os.path.join(ROOT, "DailyGames", "ConnectionsGame.swift")).read()

def swift_string_block(src, marker):
    s = src.index(marker)
    e = src.index("\n    ]", s)
    return re.findall(r'"((?:[^"\\]|\\.)*)"', src[s:e])

pro_raw = swift_string_block(conn_audit_src, "private static let raw: [String]")
pro_puzzles = []
for line in pro_raw:
    groups = []
    for part in line.split("|"):
        cat, words = part.split(":", 1)
        groups.append((cat, words.split(",")))
    pro_puzzles.append(groups)
pro_ok = len(pro_puzzles) == 14
pro_detail = []
for groups in pro_puzzles:
    words = [w for _, ws in groups for w in ws]
    ok = (len(groups) == 4 and all(len(ws) == 4 for _, ws in groups)
          and len(words) == 16 and len({w.lower() for w in words}) == 16)
    pro_ok = pro_ok and ok
    pro_detail.append(f"{len(words)}")
check("Group Four puzzles (the decoy set, now the daily set): 14 puzzles x 4 groups x 4 words, 16 unique words each",
      pro_ok, f"counts={pro_detail}")

decoy_raw = swift_string_block(conn_audit_src, "private static let decoyRaw: [String]")
decoy_ok = len(decoy_raw) == 14 and len(pro_puzzles) == 14
decoy_detail = ""
for groups, line in zip(pro_puzzles, decoy_raw):
    entries = [tuple(e.split("~")) for e in line.split("|")]
    if len(entries) != 2:
        decoy_ok = False; decoy_detail = f"expected 2 decoys, got {len(entries)}"; break
    final_cat, final_words = groups[3]
    cats = {c: ws for c, ws in groups}
    for word, home, mimic in entries:
        if not (word in final_words and home == final_cat
                and mimic in cats and mimic != final_cat
                and word not in cats[mimic]):
            decoy_ok = False
            decoy_detail = f"decoy {word}: home={home} final={final_cat} mimic={mimic}"
            break
check("Group Four decoys: exactly 2 per puzzle, each in the final group, home = final category, mimic present and not containing it",
      decoy_ok, decoy_detail)

ph_s = pro_src.index("enum ProHardBank")
ph_e = pro_src.index("static let answers", ph_s)
ph_lits = re.findall(r'"((?:[^"\\]|\\.)*)"', pro_src[ph_s:ph_e])
ph_tokens = "".join(ph_lits).split(" ")
ph_set = set(ph_tokens)
hard_s = wg_text.index("private static let hardAnswersRaw")
hard_e = wg_text.index("\n    static let hardAnswers:", hard_s)
hard_lits = re.findall(r'"((?:[^"\\]|\\.)*)"', wg_text[hard_s:hard_e])
hard_set = set("".join(hard_lits).split(" "))
dropped = {"XYLEM", "IVORY", "MYRRH", "VODKA", "AXIAL"}
check("Pro Hard bank: exactly 195 unique 5-letter words, all dictionary tokens, subset of the standard Hard bank, dropped five absent",
      len(ph_tokens) == 195 and len(ph_set) == 195
      and all(len(w) == 5 for w in ph_tokens)
      and ph_set <= dict_set and ph_set <= hard_set
      and not (ph_set & dropped),
      f"tokens={len(ph_tokens)} unique={len(ph_set)}")

def has_twin(word, dictionary):
    for i in range(5):
        for ch in "ABCDEFGHIJKLMNOPQRSTUVWXYZ":
            if ch != word[i] and word[:i] + ch + word[i + 1:] in dictionary:
                return True
    return False

twinless = [w for w in ph_tokens if not has_twin(w, dict_set)]
check("Pro Hard bank: every word has at least one one-letter twin in the dictionary",
      not twinless, f"twinless={twinless[:10]}")

# Daily-selection parity with the Muse testbed: same bank order and
# the same formula abs(dayNumber * 31 + 202) % 195. For 2026-11-30
# (dayNumber 20787) Muse deals MAGNA.
parity_idx = abs(20787 * 31 + 202) % 195
check("Pro Hard selection parity: bank order anchors (JAZZY first, AVIAN last); 2026-11-30 deals MAGNA",
      len(ph_tokens) == 195 and ph_tokens[0] == "JAZZY" and ph_tokens[-1] == "AVIAN"
      and ph_tokens[parity_idx] == "MAGNA",
      f"idx={parity_idx} word={ph_tokens[parity_idx] if len(ph_tokens) == 195 else None}")

conn_src = open(os.path.join(ROOT, "DailyGames", "ConnectionsGame.swift")).read()
wordle_src = open(os.path.join(ROOT, "DailyGames", "WordleView.swift")).read()
check("Pro wiring: Word Trio Pro Hard keeps the in-context blocked view (perks card + blocked board, purchase via the ProStore seam — the test-purchase seam is GONE); Group Four's decoy set is the standard game — NO selector, NO blocked board, NO Pro gate on it",
      "ProPerksCard" in wordle_src and "blockedBoard" in wordle_src
      and "ProHardBank.dailyWord" in wordle_src
      and "buyProTestPurchase" not in wordle_src
      and "ConnectionsPuzzles.daily" in conn_src
      and "ProPerksCard" not in conn_src and "blockedBoard" not in conn_src
      and "proMode" not in conn_src and "modeToggle" not in conn_src
      and 'Text("Normal")' not in conn_src,
      "")
pro_src_early = open(os.path.join(ROOT, "DailyGames", "ProGames.swift")).read()
check("Group Four fold: the decoy tables live in ConnectionsPuzzles (raw + decoyRaw, exactly 2 decoys per puzzle), the Pro types are gone from ProGames.swift, progress uses the clean-break connections2 keys",
      "private static let raw: [String]" in conn_src
      and "private static let decoyRaw: [String]" in conn_src
      and "connections2." in conn_src
      and "ProConnectionsPuzzles" not in pro_src_early and "ProConnectionsProgress" not in pro_src_early
      and "ProConnections" not in conn_src,
      "")
pro_src = open(os.path.join(ROOT, "DailyGames", "ProGames.swift")).read()
check("Pro perks card: real perks listed verbatim (decoy advertising bullets REMOVED 2026-12-02 — copy only, variants stay playable) + upgrade pitch",
      all(s in pro_src for s in [
          "Unlimited play in all games after your 20 free games",
          "Draft Five, Rare Six and Seven Skies included",
          "One single fee — $2.99/year, everything covered",
          "Upgrade to Pro to use it"])
      and "Group Four Hard puzzles with decoy words" not in pro_src.split("static let perks = [")[1].split("]")[0]
      and "look-alike twin" not in pro_src.split("static let perks = [")[1].split("]")[0],
      "")

# 15c. Rare Six (the timed prompt game): exact-token bank audit
# against the exported bank file (Muse / iOS / JSON are
# token-identical), the audited bank fixes, and the wiring
# (opt-in case, tab, deep link, widget status row).
import json as _json

def json_bank_list(path, key=None):
    data = _json.load(open(path))
    items = data[key] if key else data
    out = []
    for item in items:
        name = item.get("prompt") or item.get("category")
        out.append((name, [{"answer": a["answer"], "tier": a["tier"],
                            "aliases": a.get("aliases", [])}
                           for a in item["answers"]]))
    return out

BANKS_DIR = os.path.join(os.path.dirname(ROOT), "word-games-banks")

r6_banks = load_game_banks("RareSixGame.swift")
r6_dist = {10: 6, 25: 6, 40: 6, 60: 6, 85: 6, 100: 6}
r6_ok = len(r6_banks) == 66
for name, bank in r6_banks:
    dist = Counter(a["tier"] for a in bank)
    r6_ok = r6_ok and len(bank) == 36 \
        and all(dist[t] == n for t, n in r6_dist.items()) \
        and all(a["tier"] in TIERS and a["answer"] for a in bank)
check("Rare Six banks: 66 prompts x 36 answers, exactly 6 per tier",
      r6_ok, f"counts={[len(b) for _, b in r6_banks]}")
r6_clean, r6_clean_detail = banks_clean(r6_banks)
check("Rare Six banks: no duplicate canonical answers, no alias collisions (normalised)",
      r6_clean, r6_clean_detail)
r6_json = json_bank_list(os.path.join(BANKS_DIR, "rare-six-bank.json"))
check("Rare Six banks: Swift == exported JSON, token for token (order, tiers, aliases)",
      r6_banks == r6_json, "")
fish = dict(r6_banks).get("Name an animal that eats fish", [])
corn = dict(r6_banks).get("Name a food that is made from corn", [])
fish_map = {a["answer"]: a for a in fish}
corn_map = {a["answer"]: a for a in corn}
check("Rare Six audited fixes: Cat @10 in fish-eaters, Eagle absent; Nachos @25 in corn foods, Arepas absent, Corn Flakes carries the Cornflakes alias",
      fish_map.get("Cat", {}).get("tier") == 10
      and not any(a["answer"] == "Eagle" or "Eagle" in a["aliases"] for a in fish)
      and corn_map.get("Nachos", {}).get("tier") == 25
      and not any(a["answer"] == "Arepas" or "Arepas" in a["aliases"] for a in corn)
      and "Cornflakes" in corn_map.get("Corn Flakes", {}).get("aliases", []),
      "")
check("Rare Six bank order anchor: the original 14 keep their indices (index 11 = 'Name a colour someone might paint a bedroom wall') — the deal's parity fixtures are indexed against this order",
      len(r6_banks) == 66 and r6_banks[11][0] == "Name a colour someone might paint a bedroom wall"
      and r6_banks[0][0] == "Name a country where cars drive on the left-hand side of the road", "")

r6_src = open(os.path.join(ROOT, "DailyGames", "RareSixGame.swift")).read()
check("Rare Six wiring: opt-in case (title, timed-game summary, OFF default), tab, deep link, widget status row, own progress keys, 6 prompts / 600 max",
      'case .rareSix: return "Rare Six"' in access_src
      and 'case .rareSix: return "6 prompts a day, 25 seconds each — rarer answers score more."' in access_src
      and 'case .draftFive, .rareSix, .rareSeven, .oddOne, .twinTwo, .rooftopRunner, .stackTower: return false' in access_src
      and 'Label("Rare Six", systemImage: "text.badge.star")' in content_src
      and 'case "rareSix":' in content_src
      and 'id: "rareSix", title: "Rare Six"' in daily_src
      and "RareSixProgress.load" in daily_src
      and "raresix" in r6_src and "promptsPerDay = 6" in r6_src
      and "maxTotal = 600" in r6_src,
      "")
check("Rare Six deal (2026-12-03): seeded block deal — 11-day blocks, FNV-1a 'raresix-block-<b>' seeded shuffle of the whole bank, boundary repair against the previous block, daily indices dealt 6/day; NO sliding window remains; parity fixtures + rolling-window proof in the unit tests",
      "static let blockDays = 11" in r6_src
      and "static func blockPermutation" in r6_src
      and "repairPermutation" in r6_src
      and "static func dailyPromptIndices" in r6_src
      and 'SeededShuffle.fnv1a("raresix-block-\\(b)")' in r6_src
      and "abs(day) % all.count" not in r6_src
      and "func testRareSixDealFixtures" in tests_src
      and "func testRareSixDealNoRepeatWithinTenDays" in tests_src,
      "")

# Answer entry (2026-12-02 rebuild — the user's own direction:
# "add the keyboard on the bottom like Word Trio"). History: the
# system TextField first sat INSIDE each game's ScrollView (focus
# scrolled the content away), then was pinned outside it — but the
# board stayed the column's only flexible element, and the system
# keyboard's avoidance shrink squeezed that ScrollView to ZERO
# height: Build 291's Draft Five showed the entry panel over a
# void, category/House/lineup clipped to nothing. The system
# keyboard is now GONE from both games: entry is the shared
# in-app AnswerKeyboardView (AnswerGames.swift) + AnswerDisplayBar,
# and each screen is one fixed column — prompt/category card
# pinned on top, board in the middle carrying an explicit
# .frame(maxHeight: .infinity), entry pinned at the bottom.
# These checks assert exactly that structure: (a) no TextField /
# @FocusState in either game view, (b) both games use the custom
# keyboard, which itself carries letters + SPACE + backspace +
# submit built from Word Trio's key views, (c) card-above-board
# order. (Draft Five's board later became a fixed-height
# persistent panel with NO ScrollView at all — see the board
# checks below; Rare Six keeps its greedy-height resolved list.)
def swift_block(src, start_marker):
    i = src.index(start_marker)
    ends = [e for e in (src.find(m, i + len(start_marker))
                        for m in ("\n    private ", "\n    // MARK:"))
            if e != -1]
    return src[i:min(ends) if ends else len(src)]

df_src = open(os.path.join(ROOT, "DailyGames", "DraftFiveGame.swift")).read()
kb_src = open(os.path.join(ROOT, "DailyGames", "AnswerGames.swift")).read()
check("Draft Five + Rare Six: NO system text field or focus machinery in either game view (custom keyboard only)",
      "TextField(" not in df_src and "@FocusState" not in df_src
      and "TextField(" not in r6_src and "@FocusState" not in r6_src,
      "")
check("Answer keyboard: shared AnswerKeyboardView + AnswerDisplayBar (Word Trio key views, SPACE row, backspace, submit hook)",
      "struct AnswerKeyboardView: View" in kb_src
      and "@Binding var text: String" in kb_src
      and "WordleKeyView(" in kb_src and "WordleSpecialKeyView(" in kb_src
      and '"SPACE"' in kb_src and '"⌫"' in kb_src
      and "let onSubmit: () -> Void" in kb_src and "submitTitle" in kb_src
      and "struct AnswerDisplayBar: View" in kb_src,
      "")
# ONE keyboard for all three typed games (user, 2026-12-02:
# "Make as same as word trio" — Draft Five's keyboard felt
# different and its submit key didn't read as an ENTER box;
# unified SIZE, user's order 2026-12-03: the LARGE grown
# metrics — 68pt letter rows — are the single standard for
# Word Trio, Draft Five and Rare Six. Twin Two was the fourth
# until its removal on 2026-12-04).
# GameKeyboardView (AnswerGames.swift) owns the only layout —
# VStack 7 / rows 5, 68pt keys, the wide special submit key
# flanking the bottom row — Word Trio renders it with ENTER +
# states + no SPACE row, the answer games reach it through
# the AnswerKeyboardView adapter (own submit labels, SPACE
# row on). No game may build its own rows, and no game may
# size it: the metrics are constants of the component.
wv_src = open(os.path.join(ROOT, "DailyGames", "WordleView.swift")).read()
def swift_struct(src, marker):
    i = src.index(marker)
    ends = [e for e in (src.find(m, i + len(marker))
                        for m in ("\nstruct ", "\n// MARK:"))
            if e != -1]
    return src[i:min(ends) if ends else len(src)]
kb_adapter = swift_struct(kb_src, "struct AnswerKeyboardView: View")
kb_shared = swift_struct(kb_src, "struct GameKeyboardView: View")
check("Shared keyboard: GameKeyboardView is the ONLY keyboard layout; Word Trio and both answer games render it; no bespoke per-game rows remain",
      "struct GameKeyboardView: View" in kb_src
      and "VStack(spacing: 7)" in kb_shared
      and "GameKeyboardView(" in kb_adapter
      and "GameKeyboardView(" in wv_src and 'submitTitle: "ENTER"' in wv_src
      and "showsSpaceRow: false" in wv_src and "showsSpaceRow: true" in kb_adapter
      and "WordleSpecialKeyView(title:" not in wv_src
      and "WordleKeyView(letter:" not in wv_src,
      "")
# The display bar is a readout, not a field (user, 2026-12-02:
# the old bar "still reads as a system text field"): no caret
# rectangle, no system-field chrome — it wears the keys' fill
# family (flat gray, then glass white 6% + hairline; since the
# Dot Matrix redesign, 2026-12-03, a black readout in the ONE
# solid outline on the keyboard pages).
bar_block = kb_src.split("struct AnswerDisplayBar: View")[1]
check("Display bar: no caret, no system-field chrome — a readout strip: black fill in a solid white 0.75 outline (Dot Matrix), pinned as one unit with the keyboard in both games",
      "Rectangle()" not in bar_block
      and "secondarySystemBackground" not in bar_block
      and "strokeBorder(Color.white.opacity(0.75)" in bar_block,
      "")
df_body = swift_block(df_src, "var body: some View {")
df_card = swift_block(df_src, "private var categoryCard")
df_entry = swift_block(df_src, "private var entrySection")
check("Draft Five entry (Pass/Enter swap, user's order 2026-12-02): the ✓ SUBMIT button sits beside the display bar where Pass used to be, and the keyboard's wide bottom-left key reads Pass and carries the pass action; no Pass pill remains beside the bar",
      "AnswerDisplayBar(text: typed" in df_entry
      and "Button { submitPick() }" in df_entry
      and 'Image(systemName: "checkmark")' in df_entry
      and df_entry.index("AnswerDisplayBar(text: typed") < df_entry.index("Button { submitPick() }")
      and 'Button("Pass")' not in df_entry
      and "AnswerKeyboardView(text: $typed" in df_entry
      and 'submitTitle: "Pass") { passRound() }' in df_entry
      and 'submitTitle: "✓"' not in df_entry
      and 'submitTitle: "DRAFT"' not in df_src
      and df_body.index("draftBoard") < df_body.index("entrySection"),
      "")
check("Draft Five layout: category card pinned ABOVE the board (never inside it), NO ScrollView anywhere in the play body — one fixed column",
      df_body.index("categoryCard") < df_body.index("draftBoard")
      and "ScrollView {" not in df_card
      and "ScrollView {" not in df_body,
      "")
# Persistent board (user redesign, 2026-12-02: "I cannot see
# what I said in the past or the computer"): both lineups side
# by side, all ten slots at every step, fed by the engine's
# slots() (pick or nil placeholder); a pass renders as Passed.
# The finished board is the same view — the share card still
# reads dayState via shareText, unchanged.
check("Draft Five board: persistent two-column board (You / The House), all 10 slots via DraftFiveEngine.slots, pass renders as Passed, no scrolling board",
      "private var draftBoard" in df_src
      and 'boardColumn(title: "You"' in df_src
      and 'boardColumn(title: "The House"' in df_src
      and "DraftFiveEngine.slots(picks: picks)" in df_src
      and "static func slots(picks: [DraftPick]) -> [DraftPick?]" in df_src
      and 'Text("Passed")' in df_src
      and "testDraftFiveBoardSlots" in tests_src,
      "")
# Stale-warning rule (user screenshot, 2026-12-02): a refusal
# message belongs to the answer that earned it — ANY change to
# the entry text clears it, in both typed-answer games.
check("Stale warning: any entry-text change clears the refusal message in Draft Five AND Rare Six",
      ".onChange(of: typed)" in df_src and 'if !message.isEmpty { message = "" }' in df_src
      and ".onChange(of: typed)" in r6_src and 'if !message.isEmpty { message = "" }' in r6_src,
      "")
# Taken-check correctness (same screenshot): the unit test pins
# the exact scenario — House Doctor + own Scientist on the
# board, TEACHER accepted for its tier; canonical/alias/own
# picks refused. (The check itself is exact membership of the
# matched canonical in takenCanonicals — no substring logic.)
check("Draft Five taken-check: screenshot scenario pinned by unit test (TEACHER accepted; Doctor/Scientist/alias-of-taken refused)",
      "testDraftFiveTakenCheck" in tests_src
      and "taken.contains(AnswerMatcher.normalize(matched.canonical))" in df_src,
      "")
check("Draft Five House escalation (2026-12-03): House pick in round r scores 10 x r (10/20/30/40/50, max 150) — board, total, result, share and history all read the stored scaled points; pre-escalation saves re-scored on load; player scoring untouched; explainer line states it plainly",
      "static func housePoints(round: Int) -> Int { 10 * round }" in df_src
      and "nextHouseDraftPick(category: category, taken: taken" in df_src
      and "nextHouseDraftPick(category: category, taken: [], round: 1)" in df_src
      and "housePoints(round: $0.offset + 1)" in df_src
      and "scores more each round: 10, 20, 30, 40, 50" in df_src
      and "house.tier.points" not in df_src
      and "func testDraftFiveHouseEscalation" in tests_src,
      "")
# Date pager: the full date NEVER truncates (user screenshot,
# 2026-12-02: "Wednesday, December..." on one line) — it wraps
# to two lines and shrinks gracefully, in the one shared pager
# every game uses.
check("Date pager: full date wraps (lineLimit 2 + fixedSize + scale-down), never truncates to an ellipsis",
      ".lineLimit(2)" in content_src
      and ".fixedSize(horizontal: false, vertical: true)" in content_src
      and ".minimumScaleFactor(0.8)" in content_src,
      "")
r6_stage = swift_block(r6_src, "private var promptStage")
r6_card = swift_block(r6_src, "private func promptCard")
r6_entry = swift_block(r6_src, "private var entrySection")
check("Rare Six entry: display bar + custom keyboard with checkmark submit, pinned under the resolved list",
      "AnswerDisplayBar(text: typed" in r6_entry
      and "AnswerKeyboardView(text: $typed" in r6_entry
      and 'submitTitle: "✓"' in r6_entry
      and "TextField(" not in r6_entry and "Lock In Answer" not in r6_src,
      "")
check("Rare Six layout: prompt card ABOVE the resolved list, list capped to its content height (NOT greedy — the list gives way first), entry last with the unified keyboard",
      r6_stage.index("promptCard(idx: idx)") < r6_stage.index("ScrollView {")
      < r6_stage.index("entrySection")
      and "ScrollView {" not in r6_card
      and ".frame(height: resolvedListHeight(upTo: idx, stageHeight: geo.size.height))" in r6_stage
      and ".frame(maxHeight: .infinity)" not in r6_stage
      and 'submitTitle: "\u2713") { submit() }' in r6_entry,
      "")
# Rare Six keyboard NEVER clipped (user screenshot, Build 411:
# prompt card + 3 resolved rows + display bar up, the keyboard's
# third row disappeared under the MENU zone — the fixed 180pt
# strip plus the card ate the stage and the keyboard, which
# never shrinks, overflowed the stage's bottom edge). The stage
# now measures itself (GeometryReader) and the prompt card
# (preference key), and the strip is sized from what remains
# AFTER the entry section's full minimum is reserved: the strip
# is the only flexible element and gives way first, to zero if
# needed. The numeric replica below runs the Swift budget
# (stage padding 16 + spacings 24 + measured card + list +
# entry reserve 365 = message slot 20 + gaps 14 + display bar
# 52 + the UNIFIED keyboard 279) over the tallest states and
# asserts the column — keyboard included — fits the stage
# whole. (Fit is guaranteed whenever the stage leaves ~411pt
# above the card, i.e. whenever card + full keyboard can
# coexist at all; the user's phone class leaves ~630pt of
# stage, and the replica's floor is that 630.)
r6_height_fn = swift_block(r6_src, "private func resolvedListHeight")
def _r6_list(rows, stage, card):
    return min(min(rows * 60, 180), max(0, stage - 16 - 24 - card - 365))
def _r6_total(rows, stage, card):
    return 16 + card + 12 + _r6_list(rows, stage, card) + 12 + 365
check("Rare Six: keyboard never clipped — the resolved list is sized from the measured stage + card with the entry minimum reserved, and the budget replica fits the full keyboard in the tallest states",
      "GeometryReader { geo in" in r6_stage
      and "RareSixPromptCardHeightKey" in r6_src
      and "promptCardHeight" in r6_height_fn
      and "max(0, available)" in r6_height_fn
      and "20 + 8 + 6 + 52 + 279" in r6_height_fn
      and ".frame(height: 20)" in r6_entry
      and all(_r6_total(rows, stage, card) <= stage
              for stage in (630, 660, 700, 760)
              for card in (150, 190, 218)
              for rows in (0, 1, 3, 5))
      and _r6_list(5, 700, 190) == 105
      and _r6_list(3, 660, 190) == 65,
      "")
check("UNIFIED keyboard (user's order, 2026-12-03): ONE component at ONE size — the grown 68pt letter rows are a CONSTANT of GameKeyboardView for Word Trio, Draft Five and Rare Six alike; no flexible/natural duality, no per-game sizing anywhere (the layout tests MEASURE 68pt in all three games)",
      "static let letterHeight: CGFloat = 68" in kb_shared
      and "static let spaceHeight: CGFloat = 54" in kb_shared
      and "flexibleHeight" not in kb_src
      and "flexibleHeight" not in wv_src
      and "stretchedLetterHeight" not in kb_src
      and "keyboardView()" in wv_src
      and "var height: CGFloat = 68" in wv_src
      and "var height: CGFloat = 54" in kb_src,
      "")
# Onboarding (2026-12-02, built from the approved wireframe):
# shown ONCE behind a persisted gate; upgraders (any account
# namespace holding recorded played dates) get the flag set
# silently and never see it. TWO screens in order — welcome +
# name, Sign in with Apple (the existing live flow; NO email
# field anywhere — email login was removed from the design).
# The games picker that used to be screen 3 MOVED into Home
# (2026-12-04, the user's order): Home's first-open SETUP
# mode asks a new account to enable the games it wants —
# groups built from the OptionalGame registry, never a
# hardcoded list — and ALL SET writes the same GameAccess
# settings the Profile toggles use. GameSetupGate derives
# completion for existing players (stored enable flags or
# recorded played dates) so upgraders only ever see the
# doors.
ob_src = content_src[content_src.index("// MARK: - Onboarding (shown once)"):]
ob_flow_src = content_src[content_src.index("struct OnboardingView: View"):content_src.index("// MARK: - Universes")]
home_src = content_src[content_src.index("struct HomeView: View"):content_src.index("struct WordGamesHubView: View")]
app_src = open(os.path.join(ROOT, "DailyGames", "DailyGamesApp.swift")).read()
auth_src = open(os.path.join(ROOT, "DailyGames", "AuthManager.swift")).read()
check("Onboarding gate: persisted flag, silently set for upgraders with any recorded played dates, app root consults it",
      "onboarding.completed.v1" in ob_src
      and 'key.hasSuffix(".premium.playedDates")' in ob_src
      and "static func shouldShow()" in ob_src and "markCompleted()" in ob_src
      and "OnboardingGate.shouldShow()" in app_src and "OnboardingView" in app_src,
      "")
check("Onboarding screens: TWO screens in order (welcome+name, Apple sign-in), progress dots, name asked on screen 1 — then the flow finishes straight into the app (NO games picker, NO all-set screen in the flow any more)",
      ob_src.index("Hey, welcome to Daily Games!") < ob_src.index("SignInWithAppleButton")
      and "ForEach(0..<2" in ob_flow_src and "What is your name?" in ob_flow_src
      and "gamesScreen" not in ob_flow_src and "allSetScreen" not in ob_flow_src
      and "finishFlow" not in ob_flow_src
      and "What games are you interested in?" not in content_src
      and "private func finish()" in ob_flow_src and "onFinish()" in ob_flow_src,
      "")
check("Onboarding: NO email field (exactly one text field — the name field); Apple button runs the existing sign-in (via the ONE shared AuthManager handler since 2026-12-04, which performs the sign-in itself); both benefit bullets; skip path present",
      ob_src.count("TextField(") == 1 and 'TextField("Your name"' in ob_src
      and "What is your email" not in ob_src
      and "auth.handleAppleSignInResult(" in ob_src
      and "signInWithApple(userId: credential.user" in auth_src
      and 'Button("Skip for now")' in ob_src
      and "Keep your history" in ob_src and "Share with other players" in ob_src,
      "")
check("Reminders merge (Home setup): NO standalone reminders toggle anywhere in the flow; the setup-mode copy carries the merge and ALL SET primes permission when a game is on",
      "remindersOptIn" not in ob_src and '"Daily reminders"' not in ob_src
      and "Opt in to a nudge" not in ob_src
      and "A game that's on also gets its daily reminders (9 AM · 1 PM · 7 PM)" in home_src
      and "ReminderScheduler.requestPermissionThenSync()" in home_src,
      "")
check("Home first-open setup (2026-12-04 — replaces the onboarding picker): GameSetupGate's per-account flag, derived for upgraders from stored enable flags or the account's recorded played dates so they land on the doors; Home renders SETUP mode (mark, ENABLE THE GAMES YOU WANT TO PLAY, ALL SET) for a new account and the doors otherwise; name saved on the onboarding finish",
      "enum GameSetupGate" in ob_src and "games.setupCompleted.v1" in ob_src
      and "PremiumAccess.playedDateKeys()" in ob_src
      and "GameSetupGate.shouldShowSetup()" in home_src
      and "ENABLE THE GAMES YOU WANT TO PLAY" in home_src
      and "PICK YOUR UNIVERSE" in home_src
      and "GameSetupGate.markCompleted()" in home_src
      and "auth.setDisplayName(name)" in ob_flow_src and "func setDisplayName" in auth_src,
      "")
check("Home setup groups: built from the OptionalGame REGISTRY (allCases filtered by universe + enable-surface visibility — never a hardcoded list that can drift); Daily Word locked-on, slotted at its canonical position; ALL SET writes the Profile enable settings through GameAccess",
      "OptionalGame.allCases" in home_src
      and "game.universe == .word" in home_src and "$0.universe == .arcade" in home_src
      and "game.appearsOnEnableSurfaces" in home_src
      and "case .dailyWord:" in home_src
      and "GameAccess.setEnabled" in home_src
      and 'summary: "Always playable — reminders included."' in home_src,
      "")
check("Enable registry (GameAccess): OptionalGame carries its universe + enable-surface visibility, so grouped lists partition the registry itself; the two tombstones (Odd One, Twin Two) are the ONLY cases hidden from enable surfaces",
      "var universe: Universe" in access_src
      and "var appearsOnEnableSurfaces: Bool" in access_src
      and "case .oddOne, .twinTwo: return false" in access_src,
      "")

# Odd One was removed completely on 2026-12-04 (user's order;
# NO park copy — git history is its archive): its source file
# is GONE from the app on purpose. The removal check below pins
# the absence + the tombstones; nothing may read the file any
# more. (SeededShuffle, the shared helper its file used to
# hold, was extracted to SeededShuffle.swift first.)
odd_exists = os.path.exists(os.path.join(ROOT, "DailyGames", "OddOneGame.swift"))
# Twin Two was parked/removed on 2026-12-04: its source file is
# GONE from the app on purpose (the living copy is in
# ~/workspace/twin-two-parked). The removal check below pins the
# absence + the tombstones; nothing may read the file any more.
twin_exists = os.path.exists(os.path.join(ROOT, "DailyGames", "TwinTwoGame.swift"))

# Free-games model (user's change, 2026-12-02): the cap is 20 free
# GAMES counted per (game, date) — never days. These checks pin the
# constant, the counting entry points in all five games, the
# migration sources, and the user-facing copy; the synthetic-
# history proof lives in validation/stress_free_games.py (--full)
# and in DailyGamesTests (migration + cap unit tests).
wg_src = open(os.path.join(ROOT, "DailyGames", "WordGame.swift")).read()
rs_src = open(os.path.join(ROOT, "DailyGames", "RareSixGame.swift")).read()
acct_src = open(os.path.join(ROOT, "DailyGames", "AccountView.swift")).read()
all_src = "\n".join(
    open(os.path.join(ROOT, "DailyGames", f)).read()
    for f in sorted(os.listdir(os.path.join(ROOT, "DailyGames")))
    if f.endswith(".swift"))
check("Free games: cap constant is 20 GAMES and the day-based cap is gone",
      "static let freeGameLimit = 20" in wg_src
      and "freeDayLimit" not in wg_src and "usedDays" not in wg_src
      and "static var usedGames" in wg_src and "static var freeGamesLeft" in wg_src,
      "")
check("Free games: counter + countdown copy in games (Account counter format, 'N free games left' pill)",
      '"Free games used: \\(usedGames) of \\(PremiumAccess.freeGameLimit) · \\(freeGamesLeft) free games left"' in wg_src
      and '"\\(freeGamesLeft) free games left"' in wg_src
      and "struct FreeGamesCountdownView" in content_src
      and "FreeDaysCountdownView" not in all_src,
      "")
check("Free games: refusal keyed on the games count — canPlay(game:on:) consults the (game, date) pool, and every game threads its id through record + snapshot/canPlay",
      "static func canPlay(game: PlayedGame, on date: Date)" in wg_src
      and "return usedGames < freeGameLimit" in wg_src
      and "PremiumAccess.recordPlayed(game: .wordTrio, date:" in wordle_src
      and "PremiumAccess.snapshot(game: .wordTrio, on:" in wordle_src
      and "PremiumAccess.recordPlayed(game: .groupFour, date:" in conn_src
      and "PremiumAccess.snapshot(game: .groupFour, on:" in conn_src
      and "PremiumAccess.recordPlayed(game: .draftFive, date:" in df_src
      and "PremiumAccess.canPlay(game: .draftFive, on:" in df_src
      and "PremiumAccess.recordPlayed(game: .rareSix, date:" in rs_src
      and "PremiumAccess.canPlay(game: .rareSix, on:" in rs_src
      and "PremiumAccess.recordPlayed(game: .rareSeven, date:" in skies_src
      and "PremiumAccess.canPlay(game: .rareSeven, on:" in skies_src,
      "")
check("Free games: migration derives the pool from proven per-game records (recorded flags, Group Four progress dates, finished-game history) behind a one-time flag",
      "migratePlayedGamesIfNeeded" in wg_src
      and '"wordle.recorded."' in wg_src and '"draftfive.recorded."' in wg_src
      and '"raresix.recorded."' in wg_src and '"sevenskies.recorded."' in wg_src
      and '"oddone.recorded."' in wg_src and '"twintwo.recorded."' in wg_src
      and '"connections."' in wg_src and "GameHistory.entries()" in wg_src
      and "playedGamesMigrated" in wg_src,
      "")
check("Free games: user-facing copy updated (Account note verbatim, lock screen, blocked-Hard perks bullet)",
      "First 20 games free. Then Pro covers every game, unlimited — $2.99/year." in acct_src
      and "You've used your 20 free games" in content_src
      and "Unlimited play in all games after your 20 free games" in pro_src
      and "free for 15 days" not in all_src
      and "You've used your 15 free days" not in all_src
      and "after your 15 free days" not in all_src,
      "")

# Rename + decoy-copy removal (user's changes, 2026-12-02): the
# display name is "Daily Games" everywhere user-facing; technical
# identifiers (bundle id, scheme, slug, URL scheme, type names)
# are untouched. No Pro SALES copy mentions decoys; the in-game
# Hard-mode description is gameplay text, not sales copy, and the
# Pro Hard variants stay built and playable.
plist_src = open(os.path.join(ROOT, "DailyGames", "Info.plist")).read()
widget_plist_src = open(os.path.join(ROOT, "DailyGamesWidget", "Info.plist")).read()
widget_src = open(os.path.join(ROOT, "DailyGamesWidget", "DailyGamesWidget.swift")).read()
reminders_src = open(os.path.join(ROOT, "DailyGames", "Reminders.swift")).read()
readme_src = open(os.path.join(ROOT, "README.md")).read()
publishing_src = open(os.path.join(ROOT, "docs", "PUBLISHING.md")).read()
check("Rename: display name 'Daily Games' in both plists, Account header/About/Pro card, widget strings, reminder title, README + PUBLISHING titles",
      "<string>Daily Games</string>" in plist_src
      and "<string>Daily Games</string>" in widget_plist_src
      and 'Text("Daily Games Pro")' in acct_src
      and "headerSection" not in acct_src and "aboutSection" not in acct_src
      and 'Text("Daily Games")' in widget_src and "Daily Games — Today" in widget_src
      and 'content.title = "Daily Games"' in reminders_src
      and "# Daily Games" in readme_src and "# Daily Games" in publishing_src
      and 'Text("Word Games")' not in all_src and '"Word Games Pro"' not in all_src,
      "")
check("Decoy copy: no Pro SALES copy mentions decoys — final Account note + Pro card subtext + lock screen verbatim",
      "First 20 games free. Then Pro covers every game, unlimited — $2.99/year." in acct_src
      and '"\\(store.priceText) — every game, unlimited play"' in acct_src
      and "Pro decoy puzzles included" not in acct_src
      and "plus the Pro decoy puzzles" not in acct_src
      and "plus the Pro decoy puzzles" not in content_src
      and "Pro unlocks every game — unlimited play." in content_src,
      "")
check("Pro meter: the free-games meter under the Account counter, driven by usedGames / freeGameLimit, no extra text (Dot Matrix 2026-12-03: a 20-block row — used red, left faint — REPLACING the 2026-12-02 slim bar)",
      "premiumFraction" in acct_src
      and "Double(PremiumAccess.usedGames) / Double(PremiumAccess.freeGameLimit)" in acct_src
      and "ForEach(0..<20, id: \\.self)" in acct_src
      and "i < usedBlocks ? AppTheme.red : Color.white.opacity(0.12)" in acct_src,
      "")

# Reminders merge + circle buttons (user's changes, 2026-12-02):
# no standalone Reminders section anywhere; ONE circle button per
# game in the Profile games list with a bell indicator riding the
# same state; scheduling derives from game enablement for ALL five
# games; disabling a game cancels its pending reminders (sync's
# clear-and-replan + the finish-path cancellations).
scheduler_src = reminders_src.split("enum ReminderScheduler")[1]
check("Reminders merge: NO standalone reminders UI remains (no section, no toggle rows, no reminder bindings in AccountView)",
      "notificationsSection" not in acct_src
      and "ReminderToggleRow" not in all_src
      and "wordTrioReminderOn" not in acct_src and "groupFourReminderOn" not in acct_src
      and "Toggle" not in acct_src,
      "")
check("Games list control: circle button per game (green + tick on, hollow off), bell indicator riding the same state, Daily Word locked on with its copy — inside the COLLAPSIBLE Games card (closed by default, Show/Hide), GROUPED BY UNIVERSE (Universes, 2026-12-04: WORD GAMES // then ARCADE // incl. Rooftop Runner + Stack Tower)",
      "gameCircle(on:" in acct_src and "bellIndicator(on:" in acct_src
      and '"bell.fill"' in acct_src and 'Image(systemName: "checkmark")' in acct_src
      and "Always playable — reminders included." in acct_src
      and "One switch does it all" not in acct_src
      and "@State private var gamesExpanded = false" in acct_src
      and 'Button(gamesExpanded ? "Hide" : "Show")' in acct_src
      and 'MicroLabel(text: "Word Games //")' in acct_src
      and 'MicroLabel(text: "Arcade //")' in acct_src
      and acct_src.index('MicroLabel(text: "Word Games //")') < acct_src.index('MicroLabel(text: "Arcade //")')
      and "optionalGameRow(.rooftopRunner)" in acct_src
      and "optionalGameRow(.stackTower)" in acct_src
      and 'Text("Daily Word")' in acct_src
      and ".disabled(locked)" in acct_src,
      "")
check("Reminders merge: scheduling covers every game id, derived from enablement — the scheduler never consults the legacy ReminderSettings",
      "case oddOne, twinTwo, wordTrio, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower" in reminders_src
      and "static var enabledReminderGames" in reminders_src
      and "ReminderSettings" not in scheduler_src
      and "isDraftFiveFinished" in reminders_src and "isRareSixFinished" in reminders_src
      and "isSevenSkiesFinished" in reminders_src
      and "Draft Five is ready" in reminders_src and "Rare Six is ready" in reminders_src
      and "Seven Skies is ready" in reminders_src
      and "isRooftopRunnerFinished" in reminders_src and "isStackTowerFinished" in reminders_src
      and "Rooftop Runner is ready" in reminders_src and "Stack Tower is ready" in reminders_src
      and "GameAccess.isEnabled(.rooftopRunner)" in reminders_src
      and "GameAccess.isEnabled(.stackTower)" in reminders_src,
      "")
check("Reminders merge: enabling a game primes permission (Profile toggle path), disabling re-syncs; finishing Draft Five / Rare Six / Seven Skies cancels today's remaining reminders",
      "ReminderScheduler.requestPermissionThenSync()" in access_src
      and "ReminderScheduler.cancelRemainingToday(for: .draftFive)" in df_src
      and "ReminderScheduler.cancelRemainingToday(for: .rareSix)" in rs_src
      and "ReminderScheduler.cancelRemainingToday(for: .rareSeven)" in skies_src,
      "")

# Menu (user-approved LIST, 2026-12-03 — supersedes the arc
# fan, which superseded the CoD wheel strip and the classic tab
# pill): THE navigation is a FLUSH BOTTOM BAR in the layout
# under the TabView — three zones (the user's order,
# 2026-12-04): a HOME button LEFT (house icon + HOME mono,
# writes selectedTab = .home), the current screen's mono name
# CENTRED, the red MENU pill RIGHT, no next-game chip. MENU opens a bottom
# SHEET over a scrim: rows = enabled games in 1-7 order +
# Account LAST, icon + mono name ONLY (no numbering, no tags).
# A row tap writes the same selectedTab a tab tap used to
# write; deep links resolve through handleDeepLink as before.
nav_block = content_src.split("private var navItems")[1].split("private func optionalGame")[0]
check("Menu (Universes, 2026-12-04 + the same-day reversal): navigation is grouped — wordMenuItems (enabled word games, 1-7 order) + arcadeMenuItems (enabled arcade games); Home and Account are MENU destinations again (menuNavRow(.home) / menuNavRow(.account) — the user's live order supersedes the morning's universes-only sheet); TabView kept with its selection binding",
      "private var wordMenuItems" in content_src
      and "private var arcadeMenuItems" in content_src
      and "private var navItems: [Tab] { wordMenuItems + arcadeMenuItems }" in content_src
      and "menuNavRow(.home)" in content_src
      and "menuNavRow(.account)" in content_src
      and "TabView(selection: $selectedTab)" in content_src,
      "")
check("Menu: the wheel strip, the tab pill AND the arc fan are GONE — no scroll/wheel state, no fan geometry or fan views anywhere; the tab bar is hidden on every tab's root content (x11 tabs — Home, 2 hubs, 7 games, Account; was x12 before Odd One's removal on 2026-12-04, x13 before Twin Two's — the per-tab rule from the double-menu regression)",
      "useWheel" not in content_src
      and "wheelPosition" not in content_src
      and "wheelBar" not in content_src
      and "WheelOffsetKey" not in content_src
      and "ScrollViewReader" not in content_src
      and "scrollTo" not in content_src
      and "fanSpots" not in content_src
      and "FanItemView" not in content_src
      and "fanOverlay" not in content_src
      and content_src.count(".toolbar(.hidden, for: .tabBar)") == 11,
      "")
_bar = content_src.split("private func menuBar(safeBottom:")[1].split("private func menuSheetOverlay")[0]
check("Menu bar: the closed bar is a layout participant under the TabView — three zones (2026-12-04): BACK button LEFT (chevron + BACK mono, hierarchical — Tab.parent: games -> their universe hub, hubs + Account -> Home, Home -> NONE, no button shown; with the menu open BACK closes the menu first — goBack(); this REPLACED the bar's HOME button the same day), the current screen's name CENTRED as a hit-test-free ZStack sibling — the SPACED barTitle (DAILY WORD with a space; the user's same-day orders: spaces in the bar, then NO underscores in ANY user-facing word — the menu rows' monoTitle is spaced too), MENU pill RIGHT, NO next-game chip; the bar's footprint is UNCHANGED (DottedRule + 8 top pad + 38pt row, bottom pad = safe area only) so the pinning measurements still reckon from it; bottom inset is a 10pt breathing gap; Seven Skies adds the closed bar's footprint (+42)",
      "menuBar(safeBottom:" in content_src
      and 'Text("MENU")' in content_src
      and "selectedTab.barTitle" in content_src
      and "var barTitle: String" in content_src
      and 'case .wordTrio: return "DAILY WORD"' in content_src
      and 'case .groupFour: return "IN COMMON"' in content_src
      and 'case .rareSeven: return "SEVEN SKIES"' in content_src
      and 'case .rooftopRunner: return "ROOFTOP RUNNER"' in content_src
      and 'case .stackTower: return "STACK TOWER"' in content_src
      and 'case .wordHub: return "WORD GAMES"' in content_src
      and "if let parent = selectedTab.parent" in _bar
      and 'Text("BACK")' in _bar
      and 'Image(systemName: "chevron.left")' in _bar
      and "Button { goBack() }" in _bar
      and "var parent: Tab?" in content_src
      and "case .home: return nil" in content_src
      and "case .wordHub, .arcadeHub, .account: return .home" in content_src
      and "case .wordTrio, .groupFour, .draftFive, .rareSix: return .wordHub" in content_src
      and "case .rareSeven, .rooftopRunner, .stackTower: return .arcadeHub" in content_src
      and "private func goBack()" in content_src
      and "if menuOpen {" in content_src.split("private func goBack()")[1].split("private func openMenu()")[0]
      and ".allowsHitTesting(false)" in _bar
      and ".frame(height: 38)" in _bar
      and ".padding(.top, 8)" in _bar
      and "nextGameTab" not in content_src
      and "dockChipFace" not in content_src
      and "max(geometryBottom, windowBottomInset) + 10" in content_src
      and "bottomInset: resolvedBottomInset(geometryBottom: proxy.safeAreaInsets.bottom) + 42" in content_src,
      "")
check("Menu bar: FLUSH at the screen's bottom — the bar reports its real global bottom edge to LayoutMetrics (reportMenuBar) and pads only by the safe-area bottom inside a black background that runs to the edge (no floating inset, no corner radius, no shadow)",
      "LayoutMetrics.reportMenuBar(maxY: geo.frame(in: .global).maxY)" in content_src
      and ".padding(.bottom, safeBottom)" in content_src
      and "static func reportMenuBar(maxY: CGFloat)" in content_src,
      "")
_sheet = content_src.split("private func menuSheetOverlay")[1].split("private func menuRowFace")[0]
_sheet_order = [_sheet.index("menuNavRow(.home)"),
                _sheet.index('MicroLabel(text: "Word Games //")'),
                _sheet.index('MicroLabel(text: "Arcade //")'),
                _sheet.index("menuNavRow(.account)")]
check("Menu sheet (Universes, 2026-12-04 + the same-day reversal): GO TO // HOME row at the TOP, then the two UNIVERSE groups — wordMenuItems under WORD GAMES //, arcadeMenuItems under ARCADE // — then GO TO // ACCOUNT row at the BOTTOM (the user's live order: the menu must carry a way home and to Account); each row icon + mono name ONLY; the current screen is highlighted; a row tap writes selectedTab and closes; a scrim tap closes with no change; any selection change closes an open sheet",
      "private func menuSheetOverlay(safeBottom:" in content_src
      and _sheet.count('MicroLabel(text: "Go To //")') == 2
      and _sheet_order == sorted(_sheet_order)
      and "ForEach(wordMenuItems, id: \\.self)" in content_src
      and "ForEach(arcadeMenuItems, id: \\.self)" in content_src
      and 'MicroLabel(text: "Word Games //")' in content_src
      and 'MicroLabel(text: "Arcade //")' in content_src
      and "menuRowFace(tab: tab)" in content_src
      and "Text(tab.monoTitle)" in content_src
      and "selectedTab = tab" in content_src
      and ".onTapGesture { closeMenu() }" in content_src
      and "if menuOpen { closeMenu() }" in content_src
      and ".allowsHitTesting(menuOpen)" in content_src,
      "")
check("Menu: deep links / widget game ids resolve exactly as before (handleDeepLink intact)",
      "private func handleDeepLink(_ url: URL)" in content_src
      and 'case "wordTrio":' in content_src and 'case "rareSeven":' in content_src,
      "")

# Rare Six prompt wrap (user screenshot, 2026-12-02: "Name a
# country where cars drive o…"): the prompt label must render
# WHOLE — full multi-line height pinned by fixedSize, and the
# card holds layout priority over the flexible resolved list.
rs_src_full = open(os.path.join(ROOT, "DailyGames", "RareSixGame.swift")).read()
rs_card_blk = swift_block(rs_src_full, "private func promptCard(idx: Int)")
check("Rare Six: prompt renders whole (fixedSize full-height label, card layoutPriority over the resolved list; resolved rows wrap too)",
      rs_card_blk.count(".fixedSize(horizontal: false, vertical: true)") >= 1
      and ".layoutPriority(1)" in rs_card_blk
      and rs_src_full.count(".fixedSize(horizontal: false, vertical: true)") >= 2,
      "")

# Account sign-in (user's standing decision, 2026-12-02): Sign
# in with Apple is the ONLY sign-in button — the Google/Email
# stub buttons are removed (email login is out of the product;
# Google stays out until genuinely configured).
acct_src_full = open(os.path.join(ROOT, "DailyGames", "AccountView.swift")).read()
check("Account: Apple is the only sign-in button (no Google/Email stubs, no pending-provider alert machinery)",
      "SignInWithAppleButton" in acct_src_full
      and "Continue with Google" not in acct_src_full
      and "Continue with Email" not in acct_src_full
      and "SecondarySignInButton" not in acct_src_full
      and "pendingProvider" not in acct_src_full,
      "")
check("Auth: the unconfigured Google/Email provider stubs are REMOVED outright (App Store readiness, 2026-12-04) — AuthProviderID has ONE case (.apple, CaseIterable), no provider protocol/registry remains in AuthManager, and the unit test pins Apple-only",
      "enum AuthProviderID: String, CaseIterable" in auth_src
      and "case apple" in auth_src
      and "GoogleAuthProvider" not in auth_src
      and "EmailAuthProvider" not in auth_src
      and "AuthProviders" not in auth_src
      and "isConfigured" not in auth_src
      and "func testSignInIsAppleOnly" in tests_src,
      "")
# Sign in with Apple failures SURFACE (the user's bug report,
# 2026-12-04: sign-in "is not working" — both handleApple
# implementations swallowed every failure with a silent
# guard-else-return). ONE shared handler on AuthManager now
# records non-cancel failures (code + message) for the alert;
# cancellation (1001) records nothing; success clears. Both
# entry points call the handler and attach the shared alert;
# the silent guard pattern is gone from both views.
glass_src_auth = open(os.path.join(ROOT, "DailyGames", "GlassStyle.swift")).read()
check("Auth: Sign in with Apple failures SURFACE — shared AuthManager handler records non-cancel failures, cancel (1001) stays silent, success clears; BOTH entry points use it + the shared mono alert; silent guard GONE; unit tests pin all three branches",
      "func handleAppleSignInResult" in auth_src
      and "lastAppleSignInFailure" in auth_src
      and "func recordAppleSignInError" in auth_src
      and "ASAuthorizationError.Code.canceled" in auth_src
      and "func clearAppleSignInFailure" in auth_src
      and "struct AppleSignInFailure" in auth_src
      and "auth.handleAppleSignInResult(result)" in acct_src_full
      and "auth.handleAppleSignInResult(result)" in content_src
      and "guard case .success(let authorization) = result" not in acct_src_full
      and "guard case .success(let authorization) = result" not in content_src
      and ".appleSignInFailureAlert(auth: auth)" in acct_src_full
      and ".appleSignInFailureAlert(auth: auth)" in content_src
      and "func appleSignInFailureAlert" in glass_src_auth
      and "Sign in with Apple failed" in glass_src_auth
      and "func testAppleSignInFailureIsRecorded" in tests_src
      and "func testAppleSignInCancellationStaysSilent" in tests_src
      and "func testAppleSignInSuccessClearsRecordedFailure" in tests_src,
      "")

# Headings + shared date (user's order, 2026-12-02): NO game
# screen carries a big title heading (the nav names the game),
# and ONE app-wide selectedDate — a single ContentView @State
# bound into every game — sits at the top of every game screen
# as the shared DatePagerView, first element, Word Trio layout.
draft_src_full = open(os.path.join(ROOT, "DailyGames", "DraftFiveGame.swift")).read()
skies_src_full = open(os.path.join(ROOT, "DailyGames", "SevenSkiesGame.swift")).read()
wordle_src_full = open(os.path.join(ROOT, "DailyGames", "WordleView.swift")).read()
check("Headings off: no game-title heading on any game screen (Group Four / Draft Five / Rare Six / Seven Skies title Texts gone)",
      'Text("Group Four")' not in conn_src
      and 'Text("Draft Five")' not in draft_src_full
      and 'Text("Rare Six")' not in rs_src_full
      and 'Text("Seven Skies")' not in skies_src_full,
      "")
check("Shared date: exactly one @State selectedDate in ContentView, bound into all five games; no game keeps its own date state; every game screen opens with the shared pager",
      content_src.count("@State private var selectedDate") == 1
      and all("selectedDate: $selectedDate" in content_src for _ in [0])
      and content_src.count("selectedDate: $selectedDate") >= 5
      and "@State private var selectedDate" not in conn_src + draft_src_full + rs_src_full + skies_src_full + wordle_src_full,
      "")

# Seven Skies bands + simple end screen (user's order,
# 2026-12-02): phenomena project into the band between the HUD
# zone and the nav zone via bandY (engine/schedule untouched);
# the results screen shows Score / High score / Rare catches /
# Play Again only.
skies_results_blk = swift_block(skies_src_full, "private func resultsView")
check("Seven Skies: exclusion bands project through bandY (top = safe + 58, bottom = inset + 10); end screen is Score / High score / Rare catches / Play Again only",
      "private var bandTop: CGFloat { safeTopInset + 58 }" in skies_src_full
      and "private var bandBottomInset: CGFloat { bottomInset + 10 }" in skies_src_full
      and "bandY((Double(p.lane) + 0.5) / 5.0" in skies_src_full
      and "Rare catches" in skies_results_blk and "Play Again" in skies_results_blk
      and "High score" in skies_results_blk
      and "Best catch" not in skies_results_blk and "ShareLink" not in skies_results_blk,
      "")

# Date headings ALIGNED (user, 2026-12-02: "All of them have
# date heading weird!! Align them to be same."): in Build 401
# the pager sat at a different height in every game — Rare
# Six's floated far down the screen — because two game roots
# vertically CENTRED their columns (frame default alignment)
# and two had no full-height frame at all, while Seven Skies
# overlaid its pager 16pt higher than the scaffold's inset.
# Every game root is now full-height and TOP-anchored, and the
# Skies state column uses the scaffold's own shared top gap.
check("Date headings aligned: every game root is full-height + TOP-anchored; Seven Skies' overlaid pager uses the scaffold's shared top gap",
      ".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)" in wordle_src_full
      and ".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)" in conn_src
      and ".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)" in draft_src_full
      and ".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)" in rs_src_full
      and ".frame(maxWidth: .infinity, maxHeight: .infinity)" not in rs_src_full.replace(
          ".frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)", "")
      and ".padding(.top, safeTopInset + ChromeInsets.topGap)" in swift_block(skies_src_full, "private var stateColumn"),
      "")

# Date at the VERY TOP (user, 2026-12-02: "we need to bring
# the dates all the way up at the heading in all the games" —
# his Build 411 screenshots still showed the pager sitting
# below a band of dead space): the +24 breathing gap is gone.
# ONE constant — ChromeInsets.topGap, a minimal 6pt — is added
# to the safe-area top by the scaffold's resolvedTopInset
# (which pads all four in-flow game tabs identically) AND by
# Seven Skies' overlaid state column, so the shared pager is
# the first thing under the status bar at the identical
# position in every game, with no game leaving a gap above it.
#
# 2026-12-03 ROOT-CAUSE FIX: Build 421 still measured the
# pager at 130pt from the screen top (pixel-counted from the
# user's screenshots) against a 59pt safe-area top — the tab
# container insets tab content by the safe area UNDER the
# scaffold's manual padding, counting the safe area TWICE.
# Every tab's content now goes through the ONE gameTabChrome
# helper, which IGNORES the safe area (the container then
# contributes no inset) and applies the resolved insets as the
# only padding; Seven Skies' tab ignores it the same way. The
# constant pins below are NOT the verification for this — the
# verification is the MEASUREMENT tests (LayoutMetrics frame
# reporters + hosting tests asserting the pager's measured
# minY within 8pt of the safe-area top in every game), pinned
# here so they can never be dropped silently.
check("Date at the very top: one minimal shared top gap (ChromeInsets.topGap = 6) drives the scaffold inset for all nine padded tabs (Home, hubs, games — Universes count, minus Twin Two and Odd One, both removed 2026-12-04) and Seven Skies' overlaid pager alike",
      "static let topGap: CGFloat = 6" in content_src
      and "resolvedSafeTop(geometryTop: geometryTop) + ChromeInsets.topGap" in content_src
      and content_src.count("resolvedTopInset(geometryTop: proxy.safeAreaInsets.top)") == 9
      and ".padding(.top, safeTopInset + ChromeInsets.topGap)" in swift_block(skies_src_full, "private var stateColumn")
      and "safeTopInset + 24" not in skies_src_full,
      "")
check("Date at the very top (2026-12-03 fix): every tab ignores the safe area via the ONE gameTabChrome helper (container inset defeated — no double-count), and MEASUREMENT tests pin the pager's real frame in every game",
      "func gameTabChrome(top: CGFloat, bottom: CGFloat)" in content_src
      and content_src.count(".gameTabChrome(top:") == 9
      and ".ignoresSafeArea(edges: [.top, .bottom])" in swift_block(content_src, "func gameTabChrome")
      and "enum LayoutMetrics" in content_src
      and "LayoutMetrics.reportPager(minY:" in content_src
      and "LayoutMetrics.reportKeyboard(frame:" in kb_src
      and "func testLayoutPagerAtTopInFullScaffold" in tests_src
      and "func testLayoutPagerAtTopInEveryGame" in tests_src
      and "func testLayoutSevenSkiesPagerAtTop" in tests_src
      and "func testLayoutWordTrioKeyboardGrownAndAboveNav" in tests_src,
      "")

# Word Trio board is HEIGHT-sized (user screenshot, 2026-12-02:
# the wheel dock still covered ENTER — the "layout participant"
# fix could not help a column that was simply TALLER than its
# box: width-only tiles made a ~404pt board, the spacers
# bottomed out, and the fixed column spilled past the tab's
# frame under the dock). The board+status+keyboard group now
# lives in a height-bounded GeometryReader region, the layout
# derives from the available HEIGHT (boardLayout), the status
# line is a reserved fixed slot, and the group is
# bottom-anchored — the keyboard's bottom edge is the region's
# bottom edge by construction. 2026-12-03: boardLayout also
# budgets the KEYBOARD's growth (rows up to 68pt, tiles keep a
# 40pt floor, tiles take any room left) — the space the pager
# fix reclaimed is spent on bigger keys, per the user's order.
check("Word Trio: layout derives from the available HEIGHT (boardLayout) in a bounded region — the unified keyboard is a fixed 218 (3 x 68 + 14), tiles take the rest; reserved status slot; no width-only flexible grid remains",
      "boardLayout(availableWidth:" in wordle_src_full
      and "gameGroup(tileSide: layout.tileSide" in wordle_src_full
      and "keyboardHeight: layout.keyboardHeight" in wordle_src_full
      and "3 * 68 + 14" in wordle_src_full
      and "LazyVGrid" not in wordle_src_full
      and ".frame(height: 24)" in wordle_src_full
      and "cell(row: row, col: col, tileSide: tileSide)" in wordle_src_full,
      "")

# One-time fresh-start reset (user's order, 2026-12-02: "when
# you do this push, please erase all the data so I can recheck
# and replay it all"): the first launch of this build wipes
# every local store (app domain + the widget's App Group
# record), the build-keyed marker is written AFTER the wipe so
# it can never fire twice, it runs before the onboarding gate
# is evaluated (so onboarding runs again), and a unit test
# proves fire-exactly-once on an isolated suite.
check("Fresh start: build-keyed one-time reset wipes app domain + widget record, marker after the wipe, runs before the onboarding gate, unit test proves fire-once",
      "enum FreshStartReset" in app_src
      and "removePersistentDomain" in app_src
      and "DailyStatusStore.recordKey" in app_src
      and app_src.index("removePersistentDomain") < app_src.index("defaults.set(true, forKey: markerKey)")
      and "FreshStartReset.runIfNeeded()" in app_src
      and app_src.index("FreshStartReset.runIfNeeded()") < app_src.index("OnboardingGate.shouldShow()")
      and "func testFreshStartResetFiresExactlyOnce" in tests_src,
      "")

# Header order (user's order, 2026-12-01): the DATE PAGER sits
# ABOVE the level selector — Word Trio's Easy/Medium/Hard picker
# moved under the pager. Group Four's Normal/Hard toggle already
# sits below its pager (inside the centred game group), and no
# other game has a level/mode selector, so Word Trio is the only
# swap; this check pins the pager-first order in its body.
wt_src = open(os.path.join(ROOT, "DailyGames", "WordleView.swift")).read()
wt_body = swift_block(wt_src, "var body: some View {")
check("Word Trio: date pager ABOVE the Easy/Medium/Hard selector in the header",
      wt_body.index("DatePagerView(selectedDate: $selectedDate)")
      < wt_body.index("\n            header\n"),
      "")

# Odd One (ported from the Muse prototype, 2026-12-03) was
# REMOVED COMPLETELY on 2026-12-04 at the user's order — no
# park copy (unlike Twin Two); git history is its archive.
# Its removal check sits next to Twin Two's, below.

check("Twin Two REMOVED (parked 2026-12-04 in ~/workspace/twin-two-parked): no game file, no stress bed in the app gate, no reference to its types anywhere, and NO surface wires it — no tab, no menu/hub/Home entry, no Account toggle, no onboarding row, no deep link, no widget status row, no reminder wiring; the enum cases stay as TOMBSTONES (raw values reserved, never reused) so saved pools, enable flags, history-derived migration and scheduled-notification ids keep their meaning",
      not twin_exists
      and not os.path.exists(os.path.join(ROOT, "validation", "stress_twin_two.py"))
      and "TwinTwoView" not in all_src and "TwinTwoProgress" not in all_src
      and "TwinTwoData" not in all_src and "TwinTwoMatcher" not in all_src
      and 'Label("Twin Two", systemImage: "person.2.fill")' not in content_src
      and 'case "twinTwo":' not in content_src
      and "items.append(.twinTwo)" not in content_src
      and "tabs.append(.twinTwo)" not in content_src
      and 'title: "Twin Two"' not in content_src
      and "optionalGameRow(.twinTwo)" not in acct_src
      and 'id: "twinTwo"' not in daily_src
      and "GameAccess.isEnabled(.twinTwo)" not in daily_src
      and "isTwinTwoFinished" not in reminders_src
      and "Twin Two is ready" not in reminders_src
      and "GameAccess.isEnabled(.twinTwo)" not in reminders_src
      and "cancelRemainingToday(for: .twinTwo)" not in all_src
      and "case oddOne, twinTwo, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower" in access_src
      and "case oddOne, twinTwo, wordTrio, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower" in wg_src
      and "case oddOne, twinTwo, wordTrio, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower" in reminders_src
      and '"twintwo.recorded."' in wg_src and 'entry.game == "Twin Two"' in wg_src
      and "func testTwinTwoMatcher" not in tests_src and "func testTwinTwoScoring" not in tests_src,
      "")
check("Odd One REMOVED COMPLETELY (2026-12-04, user's order — NO park copy, git history is the archive): no game file, no stress bed in the app gate, no reference to its types anywhere, and NO surface wires it — no tab, no menu/hub/Home entry, no Account toggle, no Home setup row, no deep link, no widget status row, no reminder wiring; the enum cases stay as TOMBSTONES (raw values reserved, never reused) so saved pools, enable flags, history-derived migration and scheduled-notification ids keep their meaning; SeededShuffle, the shared helper its file held, survives in its own file",
      not odd_exists
      and not os.path.exists(os.path.join(ROOT, "validation", "stress_odd_one.py"))
      and "OddOneView" not in all_src and "OddOneProgress" not in all_src
      and "OddOneData" not in all_src and "OddOnePuzzle" not in all_src
      and "OddOneDayState" not in all_src
      and "enum SeededShuffle" in all_src
      and 'Label("Odd One", systemImage: "eye.fill")' not in content_src
      and 'case "oddOne":' not in content_src
      and "items.append(.oddOne)" not in content_src
      and "tabs.append(.oddOne)" not in content_src
      and 'title: "Odd One"' not in content_src
      and "optionalGameRow(.oddOne)" not in acct_src
      and 'id: "oddOne"' not in daily_src
      and "GameAccess.isEnabled(.oddOne)" not in daily_src
      and "isOddOneFinished" not in reminders_src
      and "Odd One is ready" not in reminders_src
      and "GameAccess.isEnabled(.oddOne)" not in reminders_src
      and "cancelRemainingToday(for: .oddOne)" not in all_src
      and "case .oddOne, .twinTwo: return false" in access_src
      and "case oddOne, twinTwo, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower" in access_src
      and "case oddOne, twinTwo, wordTrio, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower" in wg_src
      and "case oddOne, twinTwo, wordTrio, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower" in reminders_src
      and '"oddone.recorded."' in wg_src and 'entry.game == "Odd One"' in wg_src
      and "PlayedGame.oddOne.rawValue" in open(os.path.join(ROOT, "DailyGamesTests", "NewGamesTests.swift")).read()
      and "func testOddOne" not in tests_src,
      "")

# Account page (user-confirmed layout, 2026-12-03): "Account"
# small and centred as the default navigation title — no big
# headline; Sign in with Apple at the top with NO guest paragraph;
# the confirmed Pro note verbatim; Games and History are
# collapsible cards, both closed by default, with Show/Hide; NO
# About section anywhere on the page.
check("Account page: small centred 'Account' title only (navigation title, no headline section), Apple sign-in at top, NO guest paragraph, NO About section",
      '.navigationTitle("Account")' in acct_src
      and "headerSection" not in acct_src
      and "You're playing as a guest" not in acct_src
      and "aboutSection" not in acct_src
      and "Daily Games — seven daily games in one app" not in acct_src
      and "SignInWithAppleButton" in acct_src
      and acct_src.index("signedOutSection") < acct_src.index("premiumSection"),
      "")
check("Account page: History is a collapsible card too — closed by default, Show/Hide, same pattern as Games",
      "@State private var historyExpanded = false" in acct_src
      and 'Button(historyExpanded ? "Hide" : "Show")' in acct_src
      and "if historyExpanded" in acct_src and "if gamesExpanded" in acct_src,
      "")
_auth_src = open(os.path.join(ROOT, "DailyGames", "AuthManager.swift")).read()
check("Clear history: button inside the History card, exact confirmation copy, wired to the scoped clear (user's self-serve route, 2026-12-03)",
      'Text("Clear history")' in acct_src
      and acct_src.index('Text("Clear history")') > acct_src.index("private var historySection")
      and '"Clear all history? This can\'t be undone."' in acct_src
      and 'Button("Clear", role: .destructive)' in acct_src
      and 'Button("Cancel", role: .cancel)' in acct_src
      and "AccountHistoryClear.clear()" in acct_src,
      "")
check("Clear history: the clear path empties exactly the active account's history/progress stores — namespace sweep preserving games.enabled + Pro ownership, plus the history.<account> store; no other account touched",
      "enum AccountHistoryClear" in _auth_src
      and '"games.enabled."' in _auth_src and '"premium.proOwned"' in _auth_src and '"premium.owned."' in _auth_src
      and '"history.\\(storageKey)"' in _auth_src
      and 'key.hasPrefix(ns)' in _auth_src,
      "")
check("Fresh start: THIS build carries a NEW one-time marker (20261203), distinct from the 20261202 build's, so the ordered clean slate fires exactly once on first launch",
      'markerKey = "freshstart.reset.20261203.v1"' in open(os.path.join(ROOT, "DailyGames", "DailyGamesApp.swift")).read(),
      "")
check("Price: $2.99/year EVERYWHERE (the user's order, 2026-12-04 — was $3/year) — no $3 price string of any form anywhere in the app sources; the purchase surfaces print the store's localized price via store.priceText with the $2.99/year fallback (Account ProRow, lock screen, perks card)",
      "$3/month" not in all_src and "$3/mo" not in all_src
      and "$3/year" not in all_src and "$3/yr" not in all_src
      and "store.priceText" in acct_src
      and '"Buy — \\(store.priceText)"' in acct_src
      and '"\\(store.priceText) — one fee for everything."' in content_src
      and '"Go Pro — \\(store.priceText)"' in content_src,
      "")

# Numeric order (the user's rule, 2026-12-03): the games' names
# carry their numbers — Odd One 1, Twin Two 2, Word Trio 3, Group
# Four 4, Draft Five 5, Rare Six 6, Seven Skies 7 — and every list
# of games runs in that order: the Account games list (OptionalGame
# case order + Word Trio slotted at 3), the fan menu (navItems),
# Home's first-open setup groups (pinned above), and the widget
# status rows. Slots 1 and 2 are tombstones since 2026-12-04
# (Odd One and Twin Two removed), so the live lists run 3-7.
_nav = content_src[content_src.index("private var wordMenuItems"):content_src.index("private func optionalGame")]
_nav_order = [_nav.index(f"items.append(.{t})") for t in
              ["wordTrio", "groupFour", "draftFive", "rareSix", "rareSeven", "rooftopRunner", "stackTower"]]
_daily_order = [daily_src.index(f'id: "{t}"') for t in
                ["wordTrio", "groupFour", "draftFive", "rareSix", "rareSeven"]]
check("Numeric order 3-7 + Arcade (slots 1-2 tombstoned): OptionalGame cases declared 1,2,4,5,6,7 then the two Arcade games appended; the grouped menu appends word games 3-7 then arcade (Seven Skies, Rooftop Runner, Stack Tower); Account groups its rows by universe with Daily Word slotted at 3; widget status rows built 3-7",
      "case oddOne, twinTwo, groupFour, draftFive, rareSix, rareSeven, rooftopRunner, stackTower" in access_src
      and "wordTrioRow" in acct_src
      and _nav_order == sorted(_nav_order)
      and _daily_order == sorted(_daily_order),
      "")

# Modern revamp (user-approved, 2026-12-03): the design system
# in GlassStyle.swift (AppTheme) + the new chrome — the slim
# glass-pill pager, the floating glass dock (current-game chip
# LEFT, gradient MENU orb CENTRE, next-game chip RIGHT), the
# Dot Matrix redesign (user-approved page by page, 2026-12-03
# — "all good send it"; REPLACES the glass revamp of Build
# 511): true black ground, DOTTED borders in place of solid
# card borders, monospace chrome with underscore styling, ONE
# accent red for actions/alerts, flat solid game states (no
# gradients anywhere). Behaviour pins above are untouched;
# these checks pin the NEW surfaces so a future edit cannot
# quietly glass them back.
glass_src = open(os.path.join(ROOT, "DailyGames", "GlassStyle.swift")).read()
check("Dot Matrix theme: AppTheme tokens — true black #0B0B0B, the one red #E5322D, flat green #3E7C46 / amber #B98A2F / greys #262626+#333333, the dotted stroke; NO gradients or glass left in the theme",
      "enum AppTheme" in glass_src
      and "0.043, green: 0.043, blue: 0.043" in glass_src
      and "0.898, green: 0.196, blue: 0.176" in glass_src
      and "0.243, green: 0.486, blue: 0.275" in glass_src
      and "0.725, green: 0.541, blue: 0.184" in glass_src
      and "0.149, green: 0.149, blue: 0.149" in glass_src
      and "0.200, green: 0.200, blue: 0.200" in glass_src
      and "static var dottedStroke" in glass_src
      and "dash: [0.01, 5.5]" in glass_src
      and "LinearGradient" not in glass_src
      and "glassEffect" not in glass_src
      and "struct RedButtonStyle" in glass_src
      and "struct DottedSurface" in glass_src
      and "struct MicroLabel" in glass_src,
      "")
check("Dot Matrix scheme: the app pins the dark colour scheme (ContentView + onboarding roots) — the approved design is a dark design",
      content_src.count(".preferredColorScheme(.dark)") >= 2,
      "")
check("Dot Matrix pager: the date pager is a slim DOTTED PILL (dotted capsule surface, centred, red chevrons INSIDE it — no separate back circle exists anywhere in ContentView) — its measured top position is still proven by the layout tests; AND all three pager buttons are pinned .buttonStyle(.plain) (2026-12-04 recurrence fix: they were the last default-styled buttons in the shell, and iOS 26's default style hands an image-only button a glass platter that broke out as the stray circle at the pager's left on device — no platter, no circle)",
      "dottedSurface(cornerRadius: 999)" in content_src
      and "foregroundStyle(AppTheme.red)" in content_src.split("struct DatePagerView")[1].split("struct FreeGamesCountdownView")[0]
      and "Spacer(minLength: 0)" in content_src.split("struct DatePagerView")[1].split("struct FreeGamesCountdownView")[0]
      and content_src.split("struct DatePagerView")[1].split("struct FreeGamesCountdownView")[0].count(".buttonStyle(.plain)") >= 3,
      "")
check("Dot Matrix surfaces: the flat red style carries every game's own primary actions (lock-ins, shares, purchases, take-off) — no .borderedProminent and NO gradient button/gradient tokens left in the app sources",
      ".buttonStyle(.borderedProminent)" not in all_src
      and all_src.count("RedButtonStyle") >= 10
      and "GradientButtonStyle" not in all_src
      and "accentGradient" not in all_src
      and "greenGradient" not in all_src
      and "amberGradient" not in all_src
      and "greyGradient" not in all_src
      and "keyGradient" not in all_src,
      "")
check("Dot Matrix account: the free-games meter is a row of 20 blocks (used red, left faint) under the counter — the gradient progress bar is gone",
      "ForEach(0..<20, id: \\.self)" in acct_src
      and "i < usedBlocks ? AppTheme.red : Color.white.opacity(0.12)" in acct_src
      and "MicroLabel(text: \"Pro // Status\")" in acct_src,
      "")
check("Dot Matrix skies: Seven Skies flies a NIGHT sky — radial deep blue-black into the true black, dotted-outline clouds, the storm outlined in the one red; the pale daytime gradient is gone",
      "RadialGradient" in skies_src
      and "0.106, green: 0.157, blue: 0.212" in skies_src
      and "outlineColor: AppTheme.red" in skies_src
      and "0.62, green: 0.78, blue: 0.90" not in skies_src,
      "")
check("Dot Matrix skies SCENE (upgrade, 2026-12-03): dotted starfield + horizon grid over the night sky, a dotted wake behind the plane, mono tier labels on the clouds, storms RINGED in red with the bolt, mono HUD readouts (TIME / SCORE / STAGE / BEST), the STAGE UP flourish in red mono, and the end screen's red block meter for rare catches — gameplay maths untouched (schedule/storm/stage pins above all still stand)",
      "drawStarfield(&context, size: canvasSize)" in skies_src
      and "drawHorizonGrid(&context, size: canvasSize)" in skies_src
      and "DOTTED WAKE" in skies_src
      and "\u26a1 \u2212\\(SevenSkiesFlight.stormPenalty)" in skies_src
      and 'hudChip("SCORE \\(engine.score)")' in skies_src
      and 'hudChip("STAGE \\(engine.stage + 1)")' in skies_src
      and 'hudChip("TIME \\(timeLeftString)")' in skies_src
      and 'hudChip("BEST \\(max(personalBest, engine.score))")' in skies_src
      and "AppTheme.red.opacity(remain * 0.9)" in skies_src
      and "rareBlocks(caught: rareCaught, appeared: rareAppeared)" in skies_src,
      "")

# Universes build (user-approved v3 preview, 2026-12-04): the
# app gains a HOME root and two universe hubs; Word Trio ->
# "Daily Word" and Group Four -> "In Common" (DISPLAY names
# only — every internal id / raw value is pinned stable by the
# checks above and by NewGamesTests); Seven Skies stays full
# screen (pinned above); the menu groups the two universes
# with HOME on top and ACCOUNT at the bottom (pinned above —
# the same-day reversal); two NEW Arcade games join with their own
# files, beds and wiring; the shell surfaces take the SLEEK
# finish (filled panels + hairlines, dotted as accent only).
runner_src = open(os.path.join(ROOT, "DailyGames", "RooftopRunnerGame.swift")).read()
tower_src = open(os.path.join(ROOT, "DailyGames", "StackTowerGame.swift")).read()
newtests_src = open(os.path.join(ROOT, "DailyGamesTests", "NewGamesTests.swift")).read()
check("Universes: Home is the ROOT tab (selectedTab defaults to .home) with the two universe doors + live status tags, and both hubs exist with the universe switcher; Account and Home are reached from the MENU (GO TO rows — the same-day reversal), so Home and the hubs carry NO Account entry row any more (AccountEntryRow is gone)",
      "@State private var selectedTab: Tab = .home" in content_src
      and "struct HomeView: View" in content_src
      and "struct WordGamesHubView: View" in content_src
      and "struct ArcadeHubView: View" in content_src
      and "struct UniverseSwitcher: View" in content_src
      and "PICK YOUR UNIVERSE" in content_src
      and "DONE TODAY" in content_src
      and "AccountEntryRow" not in content_src
      and "menuNavRow(.account)" in content_src
      and "menuNavRow(.home)" in content_src,
      "")
check("Universes renames (display only): Daily Word / In Common in the tab titles, mono names (SPACED since the no-underscores rule, 2026-12-04), tab items, hub rows and lock screens; the internal ids (wordTrio / groupFour raw values, PlayedGame + OptionalGame + widget ids) are UNCHANGED",
      'case .wordTrio: return "Daily Word"' in content_src
      and 'case .groupFour: return "In Common"' in content_src
      and 'case .wordTrio: return "DAILY WORD"' in content_src
      and 'case .groupFour: return "IN COMMON"' in content_src
      and 'Label("Daily Word", systemImage: "square.grid.3x3.fill")' in content_src
      and 'Label("In Common", systemImage: "square.grid.2x2.fill")' in content_src
      and 'ProLockView(gameTitle: "Daily Word")' in open(os.path.join(ROOT, "DailyGames", "WordleView.swift")).read()
      and 'case .groupFour: return "In Common"' in access_src
      and 'id: "wordTrio", title: "Word Trio"' in daily_src
      and 'id: "groupFour", title: "Group Four"' in daily_src,
      "")
check("Rooftop Runner: SMB-style PLATFORMER (the 2026-12-04 rebuild — the seeded leap-between-roofs course generator is RETIRED, honestly: stages are authored TILE DATA in RooftopLevels interpreted by RooftopTileMap + RooftopPlatformerEngine, rendered by a SpriteKit scene with a camera): momentum movement + sprint, variable-height jump (tap hop / hold arc, jump cut) with coyote + buffer windows, power states Small -> Super -> Bolt (bricks break only in Super+, Bolt throws bouncing projectiles on FIRE), supply crates (? coin / * power-up), loose-tile bricks, pigeons + drones (stomp or side-hit damage), spikes, coin counter (100 = 1 extra life), 3 lives, countdown (expiry costs a life), flagpole goal banking 10 pts/second left; score = run score (the old distance metric is retired — RooftopRun carries score/coins/goalReached); LANDSCAPE only while the game is on screen (OrientationLock + geometry-update request + the app delegate's supportedInterfaceOrientationsFor hook; no global plist change); touch D-pad + JUMP/SPRINT-FIRE buttons, haptics on jump/stomp/block hits, MFi controller via GameController; recorded runs (3 a day, best counts — see the Arcade daily attempts check) via the shared pool, own progress store + stress bed (the bed reads the shipped tile strings out of this very source and bots every stage through the mirrored physics)",
      "enum RooftopLevels" in runner_src
      and "static let all: [[String]]" in runner_src
      and "struct RooftopTileMap" in runner_src
      and "final class RooftopPlatformerEngine" in runner_src
      and "final class RooftopScene: SKScene" in runner_src
      and "SKCameraNode" in runner_src
      and "enum RooftopPowerState" in runner_src
      and "case superForm" in runner_src and "case bolt" in runner_src
      and "static let jumpVelocity: Double = 20.5" in runner_src
      and "static let coyoteTime: Double = 0.10" in runner_src
      and "static let jumpBufferTime: Double = 0.10" in runner_src
      and "sprintSpeed: Double" in runner_src
      and "enum RooftopScoring" in runner_src
      and "struct RooftopRun" in runner_src and "var goalReached: Bool" in runner_src
      and "GCController" in runner_src
      and "UIImpactFeedbackGenerator" in runner_src
      and "OrientationLock" in runner_src
      and "requestGeometryUpdate" in runner_src
      and "supportedInterfaceOrientationsFor" in app_src
      and "PremiumAccess.recordPlayed(game: .rooftopRunner, date: selectedDate)" in runner_src
      and "RooftopRunnerProgress" in runner_src
      and "hasRecordedRun" in runner_src
      and 'game: "Rooftop Runner"' in runner_src
      and os.path.exists(os.path.join(ROOT, "validation", "stress_rooftop_runner.py")),
      "")
check("Stack Tower: pure trim logic (overlap interval, perfect epsilon, miss ends the run), score = floors, recorded runs (3 a day, best counts — see the Arcade daily attempts check) via the shared pool, own progress store + stress bed",
      "struct StackTowerLogic" in tower_src
      and "static let perfectEpsilon = 0.04" in tower_src
      and "enum DropOutcome" in tower_src
      and "mutating func drop(atPosition pos: Double) -> DropOutcome" in tower_src
      and "PremiumAccess.recordPlayed(game: .stackTower, date: selectedDate)" in tower_src
      and "StackTowerProgress" in tower_src
      and 'game: "Stack Tower"' in tower_src
      and os.path.exists(os.path.join(ROOT, "validation", "stress_stack_tower.py")),
      "")
check("New games wiring: opt-in cases default OFF, tabs gated on enablement, deep links, hubs list them in the Arcade universe, unit tests pin their core logic",
      'case .rooftopRunner: return "Rooftop Runner"' in access_src
      and 'case .stackTower: return "Stack Tower"' in access_src
      and 'case "rooftopRunner":' in content_src and 'case "stackTower":' in content_src
      and "RooftopRunnerView(selectedDate: $selectedDate)" in content_src
      and "StackTowerView(selectedDate: $selectedDate)" in content_src
      and "func testRooftopLevelsAreValidData" in newtests_src
      and "func testStackTrimTakesTheOverlap" in newtests_src
      and "func testPlayedGameRawValuesStable" in newtests_src,
      "")
# Arcade LEVEL BANKS (user, 2026-12-04: "10-15 levels already
# saved up, a new one every time instead of the same old one
# always"): ArcadeLevels.swift holds 15 pre-made levels per
# Arcade game (specs ramped 1->15) + the per-account
# shuffled-block rotation (no repeat until all 15 are dealt,
# fresh shuffle on exhaustion); each game sources its layout
# from the dealt level, draws the next on EVERY completed play,
# and shows LEVEL n (Seven Skies + Rooftop in their HUDs;
# Stack Tower on its briefing stat chips since its redesign).
# Rooftop's stages are authored
# tile data on this same rotation (the platformer rebuild
# retired its seeded generator and the ULP clamp with it — the
# data-invariant unit tests + the stress bed's bot are the
# regression now; a Rooftop spec is just theme band +
# countdown); Stack Tower's logic takes a level Config
# (level 1 == the standard config).
arcade_src = open(os.path.join(ROOT, "DailyGames", "ArcadeLevels.swift")).read() \
    if os.path.exists(os.path.join(ROOT, "DailyGames", "ArcadeLevels.swift")) else ""
arcade_tests_src = open(os.path.join(ROOT, "DailyGamesTests", "ArcadeLevelsTests.swift")).read() \
    if os.path.exists(os.path.join(ROOT, "DailyGamesTests", "ArcadeLevelsTests.swift")) else ""
check("Arcade level banks: 15 ramped levels per game + per-account shuffled-block rotation in ArcadeLevels.swift; all three games deal per play and show LEVEL (Seven Skies + Rooftop in their HUD chips; Stack Tower on its briefing stat chips since the redesign replaced its chip HUD with the big floor count — see the Stack Tower redesign check); Rooftop stages are authored tile data on the same rotation (its spec is theme band + countdown formula; the retired generator's ULP-clamp pins are gone with the generator); Stack Tower logic takes a level Config",
      "static let levelCount = 15" in arcade_src
      and "struct ArcadeLevelRotation" in arcade_src
      and "enum ArcadeLevelStore" in arcade_src
      and 'SeededShuffle.fnv1a("arcadelevels-' in arcade_src
      and "schedule(level:" in skies_src
      and "var level: Int?" in skies_src
      and 'hudChip("LEVEL \\(level)")' in skies_src
      and "ArcadeLevelStore.drawNext(for: .sevenSkies)" in skies_src
      and "enum RooftopLevels" in runner_src
      and "timeLimit: 150 + 6 * l" in arcade_src
      and "ArcadeLevelStore.drawNext(for: .rooftopRunner)" in runner_src
      and 'hudChip("LEVEL \\(level)")' in runner_src
      and "struct Config: Equatable" in tower_src
      and "ArcadeLevelStore.drawNext(for: .stackTower)" in tower_src
      and 'statChip("LEVEL", "\\(dealtLevel)")' in tower_src
      and "func testRotationDealsEveryLevelOncePerBlock" in arcade_tests_src
      and "func testRooftopLevelsSatisfyDataInvariants" in arcade_tests_src
      and "func testRooftopLevelDataDeterministicAndDistinct" in arcade_tests_src
      and "func testRooftopPowerStateMachine" in newtests_src,
      "")
check("Arcade daily attempts — HARD CAP (the user's orders, 2026-12-04: 3 plays a day per Arcade game, the day's high score counts; 'When we allow users to play just 3 games, that is it. Do not let them play but not count the score'): ONE shared rule — ArcadeAttemptStore + ArcadeRecordOutcome in ArcadeLevels.swift (maxRecordedPerDay = 3; a pre-store first-play recording counts as slot 1 via the hasRecord derivation; the outcome has ONE case, .recorded — there is no unrecorded outcome); a play may only BEGIN by claiming a slot: all three views' start functions guard on ArcadeAttemptStore.claimAttempt BEFORE any engine/phase exists, and each progress store's record takes the claimed attempt, storing the play only when it beats the day's best; briefings hide the start button when playsExhausted and the status reads 3 OF 3 PLAYS USED — COME BACK TOMORROW; end screens swap Play Again for the used-up block (playsUsedUpView) after the 3rd play; the word practice appears NOWHERE in the four sources; the shared free-games pool still counts the game+date ONCE (PremiumAccess.recordPlayed is idempotent per game+date, so recorded plays 2 and 3 never recount — pinned by the existing PremiumAccess unit test and the free-games bed); unit tests pin the cap for EVERY game (claims 1-2-3 then refused, a refusal changes nothing, attemptsLeft 0 = the views' used-up condition), the legacy derivation, claim-then-record best-of-3 for Rooftop + Stack Tower, and the Seven Skies recording-rule test pins claim-at-takeoff slots + daily best + the refused fourth claim",
      "enum ArcadeAttemptStore" in arcade_src
      and "static let maxRecordedPerDay = 3" in arcade_src
      and "enum ArcadeRecordOutcome" in arcade_src
      and "case recorded(attempt: Int, setDailyBest: Bool)" in arcade_src
      and "guard let attempt = ArcadeAttemptStore.claimAttempt(" in skies_src
      and "guard let attempt = ArcadeAttemptStore.claimAttempt(" in runner_src
      and "guard let attempt = ArcadeAttemptStore.claimAttempt(" in tower_src
      and "date: Date, attempt: Int) -> ArcadeRecordOutcome" in skies_src
      and "date: Date, attempt: Int) -> ArcadeRecordOutcome" in runner_src
      and "date: Date, attempt: Int) -> ArcadeRecordOutcome" in tower_src
      and "playsExhausted" in skies_src
      and "playsExhausted" in runner_src
      and "playsExhausted" in tower_src
      and "if !playsExhausted {" in skies_src
      and "if !playsExhausted {" in runner_src
      and "if !playsExhausted {" in tower_src
      and "if playsExhausted {" in skies_src
      and "if playsExhausted {" in runner_src
      and "if playsExhausted {" in tower_src
      and "playsUsedUpView" in skies_src
      and "playsUsedUpView" in runner_src
      and "playsUsedUpView" in tower_src
      and "COME BACK TOMORROW" in skies_src
      and "COME BACK TOMORROW" in runner_src
      and "COME BACK TOMORROW" in tower_src
      and ".practice" not in arcade_src + skies_src + runner_src + tower_src
      and "practice" not in (arcade_src + skies_src + runner_src + tower_src).lower()
      and "NEW DAILY BEST" in skies_src
      and "NEW DAILY BEST" in runner_src
      and "NEW DAILY BEST" in tower_src
      and "attemptsStatusText" in skies_src
      and "attemptsStatusText" in runner_src
      and "attemptsStatusText" in tower_src
      and "PremiumAccess.recordPlayed(game: .rareSeven, date: selectedDate)" in skies_src
      and "func testArcadeAttemptsCapAtThreePerDay" in arcade_tests_src
      and "func testArcadeAttemptsLegacyRecordCountsAsFirst" in arcade_tests_src
      and "func testRooftopDailyBestOfThreeAttempts" in arcade_tests_src
      and "func testStackTowerDailyBestOfThreeAttempts" in arcade_tests_src
      and "func testSevenSkiesRecordingRule" in tests_src
      and "no fourth play" in arcade_tests_src
      and "the fourth claim is refused" in tests_src,
      "")
check("Sleek finish (v3): AppTheme gains the panel/hairline tokens + sleekSurface; the shell surfaces use it (Home doors, hub rows, menu-adjacent cards, Account cards, onboarding rows, lock card) while the dotted stroke survives as the accent (pager pill + rules)",
      "static let panel = Color(red: 0.075, green: 0.075, blue: 0.086)" in glass_src
      and "static let hairline = Color.white.opacity(0.10)" in glass_src
      and "func sleekSurface(cornerRadius: CGFloat = 18)" in glass_src
      and content_src.count(".sleekSurface(") >= 3
      and acct_src.count(".sleekSurface(") >= 3
      and ".dottedSurface(cornerRadius: 999)" in content_src,
      "")

# App Store readiness round (2026-12-04): real StoreKit, stub
# sign-ins removed, price copy, Pro counters, back buttons,
# underscores, Home polish, Stack Tower briefing, privacy.
store_src = open(os.path.join(ROOT, "DailyGames", "ProStore.swift")).read()
_all_app_src = ""
for _d in ("DailyGames", "DailyGamesWidget"):
    for _dp, _dn, _fn in os.walk(os.path.join(ROOT, _d)):
        for _f in _fn:
            if _f.endswith(".swift"):
                _all_app_src += open(os.path.join(_dp, _f)).read() + "\n"
check("StoreKit LIVE (App Store readiness, 2026-12-04): ProStore.swift carries the StoreKit 2 service (Product.products, Transaction.currentEntitlements, Transaction.updates listener, AppStore.sync) behind the ProStoreServicing seam + the ProStore controller; the product id is exactly com.parthey.dailygames.pro.yearly; PremiumAccess.isProOwned reads the store entitlement cache alongside the legacy grants (grantLegacyPro — the test-era flag, no UI calls it); the app starts the store on launch/foreground; the test seam is GONE from every app/widget source (no buyProTestPurchase, no 'Test purchase' copy); unit tests pin the id, purchase-grants, cancel-grants-nothing, pending/failure, restore, and the legacy grant surviving a store refresh (scripted FakeProStoreService)",
      "ProStore.swift" in pbx
      and 'static let id = "com.parthey.dailygames.pro.yearly"' in store_src
      and "Product.products(for:" in store_src
      and "Transaction.currentEntitlements" in store_src
      and "Transaction.updates" in store_src
      and "AppStore.sync" in store_src
      and "protocol ProStoreServicing" in store_src
      and "final class ProStore: ObservableObject" in store_src
      and "storeEntitlementKey" in wg_src and "hasStoreEntitlement" in wg_src
      and "static func grantLegacyPro()" in wg_src
      and "ProStore.shared.start()" in app_src
      and "buyProTestPurchase" not in _all_app_src
      and "Test purchase" not in _all_app_src
      and "FakeProStoreService" in tests_src
      and "testStorePurchaseGrantsPro" in tests_src
      and "testStorePurchaseCancelGrantsNothing" in tests_src
      and "testStoreRestoreFindsEntitlement" in tests_src
      and "testLegacyGrantSurvivesStoreRefresh" in tests_src
      and "testProProductID" in tests_src,
      "")
check("Price copy (the user's order, 2026-12-04): Pro is $2.99/year EVERYWHERE — no $3 price reference survives in the app, widget, tests or README; the StoreKit fallback price text is $2.99/year; the perks bullet and Account copy agree",
      "$3/year" not in _all_app_src and "$3/yr" not in _all_app_src
      and "$3/month" not in readme_src and "$3/year" not in readme_src
      and 'fallbackPriceText = "$2.99/year"' in store_src
      and "One single fee — $2.99/year, everything covered" in pro_src
      and "unlimited — $2.99/year." in acct_src,
      "")
check("Pro players see NO free-games counters (the user's order, 2026-12-04): PremiumAccess.showsFreeGamesCounter = !isProOwned (entitlement or legacy grant alike); the Account counter + 20-block meter + offer line render only under it; the countdown pill routes through it (showCountdownWarning); unit test pins free-shows / Pro-hides from both grant sources",
      "static var showsFreeGamesCounter: Bool { !isProOwned }" in wg_src
      and "if PremiumAccess.showsFreeGamesCounter" in acct_src
      and "showsFreeGamesCounter && freeGamesLeft <= countdownThreshold" in wg_src
      and "func testProHidesFreeGamesCounters" in tests_src,
      "")
check("NO in-screen back buttons anywhere (the user's absolute order, 2026-12-04): onboarding's step-back button and its helper are DELETED; no chevron.backward / arrow.left / back-labelled in-screen navigation exists in any app or widget source; chevron.left appears EXACTLY twice in the codebase — the date pager's previous-day button (a date changer inside the pill, .plain — it stays) and the bottom bar's hierarchical BACK button (the user's later same-day navigation order — bar chrome, not an in-screen button)",
      "‹ Back" not in content_src and "backButton" not in content_src
      and "chevron.backward" not in _all_app_src
      and "arrow.left" not in _all_app_src
      and _all_app_src.count('Image(systemName: "chevron.left")') == 2
      and 'Image(systemName: "chevron.left")' in content_src,
      "")
check("NO underscores in user-facing words (the user's absolute order, 2026-12-04): every underscored display literal is GONE from app + widget sources (menu monoTitle, the DAILY GAMES wordmarks, Stack Tower's header + TOWER DOWN, Rooftop's labels, In Common's chrome lines, the widget title) — spaced forms everywhere; internal ids/raw values/storage keys untouched",
      all(s not in _all_app_src for s in ['"DAILY_WORD"', '"WORD_GAMES"', '"IN_COMMON"',
          '"DRAFT_FIVE"', '"RARE_SIX"', '"SEVEN_SKIES"', '"ROOFTOP_RUNNER"', '"STACK_TOWER"',
          '"DAILY_GAMES"', '"Daily_Games"', '"STACK_TOWER // ARCADE"', '"TOWER_DOWN"',
          '"Rooftop_Runner"', '"Create_four_groups_of_four"', '"Mistakes_remaining', '"Run_ended'])
      and '"STACK TOWER // ARCADE"' in tower_src
      and '"TOWER DOWN"' in tower_src
      and 'Text("DAILY GAMES")' in content_src
      and 'Text("Daily Games")' in widget_src,
      "")
check("Home polish (the user's order, 2026-12-04): the Home header (BOTH the doors and setup variants — onboarding's bigger mark is a different screen and is untouched) takes the modest bump — dotted mark 44 -> 52, title mono 15 -> 17; the two universe doors share ONE enter-button design: the Arcade door's (red mono ENTER on a faint red tint, red outline, no fill, no glow) — the enterFilled variant is gone",
      content_src.count("DotMatrixMark(size: 52)") == 2
      and "DotMatrixMark(size: 44)" not in content_src
      and content_src.count("AppTheme.mono(17, weight: .bold)") == 2
      and "enterFilled" not in content_src
      and "AppTheme.red.opacity(0.08), in: Capsule())" in content_src
      and "Capsule().strokeBorder(AppTheme.red.opacity(0.65), lineWidth: 1)" in content_src,
      "")
_tower_briefing = swift_block(tower_src, "private var briefingView")
check("Stack Tower BRIEFING (the user's order, 2026-12-04): the game opens on a briefing in Seven Skies' pattern — name, drawn mini-tower motif, how-to (drop / overhang falls / PERFECT keeps width + streak / a miss ends the run / score = floors), best, LEVEL line, PLAY n OF 3 status, ONE big red START STACKING button — and NEVER starts on its own: the phase inits .ready, loadDay resets to .ready, leaving mid-run abandons back to the briefing, and startRun() has exactly two call sites (the briefing button + game-over Play Again)",
      "private var briefingView" in tower_src
      and 'MicroLabel(text: "STACK TOWER // ARCADE")' in _tower_briefing
      and "miniTowerPreview" in _tower_briefing
      and "score is your floors" in _tower_briefing
      and "attemptsStatusText" in _tower_briefing
      and 'Text("START STACKING")' in _tower_briefing
      and _tower_briefing.index("miniTowerPreview") < _tower_briefing.index("score is your floors")
      and "@State private var phase: Phase = .ready" in tower_src
      and "phase = .ready" in tower_src
      and tower_src.count("startRun()") == 3,
      "")
check("Stack Tower REDESIGN (the user's approved preview, 2026-12-04 — 'make the stack game a little less fast and make it better UI'): SLOWER BLOCK — the effective sweep speed is the raw curve x 0.7 at every level and floor (StackTowerLogic.speedScale, applied in BOTH speed computations — the static curve and Config.speed — with the raw 3.0 cap scaled too; the bank still deals the raw curve and difficulty still rises via narrower starts; unit test pins the scaled curve at levels 1/8/15, the stress bed's speed mirror asserts the same); IN-GAME UI — the corner-chip HUD is GONE (no hudChip in the source): a big centred floor count (52pt mono) with its FLOORS label, the PERFECT xN streak pill under it while a streak lives (perfectStreak state, +1 on perfect, reset on a trim), the transient feedback word (PERFECT! / GOOD) flashed above the moving block, dotted guide lines (dash [2, 4]) on the BASE block's edges marking the stack zone, and the WIDTH readout (WIDTH n in sixteenths of the starting width, logic.widthUnits / widthFraction) with its shrinking bar over the DROP button; BRIEFING — the best / level / play lines are the dotted stat-chip row (BEST n FLOORS / LEVEL n / PLAY n OF 3) with the exhausted day's COME BACK TOMORROW status kept under it; briefing-first, tap-anywhere, the hard cap and the rotation are untouched (their own checks above)",
      "static let speedScale = 0.7" in tower_src
      and "speedScale * min(baseSpeed" in tower_src
      and "StackTowerLogic.speedScale" in tower_src
      and 'Text("\\(logic.floors)")' in tower_src
      and ".system(size: 52" in tower_src
      and '"PERFECT ×\\(perfectStreak)"' in tower_src
      and "@State private var perfectStreak = 0" in tower_src
      and "perfectStreak += 1" in tower_src
      and 'feedbackWord = "PERFECT!"' in tower_src
      and 'feedbackWord = "GOOD"' in tower_src
      and "dash: [2, 4]" in tower_src
      and "logic.tower[0]" in tower_src
      and '"WIDTH \\(logic.widthUnits)"' in tower_src
      and "var widthFraction" in tower_src
      and "var widthUnits" in tower_src
      and 'statChip("BEST", "\\(personalBest) FLOORS")' in tower_src
      and 'statChip("LEVEL", "\\(dealtLevel)")' in tower_src
      and 'statChip("PLAY"' in tower_src
      and "briefingStatChips" in _tower_briefing
      and "hudChip" not in tower_src
      and "func testStackTowerSpeedsAreScaledByTheRedesignFactor" in arcade_tests_src
      and "func testStackTowerWidthReadoutInSixteenths" in newtests_src,
      "")
_privacy_path = os.path.join(ROOT, "DailyGames", "PrivacyInfo.xcprivacy")
_privacy = plistlib.load(open(_privacy_path, "rb")) if os.path.exists(_privacy_path) else {}
_privacy_apis = _privacy.get("NSPrivacyAccessedAPITypes") or [{}]
check("Privacy manifest (App Store readiness, 2026-12-04): PrivacyInfo.xcprivacy exists in the app target's Resources — no tracking, NO collected data types, and the one required-reason API the app actually uses (UserDefaults, reason CA92.1); zero third-party SDKs, no networking/analytics to declare",
      os.path.exists(_privacy_path)
      and "PrivacyInfo.xcprivacy in Resources" in pbx
      and _privacy.get("NSPrivacyTracking") is False
      and _privacy.get("NSPrivacyCollectedDataTypes") == []
      and _privacy_apis[0].get("NSPrivacyAccessedAPIType") == "NSPrivacyAccessedAPICategoryUserDefaults"
      and _privacy_apis[0].get("NSPrivacyAccessedAPITypeReasons") == ["CA92.1"],
      "")

print()
failed = [r for r in results if not r[1]]
print(f"TOTAL: {len(results)} checks, {len(results)-len(failed)} passed, {len(failed)} failed")
if failed:
    sys.exit(1)
# Optional: --full also runs the permanent stress test beds — EVERY
# game has its own dedicated 5,000-case bed (the standing push rule,
# README "Build & run": no game ships without one):
#   Word Trio   validation/stress_test.py        (5,000 guess checks)
#   Group Four  validation/stress_group_four.py  (5,000 submissions)
#   Draft Five  validation/stress_draft_five.py  (5,000 actions)
#   Seven Skies validation/stress_seven_skies.py (5,000 schedules)
#   Rare Six    validation/stress_rare_six.py    (5,000 prompt plays)
# (Twin Two's bed left the gate with the game on 2026-12-04; the
# living copy runs in ~/workspace/twin-two-parked. Odd One's bed
# left the gate with the game the same day — removed completely,
# no park; git history is its archive.)
# Default behavior is unchanged: fast structural checks only. The
# push rule requires validate_structure.py --full (all five beds
# green) + both green GitHub workflows before any push counts as done.
if "--full" in sys.argv:
    import subprocess
    beds = [
        ("Word Trio", "stress_test.py"),
        ("Group Four", "stress_group_four.py"),
        ("Draft Five", "stress_draft_five.py"),
        ("Seven Skies", "stress_seven_skies.py"),
        ("Rare Six", "stress_rare_six.py"),
        ("Free games model", "stress_free_games.py"),
        ("Rooftop Runner", "stress_rooftop_runner.py"),
        ("Stack Tower", "stress_stack_tower.py"),
    ]
    worst = 0
    for game, script in beds:
        print()
        print(f"== --full: running {game} stress bed (5,000 checks) ==")
        sys.stdout.flush()
        rc = subprocess.call([sys.executable,
                              os.path.join(ROOT, "validation", script)])
        if rc != 0:
            print(f"== {game} stress bed FAILED (exit {rc}) ==")
            worst = rc if worst == 0 else worst
    if worst == 0:
        print()
        print("== --full: all stress beds PASS (5,000/5,000 each) ==")
    sys.exit(worst)
sys.exit(0)
