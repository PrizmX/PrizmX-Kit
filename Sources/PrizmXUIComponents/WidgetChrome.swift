import SwiftUI
#if canImport(AppKit)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif
import PrizmXServices

/// System-widget sizes: 1×1 small, 2×1 medium, 2×2 large.
public enum WidgetSize: String, Sendable, Codable {
    case small
    case medium
    case large

    /// Columns in a 4-wide small-cell grid.
    public var columns: Int {
        switch self {
        case .small: 1
        case .medium, .large: 2
        }
    }

    public var rows: Int {
        switch self {
        case .small, .medium: 1
        case .large: 2
        }
    }

    public func pixelSize(unit: CGFloat, spacing: CGFloat) -> CGSize {
        CGSize(
            width: unit * CGFloat(columns) + spacing * CGFloat(columns - 1),
            height: unit * CGFloat(rows) + spacing * CGFloat(rows - 1)
        )
    }
}

/// How `WidgetCard` sizes and frames itself inside its parent container.
public enum WidgetCardPresentation: Sendable, Equatable {
    /// Fixed pixel size derived from `widgetUnit` with its own card fill, border, and shadow.
    case fixedGrid
    /// Fills the enclosing container without a nested card shell.
    case fillsContainer
}

private struct WidgetUnitKey: EnvironmentKey {
    static let defaultValue: CGFloat = 160
}

private struct WidgetCardPresentationKey: EnvironmentKey {
    static let defaultValue: WidgetCardPresentation = .fixedGrid
}

#if canImport(AppKit)
/// Neutral stylist hook allowing a custom `PrizmXSurfaceTheme` to customize
/// AppKit `NSTableView` row backdrops and selection without coupling `PrizmX-Kit`
/// to any specific visual theme.
@MainActor
public protocol PrizmXNativeTableStylist: AnyObject {
    func attach(to tableView: NSTableView)
    func detach()
    func scheduleRefresh()
    func makeRowView(for tableView: NSTableView) -> NSTableRowView
    func configure(rowView: NSTableRowView, row: Int)
}
#endif

/// Neutral visual theme injection point for host apps.
/// Default `.standard` renders pure native system chrome.
/// Host apps may supply custom surface, backdrop, and table stylists.
public struct PrizmXSurfaceTheme: @unchecked Sendable {
    public var cardCornerRadius: CGFloat
    public var headerRowHeight: CGFloat
    public var usesTransparentTables: Bool
    public var usesAccentSidebarIcons: Bool
    public var cardSurface: (@MainActor (AnyView, CGFloat, Bool) -> AnyView)?
    public var headerIcon: (@MainActor (String, String) -> AnyView)?
    public var windowBackdrop: (@MainActor (Bool) -> AnyView)?
    public var logSurface: (@MainActor (AnyView) -> AnyView)?
    public var sheetBackdrop: (@MainActor () -> AnyView)?
    public var floatingCountBadge: (@MainActor (String) -> AnyView)?
    #if canImport(AppKit)
    public var nativeTableStylistFactory: (@MainActor () -> any PrizmXNativeTableStylist)?
    public var swiftUITableBackgroundBridge: (@MainActor () -> AnyView)?
    #endif

    #if canImport(AppKit)
    public init(
        cardCornerRadius: CGFloat = WidgetChrome.cornerRadius,
        headerRowHeight: CGFloat = WidgetTypography.headerRowHeight,
        usesTransparentTables: Bool = false,
        usesAccentSidebarIcons: Bool = false,
        cardSurface: (@MainActor (AnyView, CGFloat, Bool) -> AnyView)? = nil,
        headerIcon: (@MainActor (String, String) -> AnyView)? = nil,
        windowBackdrop: (@MainActor (Bool) -> AnyView)? = nil,
        logSurface: (@MainActor (AnyView) -> AnyView)? = nil,
        sheetBackdrop: (@MainActor () -> AnyView)? = nil,
        floatingCountBadge: (@MainActor (String) -> AnyView)? = nil,
        nativeTableStylistFactory: (@MainActor () -> any PrizmXNativeTableStylist)? = nil,
        swiftUITableBackgroundBridge: (@MainActor () -> AnyView)? = nil
    ) {
        self.cardCornerRadius = cardCornerRadius
        self.headerRowHeight = headerRowHeight
        self.usesTransparentTables = usesTransparentTables
        self.usesAccentSidebarIcons = usesAccentSidebarIcons
        self.cardSurface = cardSurface
        self.headerIcon = headerIcon
        self.windowBackdrop = windowBackdrop
        self.logSurface = logSurface
        self.sheetBackdrop = sheetBackdrop
        self.floatingCountBadge = floatingCountBadge
        self.nativeTableStylistFactory = nativeTableStylistFactory
        self.swiftUITableBackgroundBridge = swiftUITableBackgroundBridge
    }
    #else
    public init(
        cardCornerRadius: CGFloat = WidgetChrome.cornerRadius,
        headerRowHeight: CGFloat = WidgetTypography.headerRowHeight,
        usesTransparentTables: Bool = false,
        usesAccentSidebarIcons: Bool = false,
        cardSurface: (@MainActor (AnyView, CGFloat, Bool) -> AnyView)? = nil,
        headerIcon: (@MainActor (String, String) -> AnyView)? = nil,
        windowBackdrop: (@MainActor (Bool) -> AnyView)? = nil,
        logSurface: (@MainActor (AnyView) -> AnyView)? = nil,
        sheetBackdrop: (@MainActor () -> AnyView)? = nil,
        floatingCountBadge: (@MainActor (String) -> AnyView)? = nil
    ) {
        self.cardCornerRadius = cardCornerRadius
        self.headerRowHeight = headerRowHeight
        self.usesTransparentTables = usesTransparentTables
        self.usesAccentSidebarIcons = usesAccentSidebarIcons
        self.cardSurface = cardSurface
        self.headerIcon = headerIcon
        self.windowBackdrop = windowBackdrop
        self.logSurface = logSurface
        self.sheetBackdrop = sheetBackdrop
        self.floatingCountBadge = floatingCountBadge
    }
    #endif

    public static let standard = PrizmXSurfaceTheme()
}

private struct PrizmXSurfaceThemeKey: EnvironmentKey {
    static let defaultValue: PrizmXSurfaceTheme = .standard
}

extension EnvironmentValues {
    public var widgetUnit: CGFloat {
        get { self[WidgetUnitKey.self] }
        set { self[WidgetUnitKey.self] = newValue }
    }

    public var widgetCardPresentation: WidgetCardPresentation {
        get { self[WidgetCardPresentationKey.self] }
        set { self[WidgetCardPresentationKey.self] = newValue }
    }

    public var prizmxSurfaceTheme: PrizmXSurfaceTheme {
        get { self[PrizmXSurfaceThemeKey.self] }
        set { self[PrizmXSurfaceThemeKey.self] = newValue }
    }
}

/// 4 small cells per row. Two smalls + gap = one medium/large width;
/// two mediums stacked + gap = one large height.
public enum WidgetGrid {
    public static let columns = 4
    public static let spacing: CGFloat = 16
    public static let horizontalMargin: CGFloat = 22
    public static let minUnit: CGFloat = 140
    /// 4 × 197 + 3 × 16 = 836pt (+ 44pt margins = 880pt), matching detail card panes.
    public static let maxUnit: CGFloat = 197

    public static var minDetailWidth: CGFloat {
        boardWidth(unit: minUnit) + horizontalMargin * 2
    }

    public static var maxDetailWidth: CGFloat {
        boardWidth(unit: maxUnit) + horizontalMargin * 2
    }

    /// Cell edge length for a 4-column board. Clamped so cards neither wrap nor stretch empty.
    public static func unit(for contentWidth: CGFloat) -> CGFloat {
        let raw = (contentWidth - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        return min(maxUnit, max(minUnit, raw))
    }

    public static func boardWidth(unit: CGFloat) -> CGFloat {
        CGFloat(columns) * unit + CGFloat(columns - 1) * spacing
    }

    public static func boardHeight(rows: Int, unit: CGFloat) -> CGFloat {
        guard rows > 0 else { return 0 }
        return CGFloat(rows) * unit + CGFloat(rows - 1) * spacing
    }
}

/// macOS type ramp for Home cards. Labels use 11pt (`subheadline` / smallSystemFont),
/// not `caption2` (10pt, Apple's floor for incidental text).
public enum WidgetTypography {
    public static let cardTitle = Font.caption.weight(.semibold)
    public static let metric = Font.title.monospacedDigit().weight(.semibold)
    public static let name = Font.title.weight(.semibold)
    public static let unit = Font.caption.monospacedDigit()
    public static let footLabel = Font.subheadline
    public static let footValue = Font.body.monospacedDigit().weight(.semibold)
    public static let hint = Font.caption
    public static let switchTitle = Font.subheadline.weight(.semibold)
    public static let switchSubtitle = Font.caption
    /// 1×1 metric tiles share this title-row height so accessories cannot
    /// shift the icon, label, or the number on the next line.
    public static let headerRowHeight: CGFloat = 16
    public static let headerIconSize: CGFloat = 14
}

public enum WidgetChrome {
    public static let padding: CGFloat = 16
    public static let cornerRadius: CGFloat = 12
    public static let plotFraction: CGFloat = 0.8

    // MARK: Inks
    // Theme matches the app AccentColor asset (#5341F5 / #9B8CFF).
    // Traffic and transport stay off that purple so direction vs protocol never collide.

    /// Brand / chrome (sidebar selection, tags, ranking, progress).
    public static var accent: Color {
        ink(dark: (0x9B / 255, 0x8C / 255, 1), light: (0x53 / 255, 0x41 / 255, 0xF5 / 255))
    }

    /// Upload. Saturated orange so it still reads on the 248-gray card.
    public static var trafficUpload: Color {
        ink(dark: (1, 0.58, 0.22), light: (0.90, 0.38, 0.08))
    }

    /// Download. Cool blue, lifted in dark so it sits on 40-gray.
    public static var trafficDownload: Color {
        ink(dark: (0.38, 0.72, 1), light: (0.12, 0.46, 0.90))
    }

    /// TCP flows (Inspector / protocol chips). Teal, away from download blue.
    public static var transportTCP: Color {
        ink(dark: (0.32, 0.86, 0.78), light: (0.00, 0.58, 0.54))
    }

    /// UDP / QUIC flows. Magenta, away from upload orange and theme purple.
    public static var transportUDP: Color {
        ink(dark: (0.95, 0.50, 0.74), light: (0.76, 0.18, 0.52))
    }

    public static func adaptiveInk(
        dark: (CGFloat, CGFloat, CGFloat),
        light: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        #if os(macOS)
        adaptive(
            dark: NSColor(srgbRed: dark.0, green: dark.1, blue: dark.2, alpha: 1),
            light: NSColor(srgbRed: light.0, green: light.1, blue: light.2, alpha: 1)
        )
        #else
        adaptive(
            dark: UIColor(red: dark.0, green: dark.1, blue: dark.2, alpha: 1),
            light: UIColor(red: light.0, green: light.1, blue: light.2, alpha: 1)
        )
        #endif
    }

    private static func ink(
        dark: (CGFloat, CGFloat, CGFloat),
        light: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        adaptiveInk(dark: dark, light: light)
    }

    #if os(macOS)
    /// Resolves a dark/light pair against the window appearance.
    public static func adaptive(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
    #else
    /// Resolves a dark/light pair against the trait collection.
    public static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
    #endif

    /// Group fill measured from System Settings: 248 gray on the white
    /// window in light; sRGB 40/40/40 lift on the dark window.
    public static var fill: Color {
        #if os(macOS)
        adaptive(
            dark: NSColor(srgbRed: 40 / 255, green: 40 / 255, blue: 40 / 255, alpha: 1),
            light: NSColor(srgbRed: 248 / 255, green: 248 / 255, blue: 248 / 255, alpha: 1)
        )
        #else
        Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }

    /// Settings group shadow: soft lift in light, flat in dark.
    public static var cardShadow: Color {
        #if os(macOS)
        adaptive(dark: .clear, light: NSColor.black.withAlphaComponent(0.08))
        #else
        adaptive(dark: .clear, light: UIColor.black.withAlphaComponent(0.08))
        #endif
    }

    public static var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }
}

/// Card shell: uses fixed grid sizing and card chrome in `.fixedGrid` mode,
/// or expands edge-to-edge without a nested shell in `.fillsContainer` mode.
public struct WidgetCard<Content: View>: View {
    @Environment(\.widgetUnit) private var unit
    @Environment(\.widgetCardPresentation) private var presentation
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme
    @State private var isHovered = false

    public var size: WidgetSize
    public var padded: Bool
    @ViewBuilder public var content: () -> Content

    public init(
        size: WidgetSize,
        padded: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.size = size
        self.padded = padded
        self.content = content
    }

    public var body: some View {
        switch presentation {
        case .fillsContainer:
            content()
                .padding(padded ? WidgetChrome.padding : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .fixedGrid:
            let pixel = size.pixelSize(unit: unit, spacing: WidgetGrid.spacing)
            let base = content()
                .padding(padded ? WidgetChrome.padding : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .frame(width: pixel.width, height: pixel.height)

            if let decorate = surfaceTheme.cardSurface {
                decorate(AnyView(base), surfaceTheme.cardCornerRadius, isHovered)
                    #if os(macOS)
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.16)) {
                            isHovered = hovering
                        }
                    }
                    #endif
            } else {
                base
                    .clipShape(WidgetChrome.shape)
                    .background(WidgetChrome.fill, in: WidgetChrome.shape)
                    .shadow(color: WidgetChrome.cardShadow, radius: 2.5, y: 1.5)
            }
        }
    }
}

/// Unified top-right icon action button shared by Home widget cards.
public struct WidgetIconButton: View {
    public var systemImage: String
    public var help: String
    public var enabled: Bool
    public var isLoading: Bool
    public var action: () -> Void

    public init(
        systemImage: String,
        help: String = "",
        enabled: Bool = true,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.help = help
        self.enabled = enabled
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Group {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                }
            }
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
        }
        #if os(macOS)
        .buttonStyle(.borderless)
        #else
        .buttonStyle(.plain)
        #endif
        .disabled(!enabled || isLoading)
        .help(help)
        .accessibilityLabel(help.isEmpty ? systemImage : help)
    }
}

/// Top-leading icon + uppercase title, optional headline, trailing accessory.
public struct WidgetHeader<Accessory: View>: View {
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme

    public var title: String
    public var systemImage: String?
    public var headline: String?
    public var size: WidgetSize
    @ViewBuilder public var accessory: () -> Accessory

    public init(
        title: String,
        systemImage: String? = nil,
        headline: String? = nil,
        size: WidgetSize = .small,
        @ViewBuilder accessory: @escaping () -> Accessory
    ) {
        self.title = title
        self.systemImage = systemImage
        self.headline = headline
        self.size = size
        self.accessory = accessory
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 7) {
                if let systemImage {
                    if let headerIcon = surfaceTheme.headerIcon {
                        headerIcon(systemImage, title)
                    } else {
                        Image(systemName: systemImage)
                            .font(WidgetTypography.cardTitle)
                            .foregroundStyle(.secondary)
                            .frame(
                                width: WidgetTypography.headerIconSize,
                                height: WidgetTypography.headerIconSize,
                                alignment: .center
                            )
                    }
                }
                Text(title.uppercased())
                    .font(WidgetTypography.cardTitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: surfaceTheme.headerRowHeight, alignment: .leading)
            .overlay(alignment: .trailing) {
                accessory()
            }
            if let headline {
                Text(headline)
                    .font(WidgetTypography.metric)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
            }
        }
    }
}

extension WidgetHeader where Accessory == EmptyView {
    public init(
        title: String,
        systemImage: String? = nil,
        headline: String? = nil,
        size: WidgetSize = .small
    ) {
        self.init(
            title: title,
            systemImage: systemImage,
            headline: headline,
            size: size,
            accessory: { EmptyView() }
        )
    }
}

/// Thin wrapper: `WidgetCard` + `WidgetHeader` + content.
public struct InfoWidget<Content: View, Accessory: View>: View {
    public var title: String
    public var systemImage: String?
    public var headline: String?
    public var size: WidgetSize
    @ViewBuilder public var accessory: () -> Accessory
    @ViewBuilder public var content: () -> Content

    public init(
        title: String,
        systemImage: String? = nil,
        headline: String? = nil,
        size: WidgetSize = .small,
        @ViewBuilder accessory: @escaping () -> Accessory,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.headline = headline
        self.size = size
        self.accessory = accessory
        self.content = content
    }

    public var body: some View {
        WidgetCard(size: size) {
            VStack(alignment: .leading, spacing: 10) {
                WidgetHeader(
                    title: title,
                    systemImage: systemImage,
                    headline: headline,
                    size: size,
                    accessory: accessory
                )
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

extension InfoWidget where Accessory == EmptyView {
    public init(
        title: String,
        systemImage: String? = nil,
        headline: String? = nil,
        size: WidgetSize = .small,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            title: title,
            systemImage: systemImage,
            headline: headline,
            size: size,
            accessory: { EmptyView() },
            content: content
        )
    }
}
