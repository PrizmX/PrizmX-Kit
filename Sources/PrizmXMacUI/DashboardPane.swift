import AppKit
import SwiftUI
import PrizmXConfig
import PrizmXServices
import PrizmXUIComponents
import PrizmXUIEngine

/// Home tiled like system widgets: 1×1 / 2×1 / 2×2, drag to reorder.
struct HomePane: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme
    @State private var layout = HomeWidgetLayout()
    @State private var dropTarget: HomeWidgetID?
    @AppStorage("homeTrafficScope") private var trafficScopeRaw = TrafficScope.today.rawValue
    @AppStorage("homeTrafficRankScope") private var rankScopeRaw = TrafficRankScope.app.rawValue
    @AppStorage("homeDidShowReorderTip") private var didShowReorderTip = false
    @State private var showsEgressInfo = false
    @State private var showsCustomizeSheet = false
    @State private var showsDNSCacheSheet = false
    @State private var dnsCacheStats = DNSCacheSummary()
    @State private var isRefreshingDNSCache = false
    @State private var heldInputs = HeldInputs()

    /// Last values of the widgets fed every second. While no window can show
    /// Home they are served from here without reading the model, so a hidden
    /// board stops re-rendering each second; becoming visible reads them anew.
    private final class HeldInputs {
        private var values: [String: Any] = [:]

        func value<T>(_ key: String, live: Bool, _ read: () -> T) -> T {
            if !live, let held = values[key] as? T { return held }
            let fresh = read()
            values[key] = fresh
            return fresh
        }
    }

    private func held<T>(_ key: String, _ read: () -> T) -> T {
        heldInputs.value(key, live: appModel.anyWindowVisible, read)
    }

    /// Set when the first profile is added from the welcome page; it then
    /// stays up until Done so the user can pick System Proxy / TUN.
    @State private var isFinishingWelcome = false

    var body: some View {
        if appModel.dashboard.profiles.profiles.isEmpty || isFinishingWelcome {
            WelcomeView { isFinishingWelcome = false }
                .navigationTitle("Home")
                .onAppear { isFinishingWelcome = true }
        } else {
            board
        }
    }

    @ViewBuilder
    private var board: some View {
        let supportsCustomize = appModel.plugins.homeCustomizeSheet != nil
        let customWidgets = appModel.plugins.customHomeWidgets
        let placed = layout.packed(customWidgets: customWidgets, respectsHidden: supportsCustomize)
        let rows = placed.map { $0.row + $0.size.rows }.max() ?? 0
        let showsDNSCacheCard = supportsCustomize && layout.isVisible(.dnsCache)

        GeometryReader { geo in
            let availableWidth = max(0, geo.size.width - WidgetGrid.horizontalMargin * 2)
            let unit = WidgetGrid.unit(for: availableWidth)
            let boardWidth = WidgetGrid.boardWidth(unit: unit)

            VStack(alignment: .leading, spacing: WidgetGrid.spacing) {
                if let headerBar = appModel.plugins.homeHeaderBar {
                    headerBar(appModel, layout) {
                        showsCustomizeSheet = true
                    }
                    .frame(width: boardWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
                } else {
                    headerFacts(unit: unit)
                        .frame(width: boardWidth, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 20)
                }
                if !didShowReorderTip {
                    reorderTip
                        .frame(width: boardWidth, alignment: .leading)
                        .frame(maxWidth: .infinity)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: WidgetGrid.spacing) {
                        if placed.isEmpty {
                            let emptyCard = VStack(spacing: 12) {
                                Image(systemName: "square.grid.2x2")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                Text("All Home widgets are hidden")
                                    .font(.headline)
                                if supportsCustomize {
                                    Button("Customize Widgets…") {
                                        showsCustomizeSheet = true
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                            }
                            .frame(width: boardWidth, height: 220)

                            if let decorate = surfaceTheme.cardSurface {
                                decorate(AnyView(emptyCard), surfaceTheme.cardCornerRadius, false)
                            } else {
                                emptyCard
                                    .background(WidgetChrome.fill, in: WidgetChrome.shape)
                            }
                        } else {
                            ZStack(alignment: .topLeading) {
                                ForEach(placed) { item in
                                    placedCard(item, unit: unit)
                                }
                            }
                            .environment(\.widgetUnit, unit)
                            .frame(
                                width: boardWidth,
                                height: WidgetGrid.boardHeight(rows: rows, unit: unit),
                                alignment: .topLeading
                            )
                        }
                    }
                    .frame(width: boardWidth)
                    .padding(.bottom, WidgetGrid.horizontalMargin)
                    .frame(maxWidth: .infinity)
                }
                .scrollContentBackground(.hidden)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear {
            layout.applyDefaultsIfNeeded(
                customWidgets: customWidgets,
                defaultHidden: appModel.plugins.defaultHiddenHomeWidgets
            )
        }
        .sheet(isPresented: $showsCustomizeSheet) {
            if let customizeSheet = appModel.plugins.homeCustomizeSheet {
                customizeSheet(layout, customWidgets)
                    .frame(minWidth: 460, minHeight: 500)
            }
        }
        .sheet(isPresented: $showsDNSCacheSheet) {
            DNSCacheSheet()
        }
        .navigationTitle("Home")
        .task {
            layout.applyDefaultsIfNeeded(
                customWidgets: customWidgets,
                defaultHidden: appModel.plugins.defaultHiddenHomeWidgets
            )
            let dnsVisible = supportsCustomize && layout.isVisible(.dnsCache)
            async let latencyTask: Void = appModel.refreshPathLatency()
            async let egressTask: Void = appModel.refreshEgress()
            if dnsVisible {
                await refreshDNSCacheStats()
            }
            _ = await (latencyTask, egressTask)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15 * 60))
                guard !Task.isCancelled else { return }
                await appModel.refreshEgress()
            }
        }
        // Node / mode / takeover / network changes schedule a coalesced
        // refresh in AppModel — no per-event onChange here (that raced the
        // route change and double-queried).
        .onChange(of: appModel.dashboard.status) {
            appModel.scheduleEgressRefresh()
            if showsDNSCacheCard {
                Task { await refreshDNSCacheStats() }
            }
        }
        .onChange(of: showsDNSCacheCard) { _, visible in
            if visible {
                Task { await refreshDNSCacheStats() }
            }
        }
        .onChange(of: showsDNSCacheSheet) { _, open in
            if !open, showsDNSCacheCard {
                Task { await refreshDNSCacheStats() }
            }
        }
    }

    private func placedCard(_ item: PlacedWidget, unit: CGFloat) -> some View {
        card(item.id)
            .opacity(dropTarget == item.id ? 0.72 : 1)
            .overlay {
                if dropTarget == item.id {
                    WidgetChrome.shape
                        .stroke(WidgetChrome.accent, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
            .draggable(item.id.rawValue)
            .dropDestination(for: String.self) { items, _ in
                guard let raw = items.first else {
                    return false
                }
                let dragged = HomeWidgetID(rawValue: raw)
                layout.move(dragged, onto: item.id)
                didShowReorderTip = true
                return true
            } isTargeted: { hovering in
                dropTarget = hovering ? item.id : nil
            }
            .offset(
                x: CGFloat(item.column) * (unit + WidgetGrid.spacing),
                y: CGFloat(item.row) * (unit + WidgetGrid.spacing)
            )
            .contextMenu {
                if appModel.plugins.homeCustomizeSheet != nil {
                    let widgetTitle: String = {
                        if case .custom(let customID) = item.id,
                           let custom = appModel.plugins.customHomeWidget(for: customID) {
                            return custom.title
                        }
                        return item.id.title
                    }()
                    Button("Hide \"\(widgetTitle)\"") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            layout.hide(item.id)
                        }
                    }
                    Divider()
                    Button("Customize Widgets…") {
                        showsCustomizeSheet = true
                    }
                }
            }
    }

    // MARK: - Facts header

    private var reorderTip: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.draw")
            Text("Drag widgets to reorder.")
            Spacer(minLength: 8)
            Button {
                didShowReorderTip = true
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(WidgetChrome.fill, in: Capsule())
    }

    private func headerFacts(unit: CGFloat) -> some View {
        HStack(alignment: .top, spacing: WidgetGrid.spacing) {
            headerFact("Network") {
                if appModel.networkLink.canRequestSSIDAccess {
                    Button {
                        appModel.networkLink.requestSSIDAccess()
                    } label: {
                        networkFactLabel
                    }
                    .buttonStyle(.plain)
                    .help("Allow Location access to show the Wi-Fi name")
                } else {
                    networkFactLabel
                }
            }
            .frame(width: unit, alignment: .leading)
            headerFact("Profile") {
                HStack(spacing: 6) {
                    Image(systemName: profileHeaderIcon)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                    Text(appModel.dashboard.activeProfileName)
                        .font(.headline)
                        .lineLimit(1)
                }
                .frame(height: 18, alignment: .leading)
            }
            .frame(width: unit, alignment: .leading)
            headerFact("Mode") {
                HStack(spacing: 6) {
                    Image(systemName: appModel.outboundMode.systemImage)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                    Text(appModel.outboundMode.title)
                        .font(.headline)
                        .lineLimit(1)
                }
                .frame(height: 18, alignment: .leading)
            }
            .frame(width: unit, alignment: .leading)
            headerFact("External IP") {
                Button {
                    showsEgressInfo = true
                } label: {
                    HStack(spacing: 6) {
                        if let flag = appModel.egressInfo?.flagEmoji {
                            Text(flag)
                                .font(.headline)
                        }
                        Text(appModel.egressIP)
                            .font(.headline)
                            .lineLimit(1)
                        Image(systemName: "info.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .help("IP details")
                .popover(isPresented: $showsEgressInfo, arrowEdge: .bottom) {
                    ExternalIPPopover()
                        .environment(appModel)
                }
            }
            .frame(width: unit, alignment: .leading)
        }
    }

    private var networkFactLabel: some View {
        HStack(spacing: 6) {
            Image(systemName: appModel.networkLink.kind.systemImage)
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(appModel.networkLink.title)
                .font(.headline)
                .lineLimit(1)
            if appModel.networkLink.canRequestSSIDAccess {
                Image(systemName: "info.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func card(_ id: HomeWidgetID) -> some View {
        @Bindable var model = appModel
        switch id {
        case .outbound: outboundWidget
        case .custom(let customID):
            if let widget = appModel.plugins.customHomeWidget(for: customID) {
                widget.makeView(appModel)
            }
        case .takeover:
            TakeoverCard(
                headerTitle: appModel.capabilities.supportsSystemProxy ? "Takeover" : "Tunnel Control",
                headline: takeoverHeadline,
                // The session clock's TimelineView only ticks while a window
                // can actually show it.
                startedAt: appModel.isVPNOn && appModel.anyWindowVisible ? appModel.sessionStartedAt : nil,
                proxyIsOn: appModel.capabilities.supportsSystemProxy ? $model.systemProxyEnabled : nil,
                tunIsOn: $model.tunModeEnabled,
                tunTitle: appModel.capabilities.supportsSystemProxy ? "TUN" : "VPN Tunnel",
                tunSubtitle: appModel.capabilities.supportsSystemProxy ? "All traffic via utun" : "All traffic via Packet Tunnel"
            )
        case .subscription: profileWidget
        case .node: nodeWidget
        case .latency: latencyWidget
        case .connections: connectionsWidget
        case .upload:
            RateCard(
                title: "Upload",
                systemImage: "arrow.up",
                series: .upload,
                livePoints: appModel.dashboard.speedHistory
            )
        case .download:
            RateCard(
                title: "Download",
                systemImage: "arrow.down",
                series: .download,
                livePoints: appModel.dashboard.speedHistory
            )
        case .totalTraffic: trafficWidget
        case .ranking: rankingWidget
        case .lan: lanWidget
        case .overrideDNS:
            OverrideDNSCard(isOn: $model.overrideDNSEnabled)
        case .dnsCache:
            dnsCacheWidget
        }
    }

    private var dnsCacheWidget: some View {
        DNSCacheCard(
            isConnected: appModel.isVPNOn,
            totalCount: dnsCacheStats.total,
            directCount: dnsCacheStats.direct,
            proxyCount: dnsCacheStats.proxy,
            skipCount: appModel.fakeIPFilters.count
        ) {
            WidgetIconButton(
                systemImage: "arrow.clockwise",
                help: "Refresh DNS cache",
                enabled: appModel.isVPNOn,
                isLoading: isRefreshingDNSCache
            ) {
                Task { await refreshDNSCacheStats() }
            }
        }
        .onTapGesture {
            showsDNSCacheSheet = true
        }
        .help("Click to inspect DNS cache")
    }

    private func refreshDNSCacheStats() async {
        guard appModel.isVPNOn else {
            dnsCacheStats = DNSCacheSummary()
            return
        }
        guard !isRefreshingDNSCache else { return }
        isRefreshingDNSCache = true
        defer { isRefreshingDNSCache = false }
        let entries = await appModel.dashboard.vpn.fetchDNSCache()
        let next = DNSCacheSummary(entries: entries)
        if next != dnsCacheStats {
            dnsCacheStats = next
        }
    }

    // MARK: - Outbound / Takeover

    private var outboundWidget: some View {
        @Bindable var model = appModel
        return OutboundCard(
            headline: outboundHeadline,
            hintIcon: appModel.outboundMode.systemImage,
            hintText: appModel.outboundMode.summary
        ) {
            AppSegmentedControl(
                options: OutboundMode.allCases.map { ($0, $0.title) },
                selection: $model.outboundMode,
                size: .large,
                fill: true
            )
        }
    }

    private var takeoverHeadline: String {
        switch (appModel.systemProxyActive, appModel.tunModeEnabled) {
        case (true, true): "Proxy + TUN"
        case (true, false): "System Proxy"
        case (false, true): appModel.capabilities.supportsSystemProxy ? "TUN" : "Active"
        case (false, false): "Off"
        }
    }

    // MARK: - Profile / Node

    private var profileWidget: some View {
        let profile = appModel.dashboard.profiles.activeProfile
        return ProfileCard(
            name: profile?.name,
            isSubscription: profile?.isSubscription == true,
            updatedText: relativeUpdate(profile?.lastUpdated),
            expiresText: profile?.expiresAt.map { $0.formatted(date: .abbreviated, time: .omitted) },
            usedBytes: profile?.usedBytes ?? 0,
            totalBytes: profile?.totalBytes ?? 0,
            formatLabel: profile?.formatLabel ?? "—"
        ) {
            if let profile {
                if profile.isSubscription {
                    WidgetIconButton(systemImage: "arrow.clockwise", help: "Update subscription") {
                        Task { await appModel.refreshSubscription(id: profile.id) }
                    }
                } else {
                    WidgetIconButton(systemImage: "arrow.clockwise", help: "Reload local profile and providers") {
                        appModel.reloadActiveProfile()
                    }
                }
            }
        }
    }

    private var nodeWidget: some View {
        NodeCard(
            name: appModel.dashboard.activeNodeName,
            protocolText: selectedNode?.protocolLabel ?? "—",
            latencyText: latencyDisplay,
            groupText: appModel.dashboard.profiles.activeProfile?.selectedGroupName ?? "—"
        ) {
            WidgetIconButton(systemImage: "chevron.right", help: "Select node (⌘K)") {
                appModel.presentNodePicker(using: openWindow)
            }
        }
    }

    // MARK: - Metrics

    private var latencyWidget: some View {
        let parts = latencyParts
        return LatencyCard(
            value: parts.value,
            unit: parts.unit,
            dnsText: latencyFoot(appModel.dnsLatency),
            proxyText: latencyFoot(appModel.selectedNodeLatency)
        ) {
            WidgetIconButton(
                systemImage: "arrow.clockwise",
                help: "Test internet, DNS, and proxy latency",
                enabled: !appModel.isMeasuringPathLatency
            ) {
                Task { await appModel.refreshPathLatency() }
            }
        }
    }

    private var connectionsWidget: some View {
        let counts = held("connections") {
            let metrics = appModel.dashboard.vpn.lastMetrics
            let flows = metrics.activeFlows
            return (
                tcp: metrics.tcpConnections,
                udp: metrics.udpConnections,
                processes: Set(flows.compactMap { $0.attribution?.accountingKey }).count,
                hosts: Set(flows.map(\.endpoint.host.description)).count
            )
        }
        return ConnectionsCard(
            tcpCount: counts.tcp,
            udpCount: counts.udp,
            processesText: appModel.capabilities.supportsProcessAttribution ? "\(counts.processes)" : nil,
            hostsText: "\(counts.hosts)"
        )
    }

    private var lanWidget: some View {
        @Bindable var model = appModel
        let listen = appModel.inboundListen
        return LANCard(
            isOn: $model.allowLANEnabled,
            address: appModel.lanCardAddress,
            httpPort: Int(listen.systemProxyHTTPPort),
            socksPort: Int(listen.systemProxySOCKSPort),
            deviceCount: held("lanDevices") { appModel.lanClientRows.count }
        )
    }

    // MARK: - Traffic / Ranking

    /// The ledger is kept in memory only, so the card offers today and
    /// everything since the app launched, not the month.
    private enum TrafficScope: String, CaseIterable {
        case today
        case session

        var title: String {
            switch self {
            case .today: "Today"
            case .session: "Since Launch"
            }
        }
    }

    private var trafficWidget: some View {
        let scope = TrafficScope(rawValue: trafficScopeRaw) ?? .today
        let totals = held("traffic.\(scope.rawValue)") {
            switch scope {
            case .today: appModel.trafficLedger.totals(for: .day)
            case .session: appModel.trafficLedger.sessionTotals()
            }
        }
        return TrafficCard(totals: totals) {
            AppSegmentedControl(
                options: TrafficScope.allCases.map { ($0.rawValue, $0.title) },
                selection: $trafficScopeRaw,
                size: .small
            )
        }
    }

    private var rankingWidget: some View {
        let availableScopes: [TrafficRankScope] = appModel.capabilities.supportsProcessAttribution
            ? TrafficRankScope.allCases
            : TrafficRankScope.allCases.filter { $0 != .app }
        let rawScope = TrafficRankScope(rawValue: rankScopeRaw) ?? (appModel.capabilities.supportsProcessAttribution ? .app : .domain)
        let scope = availableScopes.contains(rawScope) ? rawScope : (availableScopes.first ?? .domain)
        let ranking = held("ranking.\(scope.rawValue)") {
            (rows: appModel.trafficLedger.rows(for: scope), hourly: appModel.trafficLedger.hourly())
        }
        return RankingCard(
            rows: ranking.rows,
            hourly: ranking.hourly,
            emptyText: scope.emptyDescription,
            iconImage: { row in
                AppIcon.image(bundleID: row.bundleID, executablePath: nil)
            }
        ) {
            AppSegmentedControl(
                options: availableScopes.map { ($0.rawValue, $0.title) },
                selection: Binding(
                    get: { scope.rawValue },
                    set: { rankScopeRaw = $0 }
                ),
                size: .small,
                fill: true
            )
        }
    }

    // MARK: - Helpers

    private var selectedNode: OutboundNode? {
        guard let id = appModel.nodeList.selectedNodeID else { return nil }
        return appModel.nodeList.filteredNodes.first { $0.id == id }
    }

    /// Local file vs subscription URL, matching the Profiles table.
    private var profileHeaderIcon: String {
        let profile = appModel.dashboard.profiles.activeProfile
        if profile == nil { return "doc" }
        return profile?.isSubscription == true ? "link.circle" : "doc.text"
    }

    private var outboundHeadline: String {
        switch appModel.dashboard.status {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .reconnecting: "Reconnecting"
        case .disconnecting: "Disconnecting"
        case .error: "Error"
        case .invalid, .disconnected:
            appModel.systemProxyActive ? "Listening" : "Disconnected"
        }
    }

    private func relativeUpdate(_ date: Date?) -> String {
        guard let date else { return "—" }
        return Self.relativeFormatter.localizedString(for: date, relativeTo: .now)
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    private var latencyParts: (value: String, unit: String) {
        guard let rtt = appModel.internetLatency, !LatencyFormat.isTimeout(rtt) else {
            return ("—", "")
        }
        return LatencyFormat.parts(rtt)
    }

    private func latencyFoot(_ milliseconds: Double?) -> String {
        guard milliseconds != nil else { return "—" }
        return LatencyFormat.label(milliseconds)
    }

    private var latencyDisplay: String {
        guard appModel.hasSelectedNodePing else { return "—" }
        return LatencyFormat.label(appModel.selectedNodeLatency)
    }

    private func headerFact(_ title: String, _ value: String) -> some View {
        headerFact(title) {
            Text(value)
                .font(.headline)
                .lineLimit(1)
        }
    }

    private func headerFact<Content: View>(_ title: String, @ViewBuilder value: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.caption)
                .foregroundStyle(.secondary)
            value()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

}

typealias DashboardPane = HomePane

#Preview("Home") {
    NavigationStack {
        HomePane()
    }
    .environment(AppModel.preview)
    .frame(width: 980, height: 980)
}
