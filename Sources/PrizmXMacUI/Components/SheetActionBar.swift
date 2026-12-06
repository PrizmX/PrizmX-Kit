import AppKit
import PrizmXUIComponents
import SwiftUI

/// Unified sheet header: renders the injected theme icon badge (when present),
/// title, optional subtitle, optional trailing accessory, and optional hairline divider.
public struct PrizmXSheetHeader<Trailing: View>: View {
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme

    public var title: String
    public var subtitle: String?
    public var systemImage: String?
    public var showsDivider: Bool
    @ViewBuilder public var trailing: () -> Trailing

    public init(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        showsDivider: Bool = true,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.showsDivider = showsDivider
        self.trailing = trailing
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                if let systemImage, let headerIcon = surfaceTheme.headerIcon {
                    headerIcon(systemImage, title)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                trailing()
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, showsDivider ? 14 : 10)

            if showsDivider {
                Divider()
                    .opacity(surfaceTheme.sheetBackdrop != nil ? 0.65 : 1)
            }
        }
    }
}

extension PrizmXSheetHeader where Trailing == EmptyView {
    public init(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        showsDivider: Bool = true
    ) {
        self.init(
            title,
            subtitle: subtitle,
            systemImage: systemImage,
            showsDivider: showsDivider
        ) {
            EmptyView()
        }
    }
}

/// Bottom button row shared by all modal sheets. Adapts subtly to the active
/// `PrizmXSurfaceTheme` while staying pure native system chrome in `.standard`.
public struct SheetActionBar<Leading: View>: View {
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme

    public var doneTitle: String
    public var doneEnabled: Bool
    public var doneRole: ButtonRole?
    public var onDone: () -> Void
    @ViewBuilder public var leading: () -> Leading

    public init(
        doneTitle: String = "Done",
        doneEnabled: Bool = true,
        doneRole: ButtonRole? = nil,
        onDone: @escaping () -> Void,
        @ViewBuilder leading: @escaping () -> Leading
    ) {
        self.doneTitle = doneTitle
        self.doneEnabled = doneEnabled
        self.doneRole = doneRole
        self.onDone = onDone
        self.leading = leading
    }

    public var body: some View {
        let themed = surfaceTheme.sheetBackdrop != nil
        VStack(spacing: 0) {
            Divider()
                .opacity(themed ? 0.65 : 1)
            HStack(spacing: 12) {
                leading()
                Spacer(minLength: 12)
                Button(doneTitle, role: doneRole, action: onDone)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!doneEnabled)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .background(themed ? Color.primary.opacity(0.035) : Color.clear)
    }
}

extension SheetActionBar where Leading == EmptyView {
    public init(
        doneTitle: String = "Done",
        doneEnabled: Bool = true,
        doneRole: ButtonRole? = nil,
        onDone: @escaping () -> Void
    ) {
        self.init(
            doneTitle: doneTitle,
            doneEnabled: doneEnabled,
            doneRole: doneRole,
            onDone: onDone
        ) {
            EmptyView()
        }
    }
}

/// Inset card container inside sheets that picks up `surfaceTheme.cardSurface`
/// when present and falls back to subtle native rounded chrome otherwise.
public struct PrizmXSheetInsetCard<Content: View>: View {
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme

    public var cornerRadius: CGFloat
    @ViewBuilder public var content: () -> Content

    public init(cornerRadius: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content
    }

    public var body: some View {
        if let cardSurface = surfaceTheme.cardSurface {
            cardSurface(AnyView(content()), cornerRadius, false)
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content()
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color.secondary.opacity(0.2), lineWidth: 0.75))
        }
    }
}

/// Reusable modal form sheet shell (header + grouped form + optional error text + cancel/done bar).
public struct PrizmXFormSheet<Content: View>: View {
    public var title: String
    public var subtitle: String?
    public var systemImage: String?
    public var doneTitle: String
    public var doneEnabled: Bool
    public var errorText: String?
    public var onCancel: () -> Void
    public var onDone: () -> Void
    @ViewBuilder public var content: () -> Content

    public init(
        _ title: String,
        subtitle: String? = nil,
        systemImage: String? = nil,
        doneTitle: String = "Save",
        doneEnabled: Bool = true,
        errorText: String? = nil,
        onCancel: @escaping () -> Void,
        onDone: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.doneTitle = doneTitle
        self.doneEnabled = doneEnabled
        self.errorText = errorText
        self.onCancel = onCancel
        self.onDone = onDone
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0) {
            PrizmXSheetHeader(title, subtitle: subtitle, systemImage: systemImage)
            Form {
                content()
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            if let errorText, !errorText.isEmpty {
                Text(errorText)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
            }
            SheetActionBar(doneTitle: doneTitle, doneEnabled: doneEnabled, onDone: onDone) {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .prizmxSheetSurface()
    }
}

extension View {
    /// Presents a standard single-button error confirmation sheet bound to an optional error message.
    func prizmxErrorSheet(message: Binding<String?>) -> some View {
        sheet(isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            ConfirmSheet(
                title: "Error",
                message: message.wrappedValue ?? "",
                showsCancel: false,
                onDone: { message.wrappedValue = nil }
            )
        }
    }
}

/// Fitted confirmation / message sheet matching the unified modal chrome.
struct ConfirmSheet: View {
    var title: String
    var message: String
    var systemImage: String? = "exclamationmark.triangle"
    var doneTitle: String = "OK"
    var doneRole: ButtonRole? = nil
    var showsCancel: Bool = true
    var onCancel: () -> Void = {}
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PrizmXSheetHeader(title, systemImage: systemImage, showsDivider: false)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            SheetActionBar(doneTitle: doneTitle, doneRole: doneRole, onDone: onDone) {
                if showsCancel {
                    Button("Cancel", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                }
            }
        }
        .frame(width: 380)
        .prizmxSheetSurface()
        .fittedSheetPresentation()
    }
}

extension View {
    /// Applies the active `PrizmXSurfaceTheme`'s sheet backdrop and hides opaque
    /// scroll/form backgrounds so grouped forms and lists sit cleanly on the modal canvas.
    public func prizmxSheetSurface() -> some View {
        modifier(PrizmXSheetSurfaceModifier())
    }

    public func fittedSheetPresentation() -> some View {
        modifier(FittedPresentationModifier())
    }

    func hiddenWindowToolbarBackground(_ hidden: Bool = true) -> some View {
        modifier(HiddenWindowToolbarModifier(hidden: hidden))
    }
}

private struct PrizmXSheetSurfaceModifier: ViewModifier {
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme

    func body(content: Content) -> some View {
        if let backdrop = surfaceTheme.sheetBackdrop {
            content
                .scrollContentBackground(.hidden)
                .background { backdrop() }
                .modifier(ThemedPresentationBackgroundModifier(backdrop: backdrop))
        } else {
            content
        }
    }
}

private struct ThemedPresentationBackgroundModifier: ViewModifier {
    let backdrop: @MainActor () -> AnyView

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.presentationBackground { backdrop() }
        } else {
            content
        }
    }
}

private struct FittedPresentationModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.presentationSizing(.fitted)
        } else {
            content
        }
    }
}

private struct HiddenWindowToolbarModifier: ViewModifier {
    var hidden: Bool = true

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.toolbarBackgroundVisibility(hidden ? .hidden : .automatic, for: .windowToolbar)
        } else {
            content
        }
    }
}
