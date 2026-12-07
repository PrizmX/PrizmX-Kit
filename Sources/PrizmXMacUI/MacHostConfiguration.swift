import AppKit
import PrizmXUIComponents
import SwiftUI

/// Feature & platform capability flags distinguishing direct-distributed
/// macOS builds from sandboxed builds.
nonisolated public struct MacHostCapabilities: Sendable, Equatable {
    /// Developer ID System Extension transport (XPC + runtimeKitRoot). False for App Extension builds.
    public var usesSystemExtension: Bool
    /// Privileged/authorized System Proxy toggle (disabled under App Sandbox).
    public var supportsSystemProxy: Bool
    /// libproc-based per-app traffic attribution & Apps pane (disabled under App Sandbox).
    public var supportsProcessAttribution: Bool
    /// CoreLocation Wi-Fi SSID prompt (disabled when Location entitlement is absent).
    public var supportsLocationSSID: Bool

    public init(
        usesSystemExtension: Bool = true,
        supportsSystemProxy: Bool = true,
        supportsProcessAttribution: Bool = true,
        supportsLocationSSID: Bool = true
    ) {
        self.usesSystemExtension = usesSystemExtension
        self.supportsSystemProxy = supportsSystemProxy
        self.supportsProcessAttribution = supportsProcessAttribution
        self.supportsLocationSSID = supportsLocationSSID
    }

    public static let community = MacHostCapabilities(
        usesSystemExtension: true,
        supportsSystemProxy: true,
        supportsProcessAttribution: true,
        supportsLocationSSID: true
    )

    public static let sandboxed = MacHostCapabilities(
        usesSystemExtension: false,
        supportsSystemProxy: false,
        supportsProcessAttribution: false,
        supportsLocationSSID: false
    )
}

/// Optional host-supplied analytics adapter.
nonisolated public struct MacAnalyticsAdapter: Sendable {
    public var isEnabled: @MainActor @Sendable () -> Bool
    public var setEnabled: @MainActor @Sendable (Bool) -> Void
    public var updateProxyState: @MainActor @Sendable (_ tun: Bool, _ systemProxy: Bool) -> Void

    public init(
        isEnabled: @escaping @MainActor @Sendable () -> Bool,
        setEnabled: @escaping @MainActor @Sendable (Bool) -> Void,
        updateProxyState: @escaping @MainActor @Sendable (_ tun: Bool, _ systemProxy: Bool) -> Void
    ) {
        self.isEnabled = isEnabled
        self.setEnabled = setEnabled
        self.updateProxyState = updateProxyState
    }
}

/// Neutral host-injected sidebar destination.
@MainActor
public struct MacHostSidebarItem: Identifiable {
    public var id: String
    public var title: String
    public var systemImage: String
    public var usesAutomaticToolbarBackground: Bool
    public var makeView: @MainActor (AppModel) -> AnyView

    public init(
        id: String,
        title: String,
        systemImage: String,
        usesAutomaticToolbarBackground: Bool = false,
        makeView: @escaping @MainActor (AppModel) -> AnyView
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.usesAutomaticToolbarBackground = usesAutomaticToolbarBackground
        self.makeView = makeView
    }
}

/// Neutral host-injected sidebar group rendered between ROUTING and ADVANCED.
@MainActor
public struct MacHostSidebarSection: Identifiable {
    public var id: String { title }
    public var title: String
    public var items: [MacHostSidebarItem]

    public init(title: String, items: [MacHostSidebarItem]) {
        self.title = title
        self.items = items
    }
}

/// Neutral host-injected Home dashboard widget.
@MainActor
public struct MacHostHomeWidget: Identifiable {
    public var id: String
    public var size: WidgetSize
    public var title: String
    public var summary: String
    public var systemImage: String
    public var defaultInsertIndex: Int
    public var makeView: @MainActor (AppModel) -> AnyView

    public init(
        id: String,
        size: WidgetSize,
        title: String,
        summary: String,
        systemImage: String,
        defaultInsertIndex: Int = 1,
        makeView: @escaping @MainActor (AppModel) -> AnyView
    ) {
        self.id = id
        self.size = size
        self.title = title
        self.summary = summary
        self.systemImage = systemImage
        self.defaultInsertIndex = defaultInsertIndex
        self.makeView = makeView
    }

    public var widgetID: HomeWidgetID { .custom(id) }
}

/// Neutral view & lifecycle extension points allowing host apps to inject
/// custom widgets, sidebar sections, Settings, and Inspector panels.
@MainActor
public struct MacHostPlugins {
    /// Optional host-supplied Home dashboard widgets.
    public var customHomeWidgets: [MacHostHomeWidget]
    /// Optional default hidden Home widgets when no user preference is saved yet.
    public var defaultHiddenHomeWidgets: Set<HomeWidgetID>
    /// Optional custom header bar rendered above the Home widget grid.
    public var homeHeaderBar: (@MainActor (AppModel, HomeWidgetLayout, @escaping () -> Void) -> AnyView)?
    /// Optional custom widget-customization sheet presented from Home.
    public var homeCustomizeSheet: (@MainActor (HomeWidgetLayout, [MacHostHomeWidget]) -> AnyView)?
    /// Optional custom Settings pane replacing the default native Form layout.
    public var customSettingsPane: (@MainActor (AppModel) -> AnyView)?
    /// Optional custom split container laying out the Policies group list and member table.
    public var policiesSplitLayout: (@MainActor (AnyView, AnyView) -> AnyView)?
    /// Optional extra rows inside Settings → General (e.g. helper setup row).
    public var settingsGeneralExtra: (@MainActor () -> AnyView)?
    /// Optional detail panel shown below the Inspector table when a row is selected.
    public var inspectorDetailPanel: (@MainActor (InspectorRequest, AppModel) -> AnyView)?
    /// Optional extra toolbar control in Inspector.
    public var inspectorToolbarExtra: (@MainActor (AppModel) -> AnyView)?
    /// Optional host-supplied sidebar sections.
    public var extraSidebarSections: [MacHostSidebarSection]
    /// Optional launch / foreground lifecycle hook.
    public var onAppActive: (@MainActor (AppModel) async -> Void)?

    public func sidebarItem(for id: String) -> MacHostSidebarItem? {
        for section in extraSidebarSections {
            if let match = section.items.first(where: { $0.id == id }) {
                return match
            }
        }
        return nil
    }

    public func customHomeWidget(for id: String) -> MacHostHomeWidget? {
        customHomeWidgets.first(where: { $0.id == id })
    }

    public init(
        customHomeWidgets: [MacHostHomeWidget] = [],
        defaultHiddenHomeWidgets: Set<HomeWidgetID> = [],
        homeHeaderBar: (@MainActor (AppModel, HomeWidgetLayout, @escaping () -> Void) -> AnyView)? = nil,
        homeCustomizeSheet: (@MainActor (HomeWidgetLayout, [MacHostHomeWidget]) -> AnyView)? = nil,
        customSettingsPane: (@MainActor (AppModel) -> AnyView)? = nil,
        policiesSplitLayout: (@MainActor (AnyView, AnyView) -> AnyView)? = nil,
        settingsGeneralExtra: (@MainActor () -> AnyView)? = nil,
        inspectorDetailPanel: (@MainActor (InspectorRequest, AppModel) -> AnyView)? = nil,
        inspectorToolbarExtra: (@MainActor (AppModel) -> AnyView)? = nil,
        extraSidebarSections: [MacHostSidebarSection] = [],
        onAppActive: (@MainActor (AppModel) async -> Void)? = nil
    ) {
        self.customHomeWidgets = customHomeWidgets
        self.defaultHiddenHomeWidgets = defaultHiddenHomeWidgets
        self.homeHeaderBar = homeHeaderBar
        self.homeCustomizeSheet = homeCustomizeSheet
        self.customSettingsPane = customSettingsPane
        self.policiesSplitLayout = policiesSplitLayout
        self.settingsGeneralExtra = settingsGeneralExtra
        self.inspectorDetailPanel = inspectorDetailPanel
        self.inspectorToolbarExtra = inspectorToolbarExtra
        self.extraSidebarSections = extraSidebarSections
        self.onAppActive = onAppActive
    }

    public static let none = MacHostPlugins()
}

/// Complete host injection bag passed into `AppModel(configuration:)`.
@MainActor
public struct MacHostConfiguration {
    public var capabilities: MacHostCapabilities
    public var analytics: MacAnalyticsAdapter?
    /// Developer ID builds pass `TunnelSystemExtension.activate`; App Extension builds leave `nil`.
    public var activateTunnelExtension: (@MainActor () async throws -> Void)?
    /// True when the bundled system extension is newer than the activated one
    /// so TUN should stop cleanly before replacement.
    public var needsTunnelExtensionUpgrade: (@MainActor () -> Bool)?
    /// Developer ID builds pass `ProxyHelperSetup.prepare`; sandboxed builds leave `nil`.
    public var prepareSystemProxyHelper: (@MainActor () async -> Void)?
    public var plugins: MacHostPlugins

    public init(
        capabilities: MacHostCapabilities = .community,
        analytics: MacAnalyticsAdapter? = nil,
        activateTunnelExtension: (@MainActor () async throws -> Void)? = nil,
        needsTunnelExtensionUpgrade: (@MainActor () -> Bool)? = nil,
        prepareSystemProxyHelper: (@MainActor () async -> Void)? = nil,
        plugins: MacHostPlugins? = nil
    ) {
        self.capabilities = capabilities
        self.analytics = analytics
        self.activateTunnelExtension = activateTunnelExtension
        self.needsTunnelExtensionUpgrade = needsTunnelExtensionUpgrade
        self.prepareSystemProxyHelper = prepareSystemProxyHelper
        self.plugins = plugins ?? .none
    }

    public static let community = MacHostConfiguration(capabilities: .community)
    public static let sandboxed = MacHostConfiguration(capabilities: .sandboxed)
}

/// Secondary SwiftUI windows default to zoom (+). Match the main window fullscreen traffic light.
public struct FullScreenPrimaryWindow: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { Self.apply(view.window) }
        return view
    }

    public func updateNSView(_ nsView: NSView, context: Context) {
        Self.apply(nsView.window)
    }

    private static func apply(_ window: NSWindow?) {
        guard let window else { return }
        let next = window.collectionBehavior
            .union([.fullScreenPrimary, .fullScreenAllowsTiling])
            .subtracting(.fullScreenAuxiliary)
        guard next != window.collectionBehavior else { return }
        window.collectionBehavior = next
    }
}
