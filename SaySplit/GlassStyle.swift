import SwiftUI

/// Liquid Glass surfaces (Item 5 design pass).
///
/// The deployment target is iOS 17, but the app ships to iOS 26
/// devices — so every glass call sits behind an availability check:
/// on iOS 26 these surfaces use the native `glassEffect` (real
/// Liquid Glass: translucency, refraction, specular edge); on
/// earlier systems they fall back to `ultraThinMaterial`, the
/// closest pre-glass approximation, with identical layout. Nothing
/// about a screen's structure depends on which branch renders.
///
/// The system tab pill and the standard button styles
/// (.borderedProminent / .bordered, the segmented picker) already
/// render as Liquid Glass on iOS 26 with no code at all — this
/// helper exists for the app's OWN surfaces: cards, the date
/// pager, pick rows, answer-entry panels, banners.
///
/// Functional colours are NOT glassed: Word Trio's tile/key states
/// (green/yellow/grey), Group Four's level colours and the rarity
/// tiers carry game meaning and stay flat and opaque so they read
/// identically over any backdrop.
struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 16
    var tint: Color? = nil

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(glassVariant, in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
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
    /// Applies a Liquid Glass (or fallback material) surface. Put
    /// padding INSIDE the view first, then this — it replaces the
    /// old `.background(gray).clipShape().shadow()` card recipe.
    func glassSurface(cornerRadius: CGFloat = 16, tint: Color? = nil) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius, tint: tint))
    }
}

/// The app's backdrop: a quiet neutral gradient (modernist — one
/// accent colour in the whole app, neutrals do the work) that the
/// glass surfaces refract. Also guarantees every screen paints a
/// background edge-to-edge, so no unpainted black can ever show
/// through a shrunken layout.
struct AppBackdrop: View {
    var body: some View {
        LinearGradient(
            colors: [Color(uiColor: .systemBackground),
                     Color(uiColor: .secondarySystemBackground)],
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}
