import json, os, re, sys, plistlib
import xml.etree.ElementTree as ET
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
pbx_path = os.path.join(ROOT, "SaySplit.xcodeproj/project.pbxproj")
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
    # figure folder from group path: app files under SaySplit/, tests under SaySplitTests/
    cands = [os.path.join(ROOT, "SaySplit", path), os.path.join(ROOT, "SaySplitTests", path),
             os.path.join(ROOT, "WordGamesWidget", path)]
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
with open(os.path.join(ROOT, "SaySplit/Info.plist"), "rb") as fh:
    info = plistlib.load(fh)
check("Info.plist parses (plistlib)", True, f"{len(info)} keys")
check("Info.plist: NSMicrophoneUsageDescription present", bool(info.get("NSMicrophoneUsageDescription")), "")
check("Info.plist: NSSpeechRecognitionUsageDescription present", bool(info.get("NSSpeechRecognitionUsageDescription")), "")

# 10. asset catalog JSON parses
json_files = []
for dirpath, dirs, files in os.walk(os.path.join(ROOT, "SaySplit/Assets.xcassets")):
    for f in files:
        if f == "Contents.json":
            p = os.path.join(dirpath, f)
            json.load(open(p)); json_files.append(p)
check("asset catalog Contents.json files parse as JSON", True, f"{len(json_files)} files")

# 11. scheme XML parses and its BlueprintIdentifiers exist in pbxproj
scheme = open(os.path.join(ROOT, "SaySplit.xcodeproj/xcshareddata/xcschemes/SaySplit.xcscheme")).read()
ET.fromstring(scheme)
blueprints = set(re.findall(r'BlueprintIdentifier = "([0-9A-F]{24})"', scheme))
check("scheme XML parses; blueprint ids defined in pbxproj", blueprints <= set(defcount) and len(blueprints) == 3, f"blueprints={blueprints}")
check("scheme has Testables for SaySplitTests", "SaySplitTests.xctest" in scheme and "<Testables>" in scheme, "")

# 12. CI workflow sanity
wf = open(os.path.join(ROOT, ".github/workflows/build.yml")).read()
check("CI workflow: macos runner + xcodebuild + signing disabled",
      "macos-" in wf and "xcodebuild build" in wf and "CODE_SIGNING_ALLOWED=NO" in wf, "")

# 13. build settings spot checks
for token in ["IPHONEOS_DEPLOYMENT_TARGET = 17.0", "PRODUCT_BUNDLE_IDENTIFIER = com.parthey.saysplit;",
              "INFOPLIST_FILE = SaySplit/Info.plist;", "GENERATE_INFOPLIST_FILE = NO;",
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

dict_src = open(os.path.join(ROOT, "SaySplit/WordDictionary.swift")).read()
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

wg_text = open(os.path.join(ROOT, "SaySplit/WordGame.swift")).read()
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

# 15. typed-answer game banks (Rare Seven + Draft Five): EXACT token
# audit of the compact bank strings embedded in the Swift sources.
# Format: ("Name", "Canonical~points~alias1,alias2|Canonical~points|...")
# — parsed field-by-field and compared whole-token, never substring.
# The banks are embedded verbatim from the Muse testbed's exported
# bank files (~/workspace/word-games-banks/), so the audit also pins
# the cross-platform reference points Muse verified live.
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
    t = open(os.path.join(ROOT, "SaySplit", filename)).read()
    return [(name, parse_answer_bank(raw)) for name, raw in
            re.findall(r'^\s+\("(.*?)", "(.*?)"\),$', t, re.M)]

TIERS = {10, 25, 40, 60, 85, 100}

rs_banks = load_game_banks("RareSevenGame.swift")
rs_ok = len(rs_banks) == 14
rs_detail = []
for name, bank in rs_banks:
    dist = Counter(a["tier"] for a in bank)
    ok = (len(bank) == 36 and all(dist[t] == 6 for t in TIERS)
          and all(a["tier"] in TIERS and a["answer"] for a in bank))
    rs_ok = rs_ok and ok
    rs_detail.append(f"{len(bank)}")
check("Rare Seven banks: 14 prompts x 36 answers, exactly 6 per tier, all six tiers",
      rs_ok, f"counts={rs_detail}")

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

rs_clean, rs_clean_detail = banks_clean(rs_banks)
check("Rare Seven banks: no duplicate canonical answers, no alias collisions (normalised)",
      rs_clean, rs_clean_detail)
df_clean, df_clean_detail = banks_clean(df_banks)
check("Draft Five banks: no duplicate canonical answers, no alias collisions (normalised)",
      df_clean, df_clean_detail)

# Cross-platform reference points (verified live against the Muse
# testbed for 2026-11-30, dayNumber 20787, 20787 % 14 == 11): the
# Draft category at index 11 is "Board games" and its most obvious
# answer — the House's opening pick — is "Monopoly"; Rare Seven's
# rotation starting at index 11 deals prompt 11 first.
ref_ok = (len(df_banks) == 14 and df_banks[11][0] == "Board games"
          and df_banks[11][1][0]["answer"] == "Monopoly"
          and len(rs_banks) == 14
          and rs_banks[11][0] == "Name a colour someone might paint a bedroom wall")
check("new-game banks: cross-platform reference points (index 11 = Board games / Monopoly; Rare Seven prompt 11)",
      ref_ok, "")

# 16. home-screen widget (Item 7): the extension target exists in
# the project and is embedded in the app; both sides carry the App
# Group entitlement; the deep-link scheme is registered; the
# widget's own files are on disk; the scheme builds the widget.
pbx = open(os.path.join(ROOT, "SaySplit.xcodeproj", "project.pbxproj")).read()
check("widget: WordGamesWidget app-extension target exists in the project",
      "WordGamesWidget" in pbx and "com.apple.product-type.app-extension" in pbx
      and "com.parthey.saysplit.widget" in pbx, "")
check("widget: app target embeds the extension (Embed App Extensions phase + dependency)",
      "Embed App Extensions" in pbx and "dstSubfolderSpec = 13" in pbx
      and "WordGamesWidget.appex in Embed App Extensions" in pbx, "")
app_ent = open(os.path.join(ROOT, "SaySplit", "SaySplit.entitlements")).read()
wgt_ent_path = os.path.join(ROOT, "WordGamesWidget", "WordGamesWidget.entitlements")
wgt_ent = open(wgt_ent_path).read() if os.path.exists(wgt_ent_path) else ""
check("widget: App Group group.com.parthey.saysplit in BOTH app and widget entitlements",
      "group.com.parthey.saysplit" in app_ent and "group.com.parthey.saysplit" in wgt_ent, "")
info_plist = open(os.path.join(ROOT, "SaySplit", "Info.plist")).read()
scheme_xml = open(os.path.join(ROOT, "SaySplit.xcodeproj", "xcshareddata",
                                 "xcschemes", "SaySplit.xcscheme")).read()
check("widget: wordgames URL scheme registered, widget files on disk, scheme builds the widget",
      "<string>wordgames</string>" in info_plist
      and os.path.exists(os.path.join(ROOT, "WordGamesWidget", "WordGamesWidget.swift"))
      and os.path.exists(os.path.join(ROOT, "WordGamesWidget", "Info.plist"))
      and "WordGamesWidget.appex" in scheme_xml, "")

# 17. Pro content (Item C): Group Four Pro puzzles + decoy table and
# the Word Trio Pro Hard bank, ported verbatim from the Muse testbed
# (server/src/progames.ts). Audited exactly, token by token.
pro_src = open(os.path.join(ROOT, "SaySplit", "ProGames.swift")).read()

def swift_string_block(src, marker):
    s = src.index(marker)
    e = src.index("\n    ]", s)
    return re.findall(r'"((?:[^"\\]|\\.)*)"', src[s:e])

pro_raw = swift_string_block(pro_src, "private static let raw: [String]")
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
check("Pro Group Four puzzles: 14 puzzles x 4 groups x 4 words, 16 unique words each",
      pro_ok, f"counts={pro_detail}")

decoy_raw = swift_string_block(pro_src, "private static let decoyRaw: [String]")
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
check("Pro Group Four decoys: exactly 2 per puzzle, each in the final group, home = final category, mimic present and not containing it",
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

conn_src = open(os.path.join(ROOT, "SaySplit", "ConnectionsGame.swift")).read()
wordle_src = open(os.path.join(ROOT, "SaySplit", "WordleView.swift")).read()
check("Pro wiring: Group Four and Word Trio both present the Pro gate (buyPro seam) and deal the Pro boards",
      'ProGateView(featureLabel: "Pro puzzles")' in conn_src
      and "ProConnectionsPuzzles.daily" in conn_src
      and 'ProGateView(featureLabel: "Pro Hard")' in wordle_src
      and "ProHardBank.dailyWord" in wordle_src
      and "buyProTestPurchase" in conn_src and "buyProTestPurchase" in wordle_src,
      "")

print()
failed = [r for r in results if not r[1]]
print(f"TOTAL: {len(results)} checks, {len(results)-len(failed)} passed, {len(failed)} failed")
if failed:
    sys.exit(1)
# Optional: --full also runs the permanent stress test bed
# (validation/stress_test.py — 1,000 fills x 5 guesses = 5,000 checks
# against the app's own dictionary, banks and rules). Default behavior
# is unchanged: fast structural checks only. The push rule in the
# README requires validate_structure.py + the stress bed + both green
# GitHub workflows before any push counts as done.
if "--full" in sys.argv:
    import subprocess
    print()
    print("== --full: running stress test bed (5,000 checks) ==")
    sys.stdout.flush()
    sys.exit(subprocess.call([sys.executable,
                              os.path.join(ROOT, "validation", "stress_test.py")]))
sys.exit(0)
