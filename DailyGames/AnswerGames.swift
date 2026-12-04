import Foundation
import SwiftUI

// Shared engine for the typed-answer games (Draft Five and
// Rare Six): pre-scored rarity banks + the matching rules they
// use.
// Every accepted answer is pre-scored in a bank — no AI at
// runtime, works offline, mirrors the Muse web testbed exactly.
//
// MATCHING RULES (identical in both games, and in Muse):
//   1. Exact / alias match first, after normalising case, surrounding
//      whitespace and punctuation.
//   2. Core-name match second: a canonical carrying a generic
//      leading word ("Mount", "The") or trailing descriptor
//      ("National Park", "Desert", "Falls", "Ocean", "Sea",
//      "Bridge", "Tea", "Berry", "National Monument") also matches
//      its stripped CORE — "Acadia" for "Acadia National Park",
//      "Rainier" for "Mount Rainier" — and the reverse, a long
//      typed form against a short canonical ("Mount Denali" for
//      "Denali"). Guards: the core must be at least 4 characters,
//      a core shared by two entries in the bank is refused rather
//      than guessed, and the descriptor alone never matches.
//      ("Mt" typed for "Mount" is expanded before matching.)
//   3. Fuzzy match last, with the anti-exploit guardrail: at most
//      ONE edit (insertion, deletion or substitution), the FIRST
//      LETTER may never change, and a typed answer of 3 letters or
//      fewer never fuzzy-matches (so a short typed word can never be
//      stretched into a different long answer, and typing the same
//      short word everywhere earns nothing). Core names (rule 2)
//      are fuzzy forms too, so a typo of the short form still lands.

/// Rarity tiers: the rarer the answer, the more it scores.
enum RarityTier: Int, CaseIterable, Equatable {
    case common = 10
    case uncommon = 25
    case rare = 40
    case deepCut = 60
    case buried = 85
    case oneInAMillion = 100

    var points: Int { rawValue }

    var label: String {
        switch self {
        case .common: return "Common"
        case .uncommon: return "Uncommon"
        case .rare: return "Rare"
        case .deepCut: return "Deep Cut"
        case .buried: return "Buried"
        case .oneInAMillion: return "One in a Million"
        }
    }

    static func from(points: Int) -> RarityTier? {
        allCases.first { $0.rawValue == points }
    }
}

/// One pre-scored bank entry: the canonical answer, its rarity tier,
/// and any aliases that should match it exactly (e.g. "UK" for
/// "United Kingdom").
struct BankedAnswer: Equatable {
    let canonical: String
    let tier: RarityTier
    let aliases: [String]

    init(_ canonical: String, _ tier: RarityTier, aliases: [String] = []) {
        self.canonical = canonical
        self.tier = tier
        self.aliases = aliases
    }
}

/// Parses the compact bank format both answer games store their
/// banks in: entries joined by "|", fields by "~" —
/// "Canonical~points~alias1,alias2" (the aliases field is omitted
/// when empty). Compact strings keep the banks auditable as exact
/// tokens (validation/validate_structure.py) and keep the Swift
/// type-checker away from giant struct literals. The banks are
/// embedded verbatim from the Muse testbed's exported bank files
/// (~/workspace/word-games-banks/), so both platforms deal identical
/// prompts/categories and score identically.
enum BankParser {
    static func parse(_ raw: String) -> [BankedAnswer] {
        raw.split(separator: "|").map { entry in
            let parts = entry.split(separator: "~", omittingEmptySubsequences: false)
            let points = parts.count > 1 ? Int(parts[1]) ?? 10 : 10
            let tier = RarityTier.from(points: points) ?? .common
            let aliases = parts.count > 2
                ? parts[2].split(separator: ",").map { String($0) }
                : []
            return BankedAnswer(String(parts[0]), tier, aliases: aliases)
        }
    }
}

enum AnswerMatcher {
    /// Lowercase, drop punctuation, collapse whitespace.
    static func normalize(_ text: String) -> String {
        let lowered = text.lowercased()
        let kept = lowered.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0) || $0 == " "
        }
        let collapsed = String(String.UnicodeScalarView(kept))
            .split(separator: " ", omittingEmptySubsequences: true)
            .joined(separator: " ")
        return collapsed
    }

    /// Generic leading words a player naturally drops (or adds):
    /// "Mount Rainier" is answered "Rainier", "Denali" is answered
    /// "Mount Denali", "The Frog Prince" is answered "Frog Prince".
    private static let leadingDescriptors = ["mount", "the"]

    /// Generic trailing descriptors a player naturally drops (or
    /// adds): "Acadia National Park" is answered "Acadia", "Sahara
    /// Desert" is answered "Sahara", "Niagara Falls" is answered
    /// "Niagara". The descriptor alone is never a form — stripping
    /// must leave a core of at least 4 characters (see coreName).
    private static let trailingDescriptors = [
        "national park", "national monument", "desert", "falls",
        "ocean", "sea", "bridge", "tea", "berry",
    ]

    /// The core name of an already-normalised string: the string
    /// with one generic leading word and/or one generic trailing
    /// descriptor stripped, or nil when nothing strips or the
    /// remainder is shorter than 4 characters (so "Mount Aso"
    /// yields no core — its bank carries the explicit alias "Aso"
    /// instead — and a bare descriptor can never be a core).
    static func coreName(of normalized: String) -> String? {
        var core = normalized
        for descriptor in leadingDescriptors {
            if core.hasPrefix(descriptor + " ") {
                core = String(core.dropFirst(descriptor.count + 1))
                break
            }
        }
        for descriptor in trailingDescriptors {
            if core.hasSuffix(" " + descriptor) {
                core = String(core.dropLast(descriptor.count + 1))
                break
            }
        }
        guard core != normalized, core.count >= 4 else { return nil }
        return core
    }

    /// The bank entry a typed answer scores as, or nil when it is not
    /// a known correct answer in this bank. Exact/alias matches win
    /// over core-name matches, which win over fuzzy ones; core-name
    /// and fuzzy matches must both be unambiguous (if they point at
    /// two different bank entries, the answer is refused rather
    /// than guessed).
    static func match(_ typed: String, in bank: [BankedAnswer]) -> BankedAnswer? {
        let target = normalize(typed)
        guard !target.isEmpty else { return nil }

        // Typed forms: what the player typed, plus the "Mt"
        // abbreviation expanded ("Mt Rainier" is "Mount Rainier").
        var typedForms = [target]
        if target.hasPrefix("mt ") {
            typedForms.append("mount " + String(target.dropFirst(3)))
        }

        let canonicals = bank.map { normalize($0.canonical) }
        let cores = bank.map { coreName(of: normalize($0.canonical)) }
        // A core shared by two entries in the bank is poisoned:
        // matches through it are refused, never guessed (the same
        // discipline as the fuzzy ambiguity rule).
        var coreCounts: [String: Int] = [:]
        for core in cores.compactMap({ $0 }) {
            coreCounts[core, default: 0] += 1
        }
        func liveCore(_ index: Int) -> String? {
            guard let core = cores[index], coreCounts[core] == 1 else { return nil }
            return core
        }

        // 1. Exact / alias match.
        for form in typedForms {
            for (index, entry) in bank.enumerated() {
                if canonicals[index] == form { return entry }
                if entry.aliases.contains(where: { normalize($0) == form }) { return entry }
            }
        }

        // 2. Core-name match: the typed answer is an entry's core
        // ("Acadia"), or the typed answer's own core is an entry's
        // canonical ("Mount Denali" -> "Denali") or core (the same
        // place named with a different generic descriptor).
        var coreHits: [BankedAnswer] = []
        for (index, entry) in bank.enumerated() {
            let entryCore = liveCore(index)
            var hit = false
            for form in typedForms {
                if let entryCore, form == entryCore { hit = true }
                if let typedCore = coreName(of: form) {
                    if typedCore == canonicals[index] { hit = true }
                    if let entryCore, typedCore == entryCore { hit = true }
                }
            }
            if hit { coreHits.append(entry) }
        }
        if coreHits.count == 1 { return coreHits[0] }
        if coreHits.count > 1 { return nil }

        // 3. Fuzzy guardrail: never for short words, never changing
        // the first letter, at most one edit. Live core names are
        // fuzzy forms too, so a typo of the short form still lands.
        guard target.count > 3 else { return nil }
        var found: BankedAnswer?
        for (index, entry) in bank.enumerated() {
            var forms = [entry.canonical] + entry.aliases
            if let core = liveCore(index) { forms.append(core) }
            for form in forms {
                let candidate = normalize(form)
                guard candidate.first == target.first else { continue }
                if editDistance(target, candidate) == 1 {
                    if let existing = found, existing.canonical != entry.canonical {
                        return nil
                    }
                    found = entry
                }
            }
        }
        return found
    }

    /// Plain Levenshtein distance over characters.
    static func editDistance(_ a: String, _ b: String) -> Int {
        let xs = Array(a)
        let ys = Array(b)
        if xs.isEmpty { return ys.count }
        if ys.isEmpty { return xs.count }
        var previous = Array(0...ys.count)
        var current = [Int](repeating: 0, count: ys.count + 1)
        for i in 1...xs.count {
            current[0] = i
            for j in 1...ys.count {
                let cost = xs[i - 1] == ys[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[ys.count]
    }
}

// MARK: - Custom answer keyboard (no system keyboard, ever)

/// THE one keyboard for all three typed games — Word Trio, Draft
/// Five and Rare Six render THIS component and nothing else (the
/// user's order, 2026-12-02: "Make as same as word trio" — Draft
/// Five's keyboard felt different and its submit key didn't read
/// as an ENTER box). Layout, key sizes, spacing and behaviour are
/// Word Trio's, literally: VStack spacing 7, rows of WordleKeyView
/// (68pt — the unified grown size, state-tinted in Word Trio,
/// plain in the answer games),
/// and the wide WordleSpecialKeyView submit key + ⌫ flanking the
/// bottom letter row, exactly where Word Trio puts ENTER and ⌫.
/// The submit key keeps each game's own label ("ENTER" in
/// Word Trio, "✓" in Rare Six, "Pass" in Draft Five — the
/// Pass/Enter swap, 2026-12-02: Draft Five's ✓ moved up beside
/// its display bar and Pass took the wide key) at the same size
/// and in the same place. The answer
/// games add ONE thing Word Trio doesn't need — the wide SPACE
/// row underneath (answers are free text and often multi-word,
/// "Fennec Fox", board-game titles) — drawn by this same
/// component so it can never drift from the rows above it.
///
/// There is NO system TextField anywhere in these games, so there
/// is no first responder, no keyboard avoidance and no focus
/// scrolling: the layout's height budget is fully deterministic,
/// which is what finally kills the recurring black/void answer
/// screens (the system keyboard's avoidance shrink used to
/// squeeze the board's ScrollView — the only flexible element in
/// the column — down to zero height, leaving the fixed chrome
/// over a void). No autocorrect or predictive bar exists on a
/// custom keyboard — fine, and consistent with Word Trio.
struct GameKeyboardView: View {
    /// Submit key label: "ENTER" (Word Trio), "✓" (Rare Six),
    /// "Pass" (Draft Five, carrying the pass action — the swap)
    /// — same key, same place, own word.
    let submitTitle: String
    /// The answer games show the wide SPACE row; Word Trio doesn't.
    let showsSpaceRow: Bool
    /// Per-letter key state: Word Trio passes its feedback states;
    /// the answer games pass nil for every letter.
    let keyState: (Character) -> LetterState?
    let onKey: (Character) -> Void
    let onDelete: () -> Void
    let onSubmit: () -> Void
    let onSpace: () -> Void

    /// THE UNIFIED SIZE (user's order, 2026-12-03): ONE keyboard
    /// at ONE size for every game that types — Word Trio, Draft
    /// Five, Rare Six, Twin Two. The standard is the LARGE
    /// (grown) metrics Word Trio's keyboard grew to: 68pt letter
    /// rows. There is no natural/flexible duality any more and
    /// no container can stretch or shrink it: the letter height
    /// is a constant of the component, identical everywhere, and
    /// the layout tests MEASURE it identical in all four games.
    /// Totals: 218 without the SPACE row (3 × 68 + 2 × 7), 279
    /// with it (plus 7 + the 54pt space row).
    static let letterHeight: CGFloat = 68
    static let spaceHeight: CGFloat = 54
    static var totalHeightNoSpace: CGFloat { 3 * letterHeight + 2 * 7 }
    static var totalHeightWithSpace: CGFloat { totalHeightNoSpace + 7 + spaceHeight }

    private let rows = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]

    var body: some View {
        rows(letterHeight: Self.letterHeight, spaceHeight: Self.spaceHeight)
            .background { keyboardFrameReporter(letterHeight: Self.letterHeight) }
    }

    /// Self-measurement for the layout tests (see LayoutMetrics in
    /// ContentView.swift): report the keyboard's real global frame
    /// and the letter-row height in use, so tests can MEASURE
    /// that the unified 68pt rows are what every game actually
    /// renders and that the keyboard's bottom edge stays above
    /// the MENU zone.
    private func keyboardFrameReporter(letterHeight: CGFloat) -> some View {
        GeometryReader { geo in
            Color.clear
                .onAppear {
                    LayoutMetrics.reportKeyboard(frame: geo.frame(in: .global), letterHeight: letterHeight)
                }
                .onChange(of: geo.frame(in: .global)) { _, frame in
                    LayoutMetrics.reportKeyboard(frame: frame, letterHeight: letterHeight)
                }
        }
    }

    private func rows(letterHeight: CGFloat, spaceHeight: CGFloat) -> some View {
        VStack(spacing: 7) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 5) {
                    if row == "ZXCVBNM" {
                        // The submit key is an OK key — solid red
                        // (Dot Matrix) — EXCEPT Draft Five's PASS,
                        // which keeps the dotted outline and wears
                        // red as its label alone.
                        WordleSpecialKeyView(title: submitTitle,
                                             tint: AppTheme.red,
                                             redFill: submitTitle != "Pass",
                                             height: letterHeight) { onSubmit() }
                    }
                    ForEach(Array(row), id: \.self) { ch in
                        WordleKeyView(letter: ch, state: keyState(ch), height: letterHeight) { onKey(ch) }
                    }
                    if row == "ZXCVBNM" {
                        WordleSpecialKeyView(title: "⌫", tint: Color.white, height: letterHeight) { onDelete() }
                    }
                }
            }
            if showsSpaceRow {
                AnswerSpaceKeyView(height: spaceHeight) { onSpace() }
            }
        }
    }
}

/// The free-text answer keyboard for Draft Five and Rare Six: a
/// thin adapter over the shared GameKeyboardView that owns the
/// text-editing rules (letters append uppercase — matching is
/// case-insensitive, so this is purely cosmetic, exactly as Word
/// Trio displays them; SPACE never leads or doubles; answers are
/// capped so the display bar and accidental key-mashing stay
/// bounded). All layout lives in GameKeyboardView.
struct AnswerKeyboardView: View {
    @Binding var text: String
    /// Wide-key label: "✓" in Rare Six; "Pass" in Draft Five
    /// (where the key carries the pass action — the swap).
    let submitTitle: String
    let onSubmit: () -> Void

    /// Answers are short phrases; the cap keeps the display bar
    /// (and any accidental key-mashing) bounded.
    private let maxLength = 40

    var body: some View {
        GameKeyboardView(
            submitTitle: submitTitle,
            showsSpaceRow: true,
            keyState: { _ in nil },
            onKey: { tap($0) },
            onDelete: { deleteLast() },
            onSubmit: onSubmit,
            onSpace: { tapSpace() }
        )
    }

    private func tap(_ ch: Character) {
        guard text.count < maxLength else { return }
        text.append(ch)
    }

    private func tapSpace() {
        guard !text.isEmpty, !text.hasSuffix(" "), text.count < maxLength else { return }
        text.append(" ")
    }

    private func deleteLast() {
        guard !text.isEmpty else { return }
        text.removeLast()
    }
}

/// The wide SPACE bar under the letter rows — same dotted
/// outline as the keys, full width, at the unified space-row
/// height (54 — see GameKeyboardView's unified metrics).
struct AnswerSpaceKeyView: View {
    var height: CGFloat = 54
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("SPACE")
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .background {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.clear)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                        )
                }
                .foregroundStyle(Color.white)
                .font(AppTheme.mono(12))
                .tracking(3)
        }
    }
}

/// The typed-answer display bar — the readout strip of the
/// keyboard unit, sitting directly above the shared keyboard.
/// It is deliberately NOT a text field (the user's complaint,
/// 2026-12-02: the old bar "still reads as a system text field"):
/// no caret/cursor bar, no system-field chrome (it wears the
/// keys' own gray fill and radius, not secondarySystemBackground),
/// no tap-to-focus behaviour — it cannot be tapped into at all.
/// It only displays: the answer as typed so far (long answers
/// truncate at the head, so the freshest letters stay visible),
/// or the placeholder when empty.
struct AnswerDisplayBar: View {
    let text: String
    let placeholder: String

    var body: some View {
        HStack(spacing: 5) {
            Text(text.isEmpty ? placeholder : text)
                .font(.title3)
                .foregroundStyle(text.isEmpty ? Color.secondary : Color.primary)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 52)
        // Dot Matrix: the bar is bare black inside a firm SOLID
        // border (the approved preview's entry bar) — the one
        // solid outline in the chrome, so the readout never
        // reads as a dotted card.
        .background(Color.black,
                    in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.white.opacity(0.75), lineWidth: 1.5)
        )
    }
}
