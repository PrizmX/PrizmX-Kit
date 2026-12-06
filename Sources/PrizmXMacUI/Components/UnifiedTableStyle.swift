import SwiftUI
import PrizmXUIComponents

/// Shared macOS table metrics used by both AppKit `NativeTable` and SwiftUI `Table`.
enum PrizmXTableMetrics {
    static let rowHeight: CGFloat = 24
}

extension View {
    /// Unified table styling for all SwiftUI `Table` views in `PrizmXMacUI`
    /// (Profiles, Policies, Modules, Scripts, NodeSelect).
    /// Respects `@Environment(\.prizmxSurfaceTheme)` for transparent canvases
    /// and optional host-supplied background bridges.
    func prizmxTableStyle() -> some View {
        modifier(PrizmXTableStyleModifier())
    }

    /// Sets a clean window title when the active `PrizmXSurfaceTheme` renders
    /// counts in a floating badge, or preserves `"Title - N"` in `.standard`.
    func prizmxListTitle(_ title: String, count: Int) -> some View {
        modifier(PrizmXListTitleModifier(title: title, count: count))
    }

    /// Overlays the active theme's bottom-trailing floating count badge when
    /// configured (no-op in `.standard` builds).
    func prizmxFloatingCountBadge(
        count: Int,
        total: Int? = nil,
        singular: String,
        plural: String
    ) -> some View {
        modifier(PrizmXFloatingCountBadgeModifier(
            count: count,
            total: total,
            singular: singular,
            plural: plural
        ))
    }
}

private struct PrizmXListTitleModifier: ViewModifier {
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme
    let title: String
    let count: Int

    func body(content: Content) -> some View {
        let resolved = surfaceTheme.floatingCountBadge != nil ? title : "\(title) - \(count)"
        content.navigationTitle(resolved)
    }
}

private struct PrizmXFloatingCountBadgeModifier: ViewModifier {
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme
    let count: Int
    let total: Int?
    let singular: String
    let plural: String

    private var badgeText: String? {
        let unfilteredTotal = total ?? count
        guard unfilteredTotal > 0 else { return nil }
        if let total, total != count {
            return "\(count.formatted()) / \(total.formatted()) \(plural)"
        }
        return "\(count.formatted()) \(count == 1 ? singular : plural)"
    }

    func body(content: Content) -> some View {
        if let renderBadge = surfaceTheme.floatingCountBadge, let text = badgeText {
            content.overlay(alignment: .bottomTrailing) {
                renderBadge(text)
                    .padding(.trailing, 20)
                    .padding(.bottom, 14)
                    .allowsHitTesting(false)
            }
        } else {
            content
        }
    }
}

private struct PrizmXTableStyleModifier: ViewModifier {
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme

    func body(content: Content) -> some View {
        content
            .tableStyle(.inset(alternatesRowBackgrounds: !surfaceTheme.usesTransparentTables))
            .scrollContentBackground(surfaceTheme.usesTransparentTables ? .hidden : .automatic)
            .background {
                if let bridge = surfaceTheme.swiftUITableBackgroundBridge {
                    bridge()
                }
            }
    }
}
