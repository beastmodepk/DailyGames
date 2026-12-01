import Foundation
import SwiftUI

// Pro content — Group Four PRO puzzles and the Word Trio Pro Hard
// answer bank, ported verbatim from the Muse testbed
// (server/src/progames.ts). Both Pro features are gated by the
// single Pro flag (PremiumAccess.isProOwned; the purchase seam is
// PremiumAccess.buyProTestPurchase) and both count a played board
// date in the shared 15-free-days pool exactly like the standard
// boards (PremiumAccess.recordPlayed, idempotent per date).

/// One documented decoy in a Pro puzzle: the word genuinely
/// belongs to `home` (the final group) and plausibly appears to
/// fit `mimic` (another category in the same puzzle).
struct ProDecoy: Equatable {
    let word: String
    let home: String
    let mimic: String
}

enum ProConnectionsPuzzles {
    // Compact authoring, one string per puzzle: groups separated
    // by "|", each "Category:WORD,WORD,WORD,WORD", in tier order
    // 0,1,2,3. The final (tier 3) group hides the 2 decoys listed
    // in decoyRaw — validate_structure.py audits both.
    private static let raw: [String] = [
        "Fruits:APPLE,MANGO,PEACH,PLUM|Birds:EAGLE,ROBIN,OWL,CROW|___ bell:DOOR,DUMB,TACO,COW|Follow 'black':BERRY,BIRD,BOARD,JACK",
        "Farm animals:COW,PIG,SHEEP,GOAT|Breakfast drinks:COFFEE,TEA,COCOA,MILK|Living-room furniture:SOFA,ARMCHAIR,LAMP,RUG|Words after 'red':BULL,CARPET,HERRING,TAPE",
        "Trees:OAK,MAPLE,BIRCH,ELM|Planets:MARS,VENUS,JUPITER,MERCURY|Desserts:CAKE,COOKIE,BROWNIE,FUDGE|Follow 'apple':PINE,PIE,SAUCE,CIDER",
        "Precious metals:GOLD,SILVER,BRONZE,PLATINUM|Olympic sports:SWIMMING,FENCING,ARCHERY,ROWING|Weather:SNOW,WIND,HAIL,SLEET|Follow 'heavy':METAL,RAIN,DUTY,HEART",
        "Insects:ANT,BEE,WASP,MOTH|Flowers:ROSE,TULIP,DAISY,LILY|Dairy products:MILK,CHEESE,YOGURT,CREAM|___ fly:BUTTER,DRAGON,HOUSE,FIRE",
        "Vegetables:CARROT,ONION,CORN,PEAS|Shapes:CIRCLE,SQUARE,OVAL,TRIANGLE|Gems:RUBY,PEARL,OPAL,JADE|Follow 'sweet':POTATO,HEART,TEA,TOOTH",
        "Ocean animals:SHARK,WHALE,SHRIMP,OCTOPUS|Desserts:CAKE,PIE,COOKIE,BROWNIE|Kitchen items:SPOON,FORK,KNIFE,PLATE|___ cake:PAN,CHEESE,CRAB,RICE",
        "Furniture:SOFA,LAMP,DESK,STOOL|Body parts:HAND,FOOT,HEAD,NOSE|Transport:CAR,BUS,TRAIN,PLANE|Follow 'arm':CHAIR,PIT,BAND,WRESTLE",
        "Breakfast foods:EGG,BACON,TOAST,WAFFLE|Farm animals:COW,PIG,SHEEP,GOAT|Accessories:HAT,SCARF,GLOVES,BELT|___ dog:HOT,CORN,BULL,WATCH",
        "Bodies of water:RIVER,LAKE,OCEAN,POND|Clothing:SHIRT,PANTS,DRESS,HAT|Music genres:ROCK,JAZZ,POP,BLUES|Follow 'rock':BAND,POOL,SALT,BOTTOM",
        "Farm animals:PIG,SHEEP,GOAT,HORSE|Jobs:DOCTOR,TEACHER,CHEF,PILOT|Citrus fruits:LEMON,LIME,ORANGE,GRAPEFRUIT|Follow 'mad':SCIENTIST,COW,HATTER,MAX",
        "Holidays:CHRISTMAS,DIWALI,EASTER,HANUKKAH|Classic elements:FIRE,WATER,EARTH,AIR|Sports:SOCCER,TENNIS,GOLF,RUGBY|Follow 'snow':DAY,BALL,MAN,FLAKE",
        "Kitchen items:FORK,KNIFE,PLATE,MUG|Sports:SOCCER,GOLF,RUGBY,BOXING|Weather:RAIN,SNOW,WIND,HAIL|Follow 'table':SPOON,TENNIS,CLOTH,SALT",
        "Colors:RED,GREEN,BLACK,YELLOW|Body parts:HAND,HEAD,NOSE,ELBOW|In a classroom:DESK,BOOK,PEN,RULER|___ print:BLUE,FOOT,NEWS,VOICE",
    ]

    // One string per puzzle: "WORD~home~mimic|WORD~home~mimic".
    private static let decoyRaw: [String] = [
        "BERRY~Follow 'black'~Fruits|BIRD~Follow 'black'~Birds",
        "BULL~Words after 'red'~Farm animals|CARPET~Words after 'red'~Living-room furniture",
        "PINE~Follow 'apple'~Trees|PIE~Follow 'apple'~Desserts",
        "METAL~Follow 'heavy'~Precious metals|RAIN~Follow 'heavy'~Weather",
        "BUTTER~___ fly~Dairy products|HOUSE~___ fly~Insects",
        "POTATO~Follow 'sweet'~Vegetables|HEART~Follow 'sweet'~Shapes",
        "CRAB~___ cake~Ocean animals|PAN~___ cake~Kitchen items",
        "CHAIR~Follow 'arm'~Furniture|PIT~Follow 'arm'~Body parts",
        "BULL~___ dog~Farm animals|WATCH~___ dog~Accessories",
        "BAND~Follow 'rock'~Music genres|POOL~Follow 'rock'~Bodies of water",
        "SCIENTIST~Follow 'mad'~Jobs|COW~Follow 'mad'~Farm animals",
        "DAY~Follow 'snow'~Holidays|BALL~Follow 'snow'~Sports",
        "SPOON~Follow 'table'~Kitchen items|TENNIS~Follow 'table'~Sports",
        "BLUE~___ print~Colors|FOOT~___ print~Body parts",
    ]

    static let all: [ConnectionsPuzzle] = raw.map { line in
        let groups = line.components(separatedBy: "|").enumerated().map { idx, part in
            let kv = part.split(separator: ":", maxSplits: 1)
            return ConnectionsGroup(category: String(kv[0]),
                                    words: kv[1].components(separatedBy: ","),
                                    level: idx)
        }
        return ConnectionsPuzzle(groups: groups)
    }

    static let decoys: [[ProDecoy]] = decoyRaw.map { line in
        line.components(separatedBy: "|").map { entry in
            let parts = entry.components(separatedBy: "~")
            return ProDecoy(word: parts[0], home: parts[1], mimic: parts[2])
        }
    }

    /// Same daily rotation slot as the standard Group Four set.
    static func daily(date: Date) -> ConnectionsPuzzle {
        let day = Int(date.timeIntervalSince1970 / 86400)
        return all[abs(day) % all.count]
    }
}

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

/// Per-date Group Four Pro progress, keyed separately from the
/// standard board ("connections-pro.<yyyy-MM-dd>.*"), same shape
/// and re-matching rules as ConnectionsProgress.
enum ProConnectionsProgress {
    private static func key(_ field: String, date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).connections-pro.\(GameCalendar.key(for: date)).\(field)"
    }
    static func load(date: Date, puzzle: ConnectionsPuzzle) -> ConnectionsProgress.Saved? {
        let d = UserDefaults.standard
        guard d.object(forKey: key("mistakes", date: date)) != nil else { return nil }
        let categories = (d.string(forKey: key("solved", date: date)) ?? "")
            .components(separatedBy: "|").filter { !$0.isEmpty }
        let solved = puzzle.groups.filter { categories.contains($0.category) }
            .sorted { $0.level < $1.level }
        let remainingRaw = d.string(forKey: key("remaining", date: date)) ?? ""
        let remaining = remainingRaw.isEmpty ? [] : remainingRaw.components(separatedBy: ",")
        return ConnectionsProgress.Saved(solved: solved, remaining: remaining,
                     mistakes: d.integer(forKey: key("mistakes", date: date)),
                     finished: d.bool(forKey: key("finished", date: date)),
                     won: d.bool(forKey: key("won", date: date)))
    }
    static func save(date: Date, solved: [ConnectionsGroup], remaining: [String],
                     mistakes: Int, finished: Bool, won: Bool) {
        let d = UserDefaults.standard
        d.set(solved.map { $0.category }.joined(separator: "|"), forKey: key("solved", date: date))
        d.set(remaining.joined(separator: ","), forKey: key("remaining", date: date))
        d.set(mistakes, forKey: key("mistakes", date: date))
        d.set(finished, forKey: key("finished", date: date))
        d.set(won, forKey: key("won", date: date))
    }
}

/// The gate shown at a Pro entry point (Group Four Pro puzzles,
/// Word Trio Pro Hard) when Pro isn't owned — mirrors the Muse
/// testbed's ProGate: what Pro unlocks, the single price, and the
/// test-purchase button. (The day-16 lock screens keep using
/// ProLockView; this gate is only for the Pro decoy features.)
/// The in-context Pro pitch shown ON TOP of a blocked Pro board
/// (Item D): the Pro variants are presented as a visible-but-blocked
/// Hard mode — a non-Pro user opens Hard / Pro Hard, SEES the puzzle
/// rendered underneath (dimmed, blurred, non-interactive), and gets
/// this perks card above it with the purchase button right there.
/// Pro owners never see it: their boards play normally. (The plain
/// day-16 lock screen is a different view — ProLockView — and is
/// unchanged.)
struct ProPerksCard: View {
    let onBuy: () -> Void

    /// Every claim is a real perk of the unified model: one Pro fee
    /// ($3/month) covering unlimited play in all six games plus the
    /// two Pro variants. Keep this list truthful to PremiumAccess.
    static let perks = [
        "Unlimited play in all six games after your 15 free days",
        "Group Four Hard puzzles with decoy words that belong to only one group",
        "Word Trio Pro Hard — every answer has a look-alike twin",
        "Draft Five, Seven Skies, Rare Seven and Rare Six included",
        "One single fee — $3/month, everything covered",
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
            Button(action: onBuy) {
                Text("Go Pro — $3/month")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            Text("Test purchase — no charge")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .glassSurface(cornerRadius: 16)
    }
}
