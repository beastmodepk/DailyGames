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
//   2. Fuzzy match second, with the anti-exploit guardrail: at most
//      ONE edit (insertion, deletion or substitution), the FIRST
//      LETTER may never change, and a typed answer of 3 letters or
//      fewer never fuzzy-matches (so a short typed word can never be
//      stretched into a different long answer, and typing the same
//      short word everywhere earns nothing).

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

    /// The bank entry a typed answer scores as, or nil when it is not
    /// a known correct answer in this bank. Exact/alias matches win
    /// over fuzzy ones; a fuzzy match must be unambiguous (if one-edit
    /// neighbours point at two different bank entries, it is refused
    /// rather than guessed).
    static func match(_ typed: String, in bank: [BankedAnswer]) -> BankedAnswer? {
        let target = normalize(typed)
        guard !target.isEmpty else { return nil }

        for entry in bank {
            if normalize(entry.canonical) == target { return entry }
            if entry.aliases.contains(where: { normalize($0) == target }) { return entry }
        }

        // Fuzzy guardrail: never for short words, never changing the
        // first letter, at most one edit.
        guard target.count > 3 else { return nil }
        var found: BankedAnswer?
        for entry in bank {
            let forms = [entry.canonical] + entry.aliases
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

/// The in-app answer keyboard shared by Draft Five and Rare Six —
/// the Word Trio treatment applied to free-text answers, at the
/// user's own suggestion (2026-12-02: "add the keyboard on the
/// bottom like Word Trio"). There is NO system TextField anywhere
/// in these two games any more, so there is no first responder, no
/// keyboard avoidance and no focus scrolling: the layout's height
/// budget is fully deterministic, which is what finally kills the
/// recurring black/void answer screens (the system keyboard's
/// avoidance shrink used to squeeze the board's ScrollView — the
/// only flexible element in the column — down to zero height,
/// leaving the fixed chrome over a void).
///
/// The keys ARE Word Trio's key views (WordleKeyView /
/// WordleSpecialKeyView, state nil), so the keyboards are visually
/// identical: three letter rows, the submit key and ⌫ flanking the
/// bottom letter row (where Word Trio puts ENTER and ⌫), and a
/// wide SPACE row underneath — answers here are free text and often
/// multi-word ("Fennec Fox", board-game titles). Letters append
/// uppercase, exactly as Word Trio displays them; AnswerMatcher is
/// case-insensitive, so this is purely cosmetic. No autocorrect or
/// predictive bar exists on a custom keyboard — fine, and
/// consistent with Word Trio.
struct AnswerKeyboardView: View {
    @Binding var text: String
    /// Submit key label: "DRAFT" in Draft Five, "✓" in Rare Six.
    let submitTitle: String
    let onSubmit: () -> Void

    private let rows = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
    /// Answers are short phrases; the cap keeps the display bar
    /// (and any accidental key-mashing) bounded.
    private let maxLength = 40

    var body: some View {
        VStack(spacing: 6) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 5) {
                    if row == "ZXCVBNM" {
                        WordleSpecialKeyView(title: submitTitle, tint: Color.green) { onSubmit() }
                    }
                    ForEach(Array(row), id: \.self) { ch in
                        WordleKeyView(letter: ch, state: nil) { tap(ch) }
                    }
                    if row == "ZXCVBNM" {
                        WordleSpecialKeyView(title: "⌫", tint: Color.green) { deleteLast() }
                    }
                }
            }
            AnswerSpaceKeyView { tapSpace() }
        }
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

/// The wide SPACE bar under the letter rows — same fill, radius
/// and shadow as Word Trio's keys, full width, a touch shorter.
struct AnswerSpaceKeyView: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("SPACE")
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.gray.opacity(0.15))
                .foregroundStyle(Color.primary)
                .cornerRadius(8)
                .shadow(color: Color.black.opacity(0.06), radius: 2, x: 0, y: 1)
                .font(.subheadline.bold())
        }
    }
}

/// The typed-answer display bar that sits directly above the
/// custom keyboard: the answer as typed so far (long answers
/// truncate at the head, so the freshest letters stay visible),
/// a placeholder when empty, and a slim cursor bar at the end.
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
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: 2, height: 22)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
