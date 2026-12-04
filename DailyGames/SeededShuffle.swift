import Foundation

// SeededShuffle — the suite's shared seeded shuffle. It lived in
// OddOneGame.swift until Odd One was removed completely
// (2026-12-04, user's order; no park copy — git history is its
// archive) and was extracted here untouched because Rare Six's
// block deal and ArcadeLevels' level seeds both run on it.

/// FNV-1a string hash + mulberry32 PRNG + Fisher-Yates shuffle —
/// byte-for-byte the Muse testbed's hashString / mulberry32 /
/// seededShuffle (server/src/games.ts), so seeded deals are
/// identical on both platforms for every date. (The seed string
/// is pure ASCII, so UTF-16 code units and bytes agree.)
enum SeededShuffle {
    static func fnv1a(_ s: String) -> UInt32 {
        var h: UInt32 = 2166136261
        for unit in s.utf16 {
            h ^= UInt32(unit)
            h = h &* 16777619
        }
        return h
    }

    static func shuffle<T>(_ items: [T], seed: UInt32) -> [T] {
        var a = seed
        var arr = items
        guard arr.count > 1 else { return arr }
        for i in stride(from: arr.count - 1, through: 1, by: -1) {
            a = a &+ 0x6D2B79F5
            var t = a
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            let rand = Double(t ^ (t >> 14)) / 4294967296.0
            let j = Int(rand * Double(i + 1))
            arr.swapAt(i, j)
        }
        return arr
    }
}
