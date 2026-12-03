import SwiftUI

/// The modern design system (user-approved revamp, 2026-12-03 —
/// the HTML preview he signed off, applied app-wide). The old
/// look — flat bordered slabs on a system background — is gone:
///   • Backdrop: near-black #0A0C10 with a faint radial glow of
///     the accent at the top (see AppBackdrop).
///   • Surfaces: translucent GLASS — white ~5% fill, hairline
///     white ~8% borders, generous radii (20–24 on cards) — via
///     `glassSurface`, which on iOS 26 renders the native Liquid
///     Glass and elsewhere the same recipe by hand.
///   • Accent: a GRADIENT, slate-teal lifted — #6FB3CE →
///     #4E8098 — on primary buttons, the MENU orb, the Pro card
///     tint and the progress bar.
///   • Keys and tiles: subtle top-down gradient fills, radius
///     ~12–13, soft shadows. Game colours (green / amber / grey)
///     are gradients of the same hues, so game MEANING survives
///     the restyle untouched — only the clothes changed.
///   • Type: small uppercase micro-labels (MicroLabel) for
///     section eyebrows; big confident numerals for scores.
///
/// The app renders in the DARK scheme throughout (the approved
/// design is a dark design): ContentView and the onboarding root
/// pin .preferredColorScheme(.dark), so the adaptive colours
/// resolve to the design's values on every device. Seven Skies
/// keeps its own pale sky — its in-sky text and HUD chips are
/// explicit colours by design, untouched by the scheme.
enum AppTheme {
    /// #0A0C10 — the backdrop's near-black.
    static let background = Color(red: 0.039, green: 0.047, blue: 0.063)
    /// #6FB3CE — the accent gradient's light end.
    static let accentLight = Color(red: 0.435, green: 0.702, blue: 0.808)
    /// #4E8098 — the accent gradient's deep end (the suite's
    /// long-standing slate-teal, #4E8098).
    static let accentDeep = Color(red: 0.306, green: 0.502, blue: 0.596)

    /// The accent gradient: primary buttons, the MENU orb, the
    /// fan's selected circle, the Pro card, the progress bar.
    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accentLight, accentDeep],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The "correct" green as a top-down gradient (the approved
    /// preview's values, #5FAE7E → #3E8E5F).
    static var greenGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.373, green: 0.682, blue: 0.494),
                                Color(red: 0.243, green: 0.557, blue: 0.373)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// The "present" amber as a top-down gradient (#E3B959 →
    /// #C99A35).
    static var amberGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 0.890, green: 0.725, blue: 0.349),
                                Color(red: 0.788, green: 0.604, blue: 0.208)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// The "absent" grey as a top-down gradient — translucent
    /// white, so it reads as smoked glass over the backdrop.
    static var greyGradient: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.13)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// A plain keyboard key: a whisper of top light over glass.
    static var keyGradient: LinearGradient {
        LinearGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.07)],
                       startPoint: .top, endPoint: .bottom)
    }

    /// A top-down gradient of any flat game colour: the colour
    /// lifted toward white at the top, itself at the bottom —
    /// the light every tile now carries.
    static func gradient(_ base: Color) -> LinearGradient {
        LinearGradient(colors: [lifted(base), base], startPoint: .top, endPoint: .bottom)
    }

    /// `base` mixed toward white by `amount` (0...1).
    static func lifted(_ base: Color, by amount: CGFloat = 0.16) -> Color {
        let ui = UIColor(base)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return base }
        return Color(red: Double(r + (1 - r) * amount),
                     green: Double(g + (1 - g) * amount),
                     blue: Double(b + (1 - b) * amount),
                     opacity: Double(a))
    }
}

/// A glass surface (the revamp's card recipe): on iOS 26 the
/// native `glassEffect` (real Liquid Glass — translucency,
/// refraction, specular edge); on earlier systems the same look
/// by hand — white 5% fill + a hairline white 8% border.
/// Identical layout on both branches. Functional game colours
/// are NOT glassed (they carry meaning and use AppTheme's
/// gradients instead).
struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 20
    var tint: Color? = nil

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(glassVariant, in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            content
                .background(Color.white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
        }
    }

    @available(iOS 26.0, *)
    private var glassVariant: Glass {
        if let tint { return .regular.tint(tint.opacity(0.25)) }
        return .regular
    }
}

extension View {
    /// Applies a glass surface. Put padding INSIDE the view
    /// first, then this — it replaces the old
    /// `.background(gray).clipShape().shadow()` card recipe.
    func glassSurface(cornerRadius: CGFloat = 20, tint: Color? = nil) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius, tint: tint))
    }
}

/// The primary button of the revamp: the label (which carries
/// its own frame/padding, as the old .borderedProminent labels
/// did) over the accent gradient, white text, a soft accent
/// shadow. Replaces .borderedProminent on the app's own actions
/// (lock-ins, shares, purchases, take-off) — system-styled
/// buttons no longer set the app's tone.
struct GradientButtonStyle: ButtonStyle {
    var gradient: LinearGradient = AppTheme.accentGradient
    var cornerRadius: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.white)
            .background(gradient, in: RoundedRectangle(cornerRadius: cornerRadius))
            .shadow(color: AppTheme.accentDeep.opacity(0.35), radius: 10, y: 4)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// The secondary pill of the revamp (Group Four's Shuffle /
/// Deselect): glass fill, hairline border, accent-light text.
/// The style supplies the pill's padding — its labels are bare
/// text, unlike the primary buttons'.
struct GlassPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(AppTheme.accentLight)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.07), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A section eyebrow in the revamp's type system: 11pt,
/// semibold, uppercase, letter-spaced, quiet grey — "TODAY'S
/// CATEGORY", "PROMPT 4 OF 6 · SCORE 20", "PRO".
struct MicroLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.1)
            .textCase(.uppercase)
            .foregroundStyle(Color.white.opacity(0.55))
    }
}

/// The app's backdrop (the revamp): near-black #0A0C10 with a
/// faint radial glow of the accent bleeding down from the top —
/// the depth the glass surfaces sit over. Paints edge-to-edge,
/// so no unpainted black can ever show through a shrunken
/// layout (the guarantee the old backdrop also kept).
struct AppBackdrop: View {
    var body: some View {
        ZStack {
            AppTheme.background
            RadialGradient(
                colors: [AppTheme.accentLight.opacity(0.20), Color.clear],
                center: .top, startRadius: 0, endRadius: 430
            )
        }
        .ignoresSafeArea()
    }
}
