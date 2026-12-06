import Foundation
import PrizmXProtocols
import SwiftUI

/// Aggregated DNS cache counts shared by macOS and iOS Home tiles and inspectors.
public struct DNSCacheSummary: Sendable, Equatable {
    public var total: Int
    public var direct: Int
    public var proxy: Int

    public init(total: Int = 0, direct: Int = 0, proxy: Int = 0) {
        self.total = total
        self.direct = direct
        self.proxy = proxy
    }

    public init(entries: [DNSCacheEntry]) {
        let directCount = entries.filter { $0.role == "direct" }.count
        self.total = entries.count
        self.direct = directCount
        self.proxy = entries.count - directCount
    }
}

public extension DNSCacheEntry {
    /// Human-readable role label shared across macOS and iOS DNS Cache views.
    var roleTitle: String {
        switch role {
        case "proxy-server": "Proxy"
        case "pinned": "Pinned"
        case "direct": "Direct"
        default: role
        }
    }

    /// Semantic tint for the entry's role pill.
    var roleTint: Color {
        switch role {
        case "proxy-server": WidgetChrome.accent
        case "pinned": WidgetChrome.trafficUpload
        default: WidgetChrome.transportTCP
        }
    }

    /// Formats remaining TTL relative to `now` consistently across platforms.
    func formattedTTL(relativeTo now: Date = .now) -> String? {
        guard let expiresAt else { return nil }
        let remaining = Int(expiresAt.timeIntervalSince(now).rounded(.up))
        guard remaining > 0 else { return "Expired" }
        if remaining < 60 { return "TTL \(remaining)s" }
        let minutes = remaining / 60
        let seconds = remaining % 60
        if minutes < 60 {
            return seconds > 0 ? "TTL \(minutes)m \(seconds)s" : "TTL \(minutes)m"
        }
        let hours = minutes / 60
        let remMin = minutes % 60
        return remMin > 0 ? "TTL \(hours)h \(remMin)m" : "TTL \(hours)h"
    }

    /// Case-insensitive search predicate over domain, resolved IPs, upstream server, record type, and role.
    func matches(query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return domain.localizedCaseInsensitiveContains(needle)
            || addresses.contains { $0.localizedCaseInsensitiveContains(needle) }
            || (source?.localizedCaseInsensitiveContains(needle) ?? false)
            || recordType.localizedCaseInsensitiveContains(needle)
            || roleTitle.localizedCaseInsensitiveContains(needle)
    }
}
