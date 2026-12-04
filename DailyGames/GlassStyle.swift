import SwiftUI

/// The DOT MATRIX design system (user-approved, 2026-12-03 —
/// the page-by-page HTML preview he signed off with "all good
/// send it", replacing the glass revamp of the same day). The
/// language, applied app-wide:
///   • Ground: true black #0B0B0B everywhere (Seven Skies gets
///     a night-sky radial in the same family — its own file).
///   • Borders: DOTTED — white at ~40% — instead of solid card
///     borders, via `dottedSurface`; corner radius ~12–14 on
///     cards.
///   • Type: MONOSPACE for labels and chrome, letter-spaced,
///     with underscore styling (WORD_TRIO, SOLVED_IN_3,
///     FREE_GAMES_USED); bold sans for headlines, prompts,
///     scores and tile letters.
///   • ONE accent: red #E5322D, reserved for actions and
///     alerts — the MENU pill, ✓/OK keys, SUBMIT, BUY PRO,
///     the PASS label, the pager's chevrons, the impostor's
///     outline, storm outlines, the Account progress blocks.
///   • Game states are FLAT SOLID fills — no gradients
///     anywhere: green #3E7C46, amber #B98A2F, grey #262626
///     (tiles) / #333333 (keys). A selected Group Four tile is
///     solid white with black text; solved rows are solid
///     green; the impostor row wears a red outline.
///
/// The app renders in the DARK scheme throughout (the design
/// is a dark design): ContentView and the onboarding root pin
/// .preferredColorScheme(.dark).
///
/// UNIVERSES + SLEEK (2026-12-04): the shell surfaces (Home,
/// the two universe hubs, the menu, Account/onboarding cards)
/// take the v3 sleek finish — filled panels + hairlines via
/// `sleekSurface`; the games themselves keep the Dot Matrix
/// language above, untouched.
enum AppTheme {
    /// #0B0B0B — the ground, true black.
    static let background = Color(red: 0.043, green: 0.043, blue: 0.043)
    /// #E5322D — the ONE accent: actions and alerts only.
    static let red = Color(red: 0.898, green: 0.196, blue: 0.176)
    /// #3E7C46 — the "correct / scored" green, flat.
    static let green = Color(red: 0.243, green: 0.486, blue: 0.275)
    /// #B98A2F — the "present / warning" amber, flat.
    static let amber = Color(red: 0.725, green: 0.541, blue: 0.184)
    /// #262626 — the "absent" grey for board TILES, flat.
    static let absentTile = Color(red: 0.149, green: 0.149, blue: 0.149)
    /// #333333 — the "absent" grey for keyboard KEYS, flat.
    static let absentKey = Color(red: 0.200, green: 0.200, blue: 0.200)

    /// The dotted border ink: white at ~40%.
    static let dotted = Color.white.opacity(0.40)

    /// SLEEK FINISH (Universes build, user-approved v3 preview,
    /// 2026-12-04): the modern polish layered on the Dot Matrix
    /// identity — cards become CLEAN FILLED PANELS (#131316)
    /// with a HAIRLINE solid border (white 10%) and softer
    /// corners (18); the dotted line survives as an ACCENT only
    /// (the date pill, rules/dividers, storm outlines, the
    /// off-state toggles). In-game tiles, boards and the shared
    /// keyboard keep their flat Dot Matrix fills untouched.
    static let panel = Color(red: 0.075, green: 0.075, blue: 0.086)
    static let hairline = Color.white.opacity(0.10)
    /// A whisper of red glow under the primary actions (the v3
    /// preview's one flourish) — shadows only, never a fill.
    static let redGlow = Color(red: 0.898, green: 0.196, blue: 0.176).opacity(0.35)
    /// Quiet chrome text (the pager's TODAY, secondary labels).
    static let dimText = Color.white.opacity(0.55)

    /// The dotted stroke itself: a hairline of round-capped
    /// dots — dash ~0 with a round cap reads as a dotted line,
    /// never a dashed one.
    static var dottedStroke: StrokeStyle {
        StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.01, 5.5])
    }

    /// Monospace, the chrome voice: labels, the menu, counters.
    static func mono(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// A dotted surface (the Dot Matrix card recipe): a flat fill
/// (clear by default — the black ground shows through) inside
/// a dotted white-40% border. Put padding INSIDE the view
/// first, then this — it replaces the glass recipe wholesale:
/// no translucency, no refraction, no gradients.
struct DottedSurface: ViewModifier {
    var cornerRadius: CGFloat = 14
    var fill: Color = .clear

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
            )
    }
}

extension View {
    /// Applies a dotted surface — the Dot Matrix card.
    func dottedSurface(cornerRadius: CGFloat = 14, fill: Color = .clear) -> some View {
        modifier(DottedSurface(cornerRadius: cornerRadius, fill: fill))
    }

    /// Applies a sleek surface — the v3 finish: a filled #131316
    /// panel with a hairline border and soft corners. Used by the
    /// shell surfaces (Home doors, hub rows, menu rows, Account
    /// and onboarding cards); in-game surfaces stay dotted/flat.
    func sleekSurface(cornerRadius: CGFloat = 18) -> some View {
        modifier(SleekSurface(cornerRadius: cornerRadius))
    }
}

/// A sleek surface (the v3 finish, 2026-12-04): flat #131316
/// fill inside a 1pt hairline border, corner radius 18.
struct SleekSurface: ViewModifier {
    var cornerRadius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .background(AppTheme.panel, in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(AppTheme.hairline, lineWidth: 1)
            )
    }
}

/// A horizontal dotted rule (the menu bar's top edge, the
/// sheet's top edge, row separators in the menu list): a 2pt
/// band carrying one row of dots.
struct DottedRule: View {
    var color: Color = AppTheme.dotted

    var body: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1))
                path.addLine(to: CGPoint(x: geo.size.width, y: 1))
            }
            .stroke(color, style: AppTheme.dottedStroke)
        }
        .frame(height: 2)
    }
}

/// The primary button of Dot Matrix: the label over FLAT red,
/// white text — no gradient, no shadow. Replaces the glass
/// era's gradient style on the app's own actions (lock-ins,
/// shares, purchases, take-off, submit blocks).
struct RedButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 14

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.white)
            .background(AppTheme.red, in: RoundedRectangle(cornerRadius: cornerRadius))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// The secondary pill of Dot Matrix (Group Four's Shuffle /
/// Deselect): a dotted capsule outline, monospace white text.
/// The style supplies the pill's padding — its labels are bare
/// text, unlike the primary buttons'.
struct DottedPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppTheme.mono(12))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .overlay(
                Capsule().strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A section eyebrow in the Dot Matrix type system: monospace,
/// uppercase, letter-spaced, in the ONE red — "TODAY'S
/// CATEGORY", "PROMPT 4 OF 6 · SCORE 20", "PRO // STATUS".
struct MicroLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(AppTheme.mono(10.5))
            .tracking(2.2)
            .textCase(.uppercase)
            .foregroundStyle(AppTheme.red)
    }
}

/// The Dot Matrix identity mark (2026-12-03): a 3×3 grid of
/// dotted tiles — the games — with the centre tile solid in
/// the one red. The same mark is the app icon (rendered into
/// the asset catalog) and the Muse app's header/favicon mark;
/// this is its in-app SwiftUI form (onboarding welcome).
struct DotMatrixMark: View {
    var size: CGFloat = 54

    var body: some View {
        let tile = size * 0.30
        let gap = size * 0.05
        VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { col in
                        if row == 1 && col == 1 {
                            RoundedRectangle(cornerRadius: tile * 0.18)
                                .fill(AppTheme.red)
                                .frame(width: tile, height: tile)
                        } else {
                            RoundedRectangle(cornerRadius: tile * 0.18)
                                .strokeBorder(AppTheme.dotted, style: AppTheme.dottedStroke)
                                .frame(width: tile, height: tile)
                        }
                    }
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// The app's backdrop (Dot Matrix): true black #0B0B0B, flat —
/// no glow, no gradient. Paints edge-to-edge, so no unpainted
/// void can ever show through a shrunken layout (the guarantee
/// every backdrop in this app has kept).
struct AppBackdrop: View {
    var body: some View {
        AppTheme.background
            .ignoresSafeArea()
    }
}

// MARK: - Sign in with Apple failure alert (shared)

extension View {
    /// The ONE alert for a failed Sign in with Apple, attached
    /// by both entry points (Account page + onboarding) and
    /// driven by the shared AuthManager state: the title, then
    /// the error's own description and numeric code in the
    /// app's mono type. A user cancellation never reaches it —
    /// AuthManager records nothing for a cancel. Dismissing
    /// clears the recorded failure, so it presents exactly once.
    func appleSignInFailureAlert(auth: AuthManager) -> some View {
        alert("Sign in with Apple failed",
              isPresented: Binding(
                get: { auth.lastAppleSignInFailure != nil },
                set: { if !$0 { auth.clearAppleSignInFailure() } }),
              presenting: auth.lastAppleSignInFailure) { _ in
            Button("OK", role: .cancel) { auth.clearAppleSignInFailure() }
        } message: { failure in
            Text("\(failure.message) (code \(failure.code))")
                .font(AppTheme.mono(13))
        }
    }
}
