import Foundation
import Testing
@testable import PrizmXServices

private func sample(uplink: UInt64, domains: [String: UInt64]) -> VPNMetrics {
    var metrics = VPNMetrics.zero
    metrics.uplinkBytes = uplink
    metrics.domainBytes = domains.mapValues { TrafficByteCount(up: $0, down: 0) }
    return metrics
}

@MainActor
@Test
func trafficLedgerPrunesOldDaysAndCapsDomains() {
    let ledger = TrafficLedger(fileURL: nil)
    ledger.ingest(.zero)
    var domains: [String: UInt64] = [:]
    for index in 0..<(TrafficLedger.maxRankedKeys * 2) {
        domains["host-\(index).example"] = UInt64(index + 1)
    }
    ledger.ingest(sample(uplink: 1_000_000, domains: domains))

    let now = Date()
    // 40 days later the bucket above is outside the retention window.
    let later = Calendar.current.date(byAdding: .day, value: 40, to: now)!
    ledger.prune(now: now)
    #expect(ledger.totals(for: .day, now: now).uploadProxy > 0)
    let top = ledger.rows(for: .domain, now: now)
    #expect(top.first?.name == "host-\(TrafficLedger.maxRankedKeys * 2 - 1).example")

    ledger.prune(now: later)
    #expect(ledger.totals(for: .day, now: now).uploadProxy == 0)
}

@MainActor
@Test
func trafficLedgerRanksExitsAndCountsGroupDirectAsDirect() throws {
    let ledger = TrafficLedger(fileURL: nil)
    let counter = TrafficCounter()
    ledger.ingest(counter.snapshot())
    // A rule on a group that selects DIRECT, and a proxied UDP flow.
    counter.addBytes(up: 100, down: 900, route: FlowRoute([FlowRoute.direct, "🎯Direct"]), transport: .tcp)
    counter.addBytes(up: 50, down: 450, route: FlowRoute(["JP 03", "AI"]), transport: .udp)
    ledger.ingest(counter.snapshot())

    let totals = ledger.totals(for: .day)
    #expect(totals.uploadDirect == 100)
    #expect(totals.downloadDirect == 900)
    #expect(totals.uploadProxy == 50)
    #expect(totals.downloadProxy == 450)

    let exits = ledger.rows(for: .exit)
    #expect(exits.map(\.name) == [FlowRoute.direct, "JP 03"])
    #expect(exits.map(\.tcpBytes) == [1_000, 0])
    #expect(exits.map(\.udpBytes) == [0, 500])

    let policies = ledger.rows(for: .policy)
    #expect(policies.map(\.name) == [FlowRoute.direct, "AI"])
    // DIRECT's protocol split comes from the DIRECT exit.
    #expect(policies.first?.tcpBytes == 1_000)
    #expect(policies.last?.udpBytes == 500)
}

@MainActor
@Test
func trafficLedgerFlushWritesThrottledChanges() throws {
    let file = FileManager.default.temporaryDirectory
        .appendingPathComponent("ledger-\(UUID().uuidString)")
        .appendingPathComponent("TrafficLedger.json")
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    let ledger = TrafficLedger(fileURL: file)
    let counter = TrafficCounter()
    ledger.ingest(counter.snapshot())
    counter.addBytes(up: 100, down: 900, route: FlowRoute(["Proxies"]), transport: .tcp)
    // First change writes at once; the next one falls inside the interval.
    ledger.ingest(counter.snapshot())
    counter.addBytes(up: 50, down: 450, route: FlowRoute(["Proxies"]), transport: .tcp)
    ledger.ingest(counter.snapshot())

    ledger.flush()
    let reloaded = TrafficLedger(fileURL: file)
    let totals = reloaded.totals(for: .day)
    #expect(totals.uploadProxy == 150)
    #expect(totals.downloadProxy == 1_350)
}

@MainActor
@Test
func trafficLedgerSessionTotalsCountEverythingSinceItWasCreated() {
    let ledger = TrafficLedger(fileURL: nil)
    let counter = TrafficCounter()
    ledger.ingest(counter.snapshot())
    counter.addBytes(up: 100, down: 900, route: FlowRoute([FlowRoute.direct]), transport: .tcp)
    counter.addBytes(up: 50, down: 450, route: FlowRoute(["Proxies"]), transport: .tcp)
    ledger.ingest(counter.snapshot())
    // A tunnel restart resets the counters; the session keeps what it had.
    ledger.ingest(TrafficCounter().snapshot())

    let session = ledger.sessionTotals()
    #expect(session.uploadDirect == 100)
    #expect(session.downloadDirect == 900)
    #expect(session.uploadProxy == 50)
    #expect(session.downloadProxy == 450)
    #expect(session == ledger.totals(for: .day))
}

@MainActor
@Test
func trafficLedgerTracksDirectAndProxyTCPUDPAndDecodesLegacyTotals() throws {
    let ledger = TrafficLedger(fileURL: nil)
    let counter = TrafficCounter()
    ledger.ingest(counter.snapshot())
    counter.addBytes(up: 10, down: 90, route: FlowRoute([FlowRoute.direct]), transport: .tcp)
    counter.addBytes(up: 5, down: 15, route: FlowRoute([FlowRoute.direct]), transport: .udp)
    counter.addBytes(up: 20, down: 180, route: FlowRoute(["HK-01", "Proxies"]), transport: .tcp)
    counter.addBytes(up: 8, down: 32, route: FlowRoute(["HK-01", "Proxies"]), transport: .udp)
    counter.addBytes(up: 4, down: 60, route: FlowRoute(["US-01", "AI"]), transport: .tcp)
    ledger.ingest(counter.snapshot())

    for totals in [ledger.totals(for: .day), ledger.totals(for: .month), ledger.sessionTotals()] {
        #expect(totals.uploadDirectTCP == 10)
        #expect(totals.downloadDirectTCP == 90)
        #expect(totals.uploadDirectUDP == 5)
        #expect(totals.downloadDirectUDP == 15)
        #expect(totals.uploadProxyTCP == 24)
        #expect(totals.downloadProxyTCP == 240)
        #expect(totals.uploadProxyUDP == 8)
        #expect(totals.downloadProxyUDP == 32)
        #expect(totals.directTotal == 120)
        #expect(totals.proxyTotal == 304)
    }

    let policies = ledger.sessionPolicyTraffic()
    #expect(policies.map(\.policy) == ["Proxies", "AI"])
    #expect(policies[0].tcpUpload == 20)
    #expect(policies[0].tcpDownload == 180)
    #expect(policies[0].udpUpload == 8)
    #expect(policies[0].udpDownload == 32)
    #expect(policies[0].peakRates.tcpDownloadBytesPerSecond > 0)
    #expect(policies[0].peakRates.udpDownloadBytesPerSecond > 0)
    #expect(policies[1].tcpUpload == 4)
    #expect(policies[1].tcpDownload == 60)
    #expect(policies[1].udpUpload == 0)
    #expect(policies[1].udpDownload == 0)
    #expect(policies[1].peakRates.tcpDownloadBytesPerSecond > 0)
    #expect(ledger.sessionTotalPeakRates().downloadBytesPerSecond > 0)
    #expect(ledger.sessionTotalPeakRates().uploadBytesPerSecond > 0)
    #expect(ledger.sessionDirectPeakRates().tcpDownloadBytesPerSecond > 0)
    #expect(ledger.sessionDirectPeakRates().udpUploadBytesPerSecond > 0)

    let legacyJSON = Data("""
        {"uploadProxy":10,"uploadDirect":20,"downloadProxy":30,"downloadDirect":40}
        """.utf8)
    let decoded = try JSONDecoder().decode(TrafficTotals.self, from: legacyJSON)
    #expect(decoded.uploadProxy == 10)
    #expect(decoded.downloadDirect == 40)
    #expect(decoded.uploadDirectTCP == 0)
    #expect(decoded.downloadProxyUDP == 0)
}
