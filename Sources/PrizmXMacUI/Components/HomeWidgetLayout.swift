import Foundation
import Observation
import PrizmXUIComponents

nonisolated public enum HomeWidgetID: Hashable, Codable, Identifiable, Sendable {
    case takeover
    case outbound
    case node
    case download
    case upload
    case latency
    case connections
    case ranking
    case totalTraffic
    case subscription
    case lan
    case overrideDNS
    case dnsCache
    case custom(String)

    public static let builtInCases: [HomeWidgetID] = [
        .takeover,
        .outbound,
        .node,
        .download,
        .upload,
        .latency,
        .connections,
        .ranking,
        .totalTraffic,
        .subscription,
        .lan,
        .overrideDNS,
        .dnsCache
    ]

    public var rawValue: String {
        switch self {
        case .takeover: "capture"
        case .outbound: "outbound"
        case .node: "node"
        case .download: "download"
        case .upload: "upload"
        case .latency: "latency"
        case .connections: "connections"
        case .ranking: "ranking"
        case .totalTraffic: "totalTraffic"
        case .subscription: "subscription"
        case .lan: "lan"
        case .overrideDNS: "overrideDNS"
        case .dnsCache: "dnsCache"
        case .custom(let id): id
        }
    }

    public init(rawValue: String) {
        switch rawValue {
        case "capture": self = .takeover
        case "outbound": self = .outbound
        case "node": self = .node
        case "download": self = .download
        case "upload": self = .upload
        case "latency": self = .latency
        case "connections": self = .connections
        case "ranking": self = .ranking
        case "totalTraffic": self = .totalTraffic
        case "subscription": self = .subscription
        case "lan": self = .lan
        case "overrideDNS": self = .overrideDNS
        case "dnsCache": self = .dnsCache
        default: self = .custom(rawValue)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var id: String { rawValue }

    public var size: WidgetSize {
        switch self {
        case .latency, .connections, .upload, .download, .overrideDNS, .dnsCache:
            return .small
        case .outbound, .takeover, .subscription, .node, .totalTraffic, .lan, .custom:
            return .medium
        case .ranking:
            return .large
        }
    }

    public var title: String {
        switch self {
        case .takeover: "Tunnel Control"
        case .outbound: "Outbound Mode"
        case .node: "Active Node"
        case .download: "Download Speed"
        case .upload: "Upload Speed"
        case .latency: "Network Latency"
        case .connections: "Active Connections"
        case .ranking: "Top Hosts Ranking"
        case .totalTraffic: "Total Traffic"
        case .subscription: "Active Profile"
        case .lan: "LAN Proxy Sharing"
        case .overrideDNS: "Override DNS"
        case .dnsCache: "DNS Cache"
        case .custom(let id): id
        }
    }

    public var summary: String {
        switch self {
        case .takeover: "Toggle VPN tunnel and view session uptime."
        case .outbound: "Quickly switch between Rule, Global, and Direct modes."
        case .node: "Inspect or switch the active proxy policy group and node."
        case .download: "Real-time download throughput curve."
        case .upload: "Real-time upload throughput curve."
        case .latency: "Direct internet and DNS response time."
        case .connections: "Live count of open TCP and UDP flows."
        case .ranking: "Traffic breakdown by top domains or hosts."
        case .totalTraffic: "Cumulative upload and download volume."
        case .subscription: "Active subscription profile and update status."
        case .lan: "Local HTTP/SOCKS address for LAN devices."
        case .overrideDNS: "Toggle public and system DNS override for proxy servers."
        case .dnsCache: "Inspect and clear cached DNS resolution records."
        case .custom: ""
        }
    }

    public var systemImage: String {
        switch self {
        case .takeover: "network"
        case .outbound: "arrow.triangle.branch"
        case .node: "server.rack"
        case .download: "arrow.down"
        case .upload: "arrow.up"
        case .latency: "gauge.with.dots.needle.67percent"
        case .connections: "point.3.connected.trianglepath.dotted"
        case .ranking: "chart.bar"
        case .totalTraffic: "arrow.up.arrow.down"
        case .subscription: "doc.text"
        case .lan: "laptopcomputer.and.iphone"
        case .overrideDNS: "globe"
        case .dnsCache: "cylinder.split.1x2"
        case .custom: "square.grid.2x2"
        }
    }
}

struct PlacedWidget: Identifiable, Hashable {
    var id: HomeWidgetID
    var column: Int
    var row: Int
    var size: WidgetSize
}

@Observable
public final class HomeWidgetLayout {
    private static let orderKey = "homeWidgetOrder"
    private static let hiddenKey = "homeWidgetHiddenIDs"
    private static let knownKey = "homeWidgetKnownIDs"

    public var order: [HomeWidgetID] {
        didSet { persistOrder() }
    }

    public var hiddenIDs: Set<HomeWidgetID> {
        didSet { persistHidden() }
    }

    public init(defaultHidden: Set<HomeWidgetID> = []) {
        let storedOrder = UserDefaults.standard.stringArray(forKey: Self.orderKey) ?? []
        var parsedOrder = storedOrder.map(HomeWidgetID.init(rawValue:))
        for id in HomeWidgetID.builtInCases where !parsedOrder.contains(id) {
            parsedOrder.append(id)
        }
        self.order = parsedOrder

        if let storedHidden = UserDefaults.standard.stringArray(forKey: Self.hiddenKey) {
            self.hiddenIDs = Set(storedHidden.map(HomeWidgetID.init(rawValue:)))
        } else {
            self.hiddenIDs = defaultHidden
        }
    }

    /// Idempotently registers host-injected widgets and applies `defaultHidden`
    /// only once per widget ID, so user visibility choices are never reverted.
    public func applyDefaultsIfNeeded(
        customWidgets: [MacHostHomeWidget],
        defaultHidden: Set<HomeWidgetID>
    ) {
        let defaults = UserDefaults.standard
        let allActiveIDs = Self.defaultOrder(customWidgets: customWidgets)

        var updatedOrder = order
        for widget in customWidgets where !updatedOrder.contains(widget.widgetID) {
            let index = min(max(0, widget.defaultInsertIndex), updatedOrder.count)
            updatedOrder.insert(widget.widgetID, at: index)
        }
        for id in allActiveIDs where !updatedOrder.contains(id) {
            updatedOrder.append(id)
        }
        if updatedOrder != order {
            order = updatedOrder
        }

        let storedKnown = defaults.stringArray(forKey: Self.knownKey)
        let storedHiddenExists = defaults.object(forKey: Self.hiddenKey) != nil

        if !storedHiddenExists {
            if !defaultHidden.isEmpty {
                hiddenIDs = defaultHidden
            }
        } else {
            let knownSet: Set<String>
            if let storedKnown {
                knownSet = Set(storedKnown)
            } else {
                // Upgrade from a version before `knownKey`: treat previously
                // persisted order IDs (excluding newly added widgets) as known.
                let previous = Set(defaults.stringArray(forKey: Self.orderKey) ?? [])
                knownSet = previous.subtracting(defaultHidden.map(\.rawValue))
            }
            let newlyIntroduced = Set(allActiveIDs.filter { !knownSet.contains($0.rawValue) })
            let toHide = defaultHidden.intersection(newlyIntroduced)
            if !toHide.isEmpty {
                hiddenIDs.formUnion(toHide)
            }
        }

        let nextKnown = allActiveIDs.map(\.rawValue).sorted()
        if storedKnown != nextKnown {
            defaults.set(nextKnown, forKey: Self.knownKey)
        }
    }

    public static func defaultOrder(customWidgets: [MacHostHomeWidget]) -> [HomeWidgetID] {
        var list = HomeWidgetID.builtInCases
        for widget in customWidgets where !list.contains(widget.widgetID) {
            let index = min(max(0, widget.defaultInsertIndex), list.count)
            list.insert(widget.widgetID, at: index)
        }
        return list
    }

    public func isVisible(_ id: HomeWidgetID) -> Bool {
        !hiddenIDs.contains(id)
    }

    public func setVisible(_ visible: Bool, for id: HomeWidgetID) {
        if visible {
            hiddenIDs.remove(id)
        } else {
            hiddenIDs.insert(id)
        }
    }

    public func hide(_ id: HomeWidgetID) {
        hiddenIDs.insert(id)
    }

    public func reset(
        customWidgets: [MacHostHomeWidget] = [],
        defaultHidden: Set<HomeWidgetID>
    ) {
        order = Self.defaultOrder(customWidgets: customWidgets)
        hiddenIDs = defaultHidden
    }

    /// Drops `dragged` into `target`'s slot; the target and everything in
    /// between shift one place toward where `dragged` came from (Home screen
    /// style), so a drop on either neighbor swaps the two.
    public func move(_ dragged: HomeWidgetID, onto target: HomeWidgetID) {
        guard dragged != target,
              let from = order.firstIndex(of: dragged),
              let to = order.firstIndex(of: target) else { return }
        order.remove(at: from)
        order.insert(dragged, at: to)
    }

    func packed(
        columns: Int = WidgetGrid.columns,
        customWidgets: [MacHostHomeWidget] = [],
        respectsHidden: Bool = true
    ) -> [PlacedWidget] {
        let customByID = Dictionary(uniqueKeysWithValues: customWidgets.map { ($0.id, $0) })
        var grid: [[Bool]] = []

        func ensureRows(_ count: Int) {
            while grid.count < count {
                grid.append(Array(repeating: false, count: columns))
            }
        }

        func canPlace(column: Int, row: Int, width: Int, height: Int) -> Bool {
            guard column + width <= columns else { return false }
            ensureRows(row + height)
            for rowIndex in row..<(row + height) {
                for columnIndex in column..<(column + width) {
                    if grid[rowIndex][columnIndex] { return false }
                }
            }
            return true
        }

        func occupy(column: Int, row: Int, width: Int, height: Int) {
            for rowIndex in row..<(row + height) {
                for columnIndex in column..<(column + width) {
                    grid[rowIndex][columnIndex] = true
                }
            }
        }

        var placed: [PlacedWidget] = []
        for id in order {
            let size: WidgetSize
            if case .custom(let customID) = id {
                guard let custom = customByID[customID] else { continue }
                size = custom.size
            } else {
                if !respectsHidden && (id == .overrideDNS || id == .dnsCache) { continue }
                size = id.size
            }
            if respectsHidden && hiddenIDs.contains(id) { continue }
            let width = size.columns
            let height = size.rows
            var row = 0
            var done = false
            while !done, row < 64 {
                for column in 0...(columns - width) {
                    if canPlace(column: column, row: row, width: width, height: height) {
                        occupy(column: column, row: row, width: width, height: height)
                        placed.append(PlacedWidget(id: id, column: column, row: row, size: size))
                        done = true
                        break
                    }
                }
                if !done { row += 1 }
            }
        }
        return placed
    }

    private func persistOrder() {
        UserDefaults.standard.set(order.map(\.rawValue), forKey: Self.orderKey)
    }

    private func persistHidden() {
        UserDefaults.standard.set(hiddenIDs.map(\.rawValue).sorted(), forKey: Self.hiddenKey)
    }
}
