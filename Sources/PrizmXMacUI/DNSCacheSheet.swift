import AppKit
import PrizmXProtocols
import PrizmXUIComponents
import SwiftUI

/// Live macOS DNS cache inspector sheet opened from Settings → DNS or the Home DNS Cache card.
public struct DNSCacheSheet: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss

    @State private var entries: [DNSCacheEntry] = []
    @State private var query = ""
    @State private var roleFilter: RoleFilter = .all
    @State private var isLoading = false
    @State private var showingClearConfirm = false

    private enum RoleFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case direct = "Direct"
        case proxy = "Proxy"
        case pinned = "Pinned"

        var id: String { rawValue }

        func matches(_ role: String) -> Bool {
            switch self {
            case .all: true
            case .direct: role == "direct"
            case .proxy: role == "proxy-server"
            case .pinned: role == "pinned"
            }
        }
    }

    public init() {}

    private var filteredEntries: [DNSCacheEntry] {
        entries.filter { entry in
            roleFilter.matches(entry.role) && entry.matches(query: query)
        }
    }

    private var summary: DNSCacheSummary {
        DNSCacheSummary(entries: entries)
    }

    private var headerSubtitle: String {
        if !appModel.isVPNOn {
            return "Turn on \(appModel.capabilities.supportsSystemProxy ? "TUN" : "Tunnel") to inspect cached DNS records."
        }
        if entries.isEmpty {
            return "Resolved domains and upstream DNS answers cached by the tunnel."
        }
        let s = summary
        return "\(s.total) cached \(s.total == 1 ? "record" : "records") · \(s.direct) direct · \(s.proxy) proxy"
    }

    public var body: some View {
        let rows = filteredEntries
        VStack(spacing: 0) {
            PrizmXSheetHeader(
                "DNS Cache",
                subtitle: headerSubtitle,
                systemImage: "cylinder.split.1x2"
            ) {
                HStack(spacing: 8) {
                    Button {
                        Task { await reload() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .disabled(!appModel.isVPNOn || isLoading)

                    Button("Clear…", role: .destructive) {
                        showingClearConfirm = true
                    }
                    .controlSize(.small)
                    .disabled(!appModel.isVPNOn && entries.isEmpty)
                }
            }

            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    TextField("Filter by domain, IP, or server…", text: $query)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Picker("Role", selection: $roleFilter) {
                    ForEach(RoleFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            PrizmXSheetInsetCard(cornerRadius: 12) {
                Group {
                    if !appModel.isVPNOn {
                        emptyState(
                            icon: "network.slash",
                            title: appModel.capabilities.supportsSystemProxy ? "TUN Not Active" : "Tunnel Not Active",
                            message: "Turn on \(appModel.capabilities.supportsSystemProxy ? "TUN" : "Tunnel") to view live DNS cache entries."
                        )
                    } else if isLoading && entries.isEmpty {
                        VStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.regular)
                            Text("Loading DNS cache…")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if entries.isEmpty {
                        emptyState(
                            icon: "tray",
                            title: "No Cached Records",
                            message: "Resolved domains will appear here as apps use the network."
                        )
                    } else if rows.isEmpty {
                        emptyState(
                            icon: "magnifyingglass",
                            title: "No Matching Records",
                            message: "Try a different domain, IP address, or role filter."
                        )
                    } else {
                        TimelineView(.periodic(from: .now, by: 1)) { timeline in
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, entry in
                                        DNSCacheRowView(
                                            entry: entry,
                                            now: timeline.date,
                                            isSkipped: appModel.fakeIPFilters.contains(entry.domain),
                                            onToggleSkipFakeIP: { toggleSkipFakeIP(for: entry.domain) }
                                        )
                                        if index + 1 < rows.count {
                                            Divider()
                                                .opacity(0.45)
                                                .padding(.leading, 14)
                                        }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 14)

            SheetActionBar(doneTitle: "Done", onDone: dismiss.callAsFunction) {
                if appModel.isVPNOn {
                    Text(
                        rows.count == entries.count
                            ? "\(entries.count) \(entries.count == 1 ? "record" : "records")"
                            : "\(rows.count) / \(entries.count) records"
                    )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                }
            }
        }
        .frame(minWidth: 660, idealWidth: 720, minHeight: 480, idealHeight: 540)
        .prizmxSheetSurface()
        .task(id: appModel.dashboard.status) {
            await reload()
        }
        .sheet(isPresented: $showingClearConfirm) {
            ConfirmSheet(
                title: "Clear DNS Cache?",
                message: "Forgets cached DNS answers and reloads the active tunnel.",
                systemImage: "trash",
                doneTitle: "Clear Cache",
                doneRole: .destructive,
                onCancel: { showingClearConfirm = false },
                onDone: {
                    showingClearConfirm = false
                    appModel.clearDNSCache()
                    entries = []
                    Task {
                        try? await Task.sleep(for: .milliseconds(650))
                        await reload()
                    }
                }
            )
        }
    }

    private func emptyState(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func reload() async {
        guard appModel.isVPNOn else {
            entries = []
            return
        }
        isLoading = true
        defer { isLoading = false }
        entries = await appModel.dashboard.vpn.fetchDNSCache()
    }

    private func toggleSkipFakeIP(for domain: String) {
        if let index = appModel.fakeIPFilters.firstIndex(of: domain) {
            appModel.fakeIPFilters.remove(at: index)
        } else {
            appModel.fakeIPFilters.append(domain)
        }
    }
}

/// Isolated row view so hover state never recomputes the parent sheet's filter or counts.
private struct DNSCacheRowView: View {
    let entry: DNSCacheEntry
    let now: Date
    let isSkipped: Bool
    let onToggleSkipFakeIP: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text(entry.domain)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                tagPill(entry.recordType, tint: .secondary, neutral: true)
                tagPill(entry.roleTitle, tint: entry.roleTint, neutral: false)

                if isSkipped {
                    tagPill("Skip FakeIP", tint: .indigo, neutral: false)
                }

                Spacer(minLength: 8)

                if let latency = entry.latencyMs {
                    Text("\(latency) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if let ttl = entry.formattedTTL(relativeTo: now) {
                    Text(ttl)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(ttl == "Expired" ? Color.orange : Color.secondary)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.addresses.isEmpty ? "—" : entry.addresses.joined(separator: ", "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)

                Spacer(minLength: 8)

                if let source = entry.source, !source.isEmpty {
                    Text(source)
                        .font(.caption.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(isHovered ? Color.primary.opacity(0.045) : Color.clear)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Copy Domain") {
                copyToPasteboard(entry.domain)
            }
            if !entry.addresses.isEmpty {
                Button("Copy IP Address") {
                    copyToPasteboard(entry.addresses.joined(separator: ", "))
                }
            }
            Divider()
            Button(isSkipped ? "Remove from Skip FakeIP" : "Add to Skip FakeIP", action: onToggleSkipFakeIP)
        }
    }

    private func tagPill(_ text: String, tint: Color, neutral: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(neutral ? Color.secondary : tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule().fill(neutral ? Color.primary.opacity(0.07) : tint.opacity(0.14))
            )
    }
}
