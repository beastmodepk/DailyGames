import Foundation
import SwiftUI

// Pro content — the Word Trio Pro Hard answer bank, ported
// verbatim from the Muse testbed (server/src/progames.ts),
// gated by the single Pro flag (PremiumAccess.isProOwned; the
// purchase flow is ProStore / StoreKit — see ProStore.swift) and counting
// a played game+date in the shared 20-free-games pool exactly
// like the standard boards (PremiumAccess.recordPlayed,
// idempotent per game+date). Group Four's decoy puzzles used to
// live here as the Pro set; since 2026-12-02 they ARE the
// standard Group Four set (see ConnectionsGame.swift) and no
// longer appear in this file.

/// The Word Trio Pro Hard bank: 195 answers drawn from the
/// standard Hard bank (200), keeping only words with at least one
/// look-alike twin in the 21,664-word dictionary (a valid word
/// exactly one letter different). The 5 dropped words — XYLEM,
/// IVORY, MYRRH, VODKA, AXIAL — have no twin and are NOT here.
/// Daily selection mirrors Hard over this bank:
/// abs(dayNumber * 31 + 202) % 195.
enum ProHardBank {
    // Stored as space-joined string chunks, split once — same
    // pattern (and trailing-space invariant) as WordLists.
    private static let raw: String = "JAZZY QUIRK ZILCH FUZZY JUMBO QUAFF VEXED WALTZ YACHT ZESTY FJORD GLYPH VYING JUNTA KAPPA LYMPH NYMPH OXIDE PIXEL QUELL " +
         "SLYLY TRYST UNZIP WRYLY XENON QUEEN ABYSS CRYPT GYPSY JIFFY QUOTA ARBOR FELLA ICING MIMIC NASAL QUASI DETER SQUAT FANNY " +
         "RODEO TABOO ANNOY QUAKE RACER STOUT MANIA PARRY SNIFF SQUID TERRA ABBOT DIZZY TUMMY BROOM EATER FROZE HITCH NYLON OZONE " +
         "ROTOR CROOK GENIE HUBBY LEDGE MOMMA NATAL TORSO BASAL ETHER GORGE LATEX MODEM PAPAL SNOOP ZEBRA COCKY EVADE MAXIM DITTO " +
         "OTTER REUSE AVANT EXERT AZURE CRAZE GEESE BOXED FOLLY LIBEL MAIZE SHEEN SLEEK DOGGY EERIE GEMMA BUGGY DODGY MAMMA GLOOM " +
         "BEIGE BUBBA EMERY OLLIE PIGGY TOXIN ASSAM CELLO LIPID UNDUE VERDE ASSAY GLAZE JOKED BANJO BEECH COMMA EVOKE LOWLY PETIT " +
         "POLIO EXPEL HELIX KNACK MAGNA MISSY POTTY BROOD DANDY DONNY EASED SAUNA SUEDE TIMID TWEED UNCUT KAYAK VIGIL ANNUM AROMA " +
         "LOTTO PROTO SISSY GIDDY KIDDO MELEE SERGE TEMPT WHIFF CHICO IONIC LORRY MATTY SASSY TONNE DEFER FLUFF LOTTA MAHAL REPEL " +
         "SWOOP TELLY WHOOP AMAZE DERRY DRIER FEMME FOGGY MAGMA NUTTY PLUMP BRITT CODEX PLAYA POSSE SAMBA HILLY LEECH SALLE SEINE " +
         "BAGGY GABBY NELLY STRUT THETA ZONED CARAT FILLY FOOTY HALAL MASSE PIXIE SEVER SNUFF AVIAN"
    static let answers: [String] = raw.split(separator: " ").map { String($0) }

    static func dailyWord(date: Date) -> String {
        let day = DailyWordProvider.dayNumber(for: date)
        return answers[abs(day * 31 + 202) % answers.count]
    }
}

/// Per-date Pro Hard progress, keyed separately from the standard
/// Hard board ("wordleprohard.<yyyy-MM-dd>") so the two boards
/// never share guesses.
enum ProHardProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).wordleprohard.\(GameCalendar.key(for: date))"
    }
    static func load(date: Date) -> [String] {
        let raw = UserDefaults.standard.string(forKey: key(date: date)) ?? ""
        return raw.isEmpty ? [] : raw.components(separatedBy: ",")
    }
    static func save(guesses: [String], date: Date) {
        UserDefaults.standard.set(guesses.joined(separator: ","), forKey: key(date: date))
    }
}

/// The gate shown at a Pro entry point (Word Trio Pro Hard —
/// Group Four's decoy set became the standard game on
/// 2026-12-02, so it has no gate) when Pro isn't owned — mirrors
/// the Muse testbed's ProGate: what Pro unlocks, the single
/// price, and the StoreKit purchase button. (The free-games lock
/// screens keep using ProLockView; this gate is only for the Pro
/// variant.)
/// The in-context Pro pitch shown ON TOP of a blocked Pro board
/// (Item D): the Pro variant is presented as a visible-but-blocked
/// Hard mode — a non-Pro user opens Pro Hard, SEES the board
/// rendered underneath (dimmed, blurred, non-interactive), and gets
/// this perks card above it with the purchase button right there.
/// Pro owners never see it: their boards play normally. (The plain
/// free-games lock screen is a different view — ProLockView — and is
/// unchanged.)
struct ProPerksCard: View {
    let onUnlocked: () -> Void
    @ObservedObject private var store = ProStore.shared

    /// Every claim is a real perk of the unified model: one Pro fee
    /// ($2.99/year) covering unlimited play in all five games. The
    /// two Pro variants stay playable for Pro owners, but their
    /// advertising bullets were removed on the user's order
    /// (2026-12-02) — copy only. Keep this list truthful to
    /// PremiumAccess.
    static let perks = [
        "Unlimited play in all games after your 20 free games",
        "Draft Five, Rare Six and Seven Skies included",
        "One single fee — $2.99/year, everything covered",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                Text("Upgrade to Pro to use it")
                    .font(.headline)
            }
            ForEach(Self.perks, id: \.self) { perk in
                HStack(alignment: .top, spacing: 6) {
                    Text("•").font(.caption.bold())
                    Text(perk).font(.caption)
                }
            }
            Button {
                Task {
                    await store.buy()
                    if store.isPro { onUnlocked() }
                }
            } label: {
                Text(store.isBusy ? "Working…" : "Go Pro — \(store.priceText)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(RedButtonStyle())
            .disabled(store.isBusy)
            if let note = store.note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .dottedSurface(cornerRadius: 14)
    }
}
