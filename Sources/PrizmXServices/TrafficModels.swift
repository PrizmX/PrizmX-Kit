import Foundation

/// Day / Month bucket selector for traffic totals.
public enum TrafficPeriod: String, CaseIterable, Identifiable, Sendable, Codable {
    case day
    case month

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: "Day"
        case .month: "Month"
        }
    }
}

/// Ranking breakdown selector.
public enum TrafficRankScope: String, CaseIterable, Identifiable, Sendable, Codable {
    case app
    case domain
    case policy
    /// Where traffic left: DIRECT or a node.
    case exit

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .app: "App"
        case .domain: "Domain"
        case .policy: "Policy"
        case .exit: "Outbound"
        }
    }

    public var emptyDescription: String {
        switch self {
        case .app: "App totals appear after the packet tunnel attributes flows."
        case .domain: "Domain totals appear when requests are classified."
        case .policy: "Policy totals appear when rules match traffic."
        case .exit: "Outbound totals appear once traffic leaves through DIRECT or a node."
        }
    }
}

public struct TrafficRankRow: Identifiable, Hashable, Sendable, Codable {
    public var id: String
    public var name: String
    public var bytes: UInt64
    public var fraction: Double
    public var systemImage: String
    public var bundleID: String?
    public var tcpBytes: UInt64
    public var udpBytes: UInt64

    public init(
        id: String,
        name: String,
        bytes: UInt64,
        fraction: Double,
        systemImage: String = "app.fill",
        bundleID: String? = nil,
        tcpBytes: UInt64 = 0,
        udpBytes: UInt64 = 0
    ) {
        self.id = id
        self.name = name
        self.bytes = bytes
        self.fraction = fraction
        self.systemImage = systemImage
        self.bundleID = bundleID
        self.tcpBytes = tcpBytes
        self.udpBytes = udpBytes
    }
}

public struct RankingHourSample: Identifiable, Hashable, Sendable, Codable {
    /// Position in the rolling 24-hour window (0 = oldest, 23 = current hour).
    public var index: Int
    /// Clock hour 0...23 for axis labels.
    public var hour: Int
    /// Start of this hour (local).
    public var startedAt: Date
    public var bytes: Double
    public var proxyBytes: UInt64
    public var directBytes: UInt64
    public var id: Int { index }

    public init(
        hour: Int,
        bytes: Double,
        index: Int? = nil,
        startedAt: Date = .now,
        proxyBytes: UInt64 = 0,
        directBytes: UInt64 = 0
    ) {
        self.hour = hour
        self.bytes = bytes
        self.index = index ?? hour
        self.startedAt = startedAt
        self.proxyBytes = proxyBytes
        self.directBytes = directBytes
    }
}

public struct TrafficTotals: Sendable, Hashable, Codable {
    public var uploadProxy: UInt64 = 0
    public var uploadDirect: UInt64 = 0
    public var downloadProxy: UInt64 = 0
    public var downloadDirect: UInt64 = 0
    public var uploadDirectTCP: UInt64 = 0
    public var downloadDirectTCP: UInt64 = 0
    public var uploadDirectUDP: UInt64 = 0
    public var downloadDirectUDP: UInt64 = 0
    public var uploadProxyTCP: UInt64 = 0
    public var downloadProxyTCP: UInt64 = 0
    public var uploadProxyUDP: UInt64 = 0
    public var downloadProxyUDP: UInt64 = 0

    public init(
        uploadProxy: UInt64 = 0,
        uploadDirect: UInt64 = 0,
        downloadProxy: UInt64 = 0,
        downloadDirect: UInt64 = 0,
        uploadDirectTCP: UInt64 = 0,
        downloadDirectTCP: UInt64 = 0,
        uploadDirectUDP: UInt64 = 0,
        downloadDirectUDP: UInt64 = 0,
        uploadProxyTCP: UInt64 = 0,
        downloadProxyTCP: UInt64 = 0,
        uploadProxyUDP: UInt64 = 0,
        downloadProxyUDP: UInt64 = 0
    ) {
        self.uploadProxy = uploadProxy
        self.uploadDirect = uploadDirect
        self.downloadProxy = downloadProxy
        self.downloadDirect = downloadDirect
        self.uploadDirectTCP = uploadDirectTCP
        self.downloadDirectTCP = downloadDirectTCP
        self.uploadDirectUDP = uploadDirectUDP
        self.downloadDirectUDP = downloadDirectUDP
        self.uploadProxyTCP = uploadProxyTCP
        self.downloadProxyTCP = downloadProxyTCP
        self.uploadProxyUDP = uploadProxyUDP
        self.downloadProxyUDP = downloadProxyUDP
    }

    enum CodingKeys: String, CodingKey {
        case uploadProxy, uploadDirect, downloadProxy, downloadDirect
        case uploadDirectTCP, downloadDirectTCP, uploadDirectUDP, downloadDirectUDP
        case uploadProxyTCP, downloadProxyTCP, uploadProxyUDP, downloadProxyUDP
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uploadProxy = try container.decodeIfPresent(UInt64.self, forKey: .uploadProxy) ?? 0
        uploadDirect = try container.decodeIfPresent(UInt64.self, forKey: .uploadDirect) ?? 0
        downloadProxy = try container.decodeIfPresent(UInt64.self, forKey: .downloadProxy) ?? 0
        downloadDirect = try container.decodeIfPresent(UInt64.self, forKey: .downloadDirect) ?? 0
        uploadDirectTCP = try container.decodeIfPresent(UInt64.self, forKey: .uploadDirectTCP) ?? 0
        downloadDirectTCP = try container.decodeIfPresent(UInt64.self, forKey: .downloadDirectTCP) ?? 0
        uploadDirectUDP = try container.decodeIfPresent(UInt64.self, forKey: .uploadDirectUDP) ?? 0
        downloadDirectUDP = try container.decodeIfPresent(UInt64.self, forKey: .downloadDirectUDP) ?? 0
        uploadProxyTCP = try container.decodeIfPresent(UInt64.self, forKey: .uploadProxyTCP) ?? 0
        downloadProxyTCP = try container.decodeIfPresent(UInt64.self, forKey: .downloadProxyTCP) ?? 0
        uploadProxyUDP = try container.decodeIfPresent(UInt64.self, forKey: .uploadProxyUDP) ?? 0
        downloadProxyUDP = try container.decodeIfPresent(UInt64.self, forKey: .downloadProxyUDP) ?? 0
    }

    public var upload: UInt64 { uploadProxy &+ uploadDirect }
    public var download: UInt64 { downloadProxy &+ downloadDirect }
    public var combined: UInt64 { upload &+ download }
    public var directTotal: UInt64 { uploadDirect &+ downloadDirect }
    public var proxyTotal: UInt64 { uploadProxy &+ downloadProxy }
}

/// Peak overall bytes/sec observed since launch, split by direction.
public struct TotalPeakRates: Hashable, Sendable {
    public var downloadBytesPerSecond: Double
    public var uploadBytesPerSecond: Double

    public init(
        downloadBytesPerSecond: Double = 0,
        uploadBytesPerSecond: Double = 0
    ) {
        self.downloadBytesPerSecond = downloadBytesPerSecond
        self.uploadBytesPerSecond = uploadBytesPerSecond
    }
}

/// Peak bytes/sec observed since launch, split by TCP/UDP and direction.
public struct TransportPeakRates: Hashable, Sendable {
    public var tcpDownloadBytesPerSecond: Double
    public var tcpUploadBytesPerSecond: Double
    public var udpDownloadBytesPerSecond: Double
    public var udpUploadBytesPerSecond: Double

    public init(
        tcpDownloadBytesPerSecond: Double = 0,
        tcpUploadBytesPerSecond: Double = 0,
        udpDownloadBytesPerSecond: Double = 0,
        udpUploadBytesPerSecond: Double = 0
    ) {
        self.tcpDownloadBytesPerSecond = tcpDownloadBytesPerSecond
        self.tcpUploadBytesPerSecond = tcpUploadBytesPerSecond
        self.udpDownloadBytesPerSecond = udpDownloadBytesPerSecond
        self.udpUploadBytesPerSecond = udpUploadBytesPerSecond
    }
}

/// Since-launch TCP / UDP directional totals for a single triggered policy group.
public struct PolicySessionTraffic: Identifiable, Hashable, Sendable {
    public var policy: String
    public var tcpUpload: UInt64
    public var tcpDownload: UInt64
    public var udpUpload: UInt64
    public var udpDownload: UInt64
    public var peakRates: TransportPeakRates

    public var id: String { policy }
    public var tcpTotal: UInt64 { tcpUpload &+ tcpDownload }
    public var udpTotal: UInt64 { udpUpload &+ udpDownload }
    public var combined: UInt64 { tcpTotal &+ udpTotal }

    public init(
        policy: String,
        tcpUpload: UInt64 = 0,
        tcpDownload: UInt64 = 0,
        udpUpload: UInt64 = 0,
        udpDownload: UInt64 = 0,
        peakRates: TransportPeakRates = TransportPeakRates()
    ) {
        self.policy = policy
        self.tcpUpload = tcpUpload
        self.tcpDownload = tcpDownload
        self.udpUpload = udpUpload
        self.udpDownload = udpDownload
        self.peakRates = peakRates
    }
}
