import Foundation

// Shared engine for Draft Five (the typed-answer game): pre-scored
// rarity banks + the matching rules it uses. (Seven Skies replaced
// Rare Seven, the other typed-answer game, in this release.)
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
