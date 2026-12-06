import AppKit
import SwiftUI
import PrizmXServices
import PrizmXUIComponents

public struct InspectorRequest: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let serial: UInt64?
    public let timestamp: Date
    public let appName: String
    public let appBundleID: String?
    public let appExecutablePath: String?
    public let closed: Bool
    public let route: FlowRoute
    public let rule: String
    public let uploadBytes: UInt64
    public let downloadBytes: UInt64
    public let url: String
    public let milliseconds: Int
    public let clientEnd: String
    public let remoteEnd: String
    public let port: UInt16
    public let isLANClient: Bool
    public let lanAddress: String?
    public let placeholderSystemImage: String?
    // Built once per row: filter, grouping and sort read these for every row
    // on each refresh, and the table for every visible cell.
    public let idLabel: String
    public let timeLabel: String
    /// Close reason mapped for the table. Raw `eof` is Completed.
    public let statusLabel: String
    /// Rule policy to exit: `🎯Direct → DIRECT`, `AI → 🇺🇸 San Jose 07`.
    public let routeLabel: String
    /// Matched rule without its policy: `DOMAIN-SUFFIX,claude.ai`.
    public let ruleLabel: String
    public let protocolLabel: String
    /// Stable Apps / Inspector grouping key (bundle ID when present).
    public let accountingKey: String
    /// Host without port, for Host grouping.
    public let hostLabel: String
    private let searchText: String

    /// `fallbackSerial` numbers flows from tunnels that send none.
    init(flow: FlowRecord, lanDevice: LANDevice? = nil, fallbackSerial: UInt64? = nil) {
        id = flow.id
        serial = flow.serial ?? fallbackSerial
        timestamp = flow.startedAt
        if let lanDevice {
            appName = lanDevice.name
            appBundleID = nil
            appExecutablePath = nil
            isLANClient = true
            lanAddress = lanDevice.address
            placeholderSystemImage = lanDevice.kind.systemImage
        } else if let host = AppModel.lanClientAddress(flow.sourceHost) {
            appName = host
            appBundleID = nil
            appExecutablePath = nil
            isLANClient = true
            lanAddress = host
            placeholderSystemImage = LANDevice.Kind.unknown.systemImage
        } else {
            appName = flow.attribution?.processName ?? "—"
            appBundleID = flow.attribution?.bundleID
            appExecutablePath = flow.attribution?.executablePath
            isLANClient = false
            lanAddress = nil
            placeholderSystemImage = nil
        }
        closed = flow.closed
        route = flow.route
        rule = flow.rule
        uploadBytes = flow.uplinkBytes
        downloadBytes = flow.downlinkBytes
        url = flow.endpoint.description
        milliseconds = flow.milliseconds
        clientEnd = flow.clientEnd
        remoteEnd = flow.remoteEnd
        port = flow.endpoint.port

        idLabel = serial.map { "\($0)" } ?? "—"
        timeLabel = timestamp.formatted(date: .numeric, time: .standard)
        if !closed {
            statusLabel = "Active"
        } else if clientEnd == "write-error" || remoteEnd == "error" {
            statusLabel = "Failed"
        } else {
            statusLabel = "Completed"
        }
        routeLabel = route.description
        let match = Self.ruleMatchLabel(rule)
        ruleLabel = match.isEmpty ? "—" : match
        switch port {
        case 443, 8443: protocolLabel = "HTTPS"
        case 80, 8080: protocolLabel = "HTTP"
        default: protocolLabel = "TCP"
        }
        if let lanAddress {
            accountingKey = "lan:\(lanAddress)"
        } else if let appBundleID, !appBundleID.isEmpty {
            accountingKey = appBundleID
        } else {
            accountingKey = appName
        }
        hostLabel = Self.host(of: url)
        searchText = [url, appName, routeLabel, ruleLabel, statusLabel, protocolLabel, idLabel].joined(separator: "\n")
    }

    /// Filter field match (case-insensitive) on URL, app, route, rule,
    /// status, protocol or ID.
    func matches(_ query: String) -> Bool {
        searchText.localizedCaseInsensitiveContains(query)
    }

    private static func host(of url: String) -> String {
        if url.hasPrefix("["), let end = url.firstIndex(of: "]") {
            return String(url[url.startIndex...end])
        }
        if let colon = url.lastIndex(of: ":"), colon > url.startIndex {
            return String(url[..<colon])
        }
        return url
    }

    /// `TYPE,payload,policy` from `inspectorLabel` — drop the trailing policy,
    /// which already appears outside the parentheses.
    private static func ruleMatchLabel(_ rule: String) -> String {
        let trimmed = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard let comma = trimmed.lastIndex(of: ",") else { return trimmed }
        return String(trimmed[..<comma])
    }

    var sortSerial: UInt64 { serial ?? 0 }

    var sortDuration: Int { durationMilliseconds }

    var durationLabel: String {
        let ms = durationMilliseconds
        if ms < 1 { return "—" }
        if ms < 1_000 { return "\(ms) ms" }
        if ms < 60_000 {
            return ms.isMultiple(of: 1_000) ? "\(ms / 1_000) s" : String(format: "%.1f s", Double(ms) / 1_000)
        }
        let seconds = ms / 1_000
        return "\(seconds / 60)m \(seconds % 60)s"
    }

    private var durationMilliseconds: Int {
        if milliseconds > 0 { return milliseconds }
        if !closed {
            return max(0, Int(Date().timeIntervalSince(timestamp) * 1_000))
        }
        return milliseconds
    }
}

struct InspectorGroupRow: Identifiable, Hashable {
    var id: String
    var title: String
    var count: Int
    var bundleID: String?
    var executablePath: String?
    var placeholderSystemImage: String?
}

/// Request inspector: group list + request table.
public struct InspectorPane: View {
    @Environment(AppModel.self) private var appModel
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    public init() {}

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            groupSidebar
        } detail: {
            InspectorDetail()
        }
        .hiddenWindowToolbarBackground()
        // Rows are rebuilt only while this is on screen.
        .onAppear { appModel.isInspectorPresented = true }
        .onDisappear {
            appModel.isInspectorPresented = false
            appModel.inspectorFilter = ""
        }
    }

    private var groupSidebar: some View {
        @Bindable var appModel = appModel
        return InspectorSidebarList(
            selection: $appModel.inspectorSelectedGroup,
            allTitle: allGroupTitle,
            allCount: appModel.inspectorAllCount,
            rows: appModel.inspectorGroupRows,
            grouping: appModel.inspectorGrouping
        )
        .navigationSplitViewColumnWidth(min: 180, ideal: 208, max: 260)
        .modifier(TopSafeAreaBarModifier {
            if appModel.capabilities.supportsProcessAttribution {
                AppSegmentedControl(
                    options: InspectorGrouping.allCases.map { ($0, $0.title) },
                    selection: $appModel.inspectorGrouping,
                    size: .small,
                    fill: true
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        })
    }

    private var allGroupTitle: String {
        appModel.inspectorGrouping == .app ? "All Apps" : "All Hosts"
    }

}

/// Detail column. Kept separate so sidebar collapse does not re-render it.
private struct InspectorDetail: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme

    var body: some View {
        @Bindable var appModel = appModel
        Group {
            if let detailBuilder = appModel.hostConfiguration.plugins.inspectorDetailPanel,
               let selectedID = appModel.selectedInspectorRequestID,
               let selected = appModel.inspectorRows.first(where: { $0.id == selectedID })
            {
                VSplitView {
                    requestTable
                        .frame(minHeight: 180)
                    detailBuilder(selected, appModel)
                        .frame(minHeight: 200, idealHeight: 260)
                }
            } else {
                requestTable
            }
        }
        .background {
            if let backdrop = surfaceTheme.windowBackdrop {
                backdrop(appModel.isVPNOn)
            }
        }
            .navigationTitle("Inspector")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Picker("Scope", selection: $appModel.inspectorScope) {
                        ForEach(InspectorScope.allCases) { scope in
                            Label(scope.title, systemImage: scope.systemImage)
                                .tag(scope)
                                .help(scope.title)
                        }
                    }
                    .appToolbarSegmentedStyle()
                }
                if let toolbarExtra = appModel.hostConfiguration.plugins.inspectorToolbarExtra {
                    ToolbarItem(placement: .primaryAction) {
                        toolbarExtra(appModel)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Clear", systemImage: "xmark.circle") {
                        appModel.clearInspector()
                    }
                    .labelStyle(.iconOnly)
                    .disabled(
                        appModel.inspectorScope == .active
                            || !appModel.inspectorFlows.contains(where: \.closed)
                    )
                    .help("Clear finished requests")
                }
                // Break the pill group: without a spacer the Clear button and
                // the search field are rendered as one capsule.
                if #available(macOS 26.0, *) {
                            ToolbarSpacer(.fixed, placement: .primaryAction)
                        }
                ToolbarItem(placement: .primaryAction) {
                    ToolbarSearchField(text: $appModel.inspectorFilter, prompt: "Filter")
                }
            }
    }

    /// Rows come filtered, grouped and sorted from the model; the table does
    /// no per-row work beyond the visible cells.
    private var requestTable: some View {
        @Bindable var appModel = appModel
        return InspectorRequestTable(
            rows: appModel.inspectorRows,
            selection: $appModel.selectedInspectorRequestID,
            sortOrder: $appModel.inspectorSortOrder
        )
        .overlay {
            if appModel.inspectorRows.isEmpty {
                ContentUnavailableView {
                    Label("No Requests", systemImage: "list.bullet.rectangle")
                } description: {
                    Text(emptyDescription)
                }
            }
        }
    }

    private var emptyDescription: String {
        if !appModel.inspectorSelectedGroup.isEmpty {
            return "No requests in this group."
        }
        return appModel.inspectorScope == .active
            ? "Active flows will appear here once the tunnel reports connections."
            : "Recent requests will appear here once the tunnel reports connections."
    }

}

#Preview("Inspector") {
    InspectorPane()
        .environment(AppModel.preview)
        .frame(width: 980, height: 640)
}

private struct TopSafeAreaBarModifier<Bar: View>: ViewModifier {
    @ViewBuilder var bar: () -> Bar

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.safeAreaBar(edge: .top, content: bar)
        } else {
            content.safeAreaInset(edge: .top, content: bar)
        }
    }
}
