import Foundation
import Observation
import PrizmXConfig
import PrizmXNodes
import PrizmXProtocols
import PrizmXRules

/// Persist Clash / sing-box profiles in the App Group container and refresh
/// subscription URLs. Parsing is delegated to `ConfigAdapter` in Foundation.
@MainActor
@Observable
public final class ProfileStore {
    public struct Configuration: Sendable, Equatable {
        public var appGroupIdentifier: String
        /// Folder name inside the App Group container.
        public var directoryName: String
        /// Overrides the App Group container (tests, tools).
        public var rootDirectory: URL?

        public init(
            appGroupIdentifier: String = PrizmXAppGroup.identifier,
            directoryName: String = "PrizmXKit",
            rootDirectory: URL? = nil
        ) {
            self.appGroupIdentifier = appGroupIdentifier
            self.directoryName = directoryName
            self.rootDirectory = rootDirectory
        }

        /// Kit folder: `rootDirectory`, the kit the process bound (the Mac
        /// app shares one with its tunnel), or `<App Group>/<directoryName>`.
        func resolvedRoot() -> URL {
            if let rootDirectory { return rootDirectory }
            guard let root = TunnelConfigStorage.containerURL(
                appGroupIdentifier: appGroupIdentifier,
                directoryName: directoryName
            ) else {
                preconditionFailure("App Group '\(appGroupIdentifier)' is unavailable")
            }
            return root
        }

        public static let `default` = Configuration()
    }

    public enum StorageKind: Sendable, Equatable {
        /// App Group persistence.
        case disk
        /// Preview and tests; never touches the file system.
        case memory
    }

    public let configuration: Configuration
    public let storage: StorageKind

    public private(set) var profiles: [ProxyProfile] = []
    public private(set) var activeProfileID: UUID?
    public private(set) var nodeManager: NodeManager?
    public private(set) var rules: [RouteRule] = []
    /// Overlay owned by the active profile (empty when none).
    public private(set) var overlay: ProfileOverlay = .empty
    /// Combined overlay from enabled Modules (applied behind local overlay, in front of profile body).
    public private(set) var moduleOverlay: ProfileOverlay = .empty

    /// Effective overlay sent to Packet Tunnel / mixed-port (local overrides modules).
    public var effectiveOverlay: ProfileOverlay {
        overlay.merging(moduleOverlay)
    }

    /// Updates the enabled-modules overlay and rebuilds the active catalog.
    public func applyModuleOverlay(_ next: ProfileOverlay) {
        guard next != moduleOverlay else { return }
        moduleOverlay = next
        rebuildCatalog()
    }
    /// Group names from the profile body, before overlay overrides.
    public private(set) var profileGroupNames: Set<String> = []
    /// Node IDs from the profile body, before overlay overrides.
    public private(set) var profileNodeIDs: Set<String> = []
    /// Persisted group → member choices. Tracked so Policies repaints on change.
    public private(set) var policySelections: [String: String]
    public private(set) var lastError: String?
    /// Entries of the active profile the importer skipped (unsupported
    /// rules, proxies, groups). Empty when everything was imported.
    public private(set) var warnings: [ConfigWarning] = []
    @ObservationIgnored
    private var overlaysByID: [UUID: ProfileOverlay] = [:]
    /// Set when index.json was unreadable and could not be backed up:
    /// writes stay blocked so the original is never overwritten.
    @ObservationIgnored
    private var unreadableIndex: StoreFileBackup.LoadError?

    /// Records an error for the profile UI to surface. Hosts use this when
    /// they catch a throwing mutation (`saveOverlay`, `upsert`, …).
    public func recordError(_ error: Error) {
        lastError = error.localizedDescription
    }

    public var activeProfile: ProxyProfile? {
        guard let activeProfileID else { return nil }
        return profiles.first { $0.id == activeProfileID }
    }

    public var activeProfileName: String? {
        activeProfile?.name
    }

    public var activeNodeName: String? {
        guard let id = activeProfile?.selectedNodeID else { return nil }
        return nodeManager?.node(id: id)?.name
    }

    /// On-disk folder for index.json and config files.
    public var directoryURL: URL { rootURL }

    /// Config file for a profile (`configs/<uuid>.conf`).
    public func fileURL(for id: UUID) -> URL {
        configsURL.appendingPathComponent("\(id.uuidString).conf", isDirectory: false)
    }

    @ObservationIgnored
    private let fileManager: FileManager

    public init(
        configuration: Configuration = .default,
        fileManager: FileManager = .default,
        storage: StorageKind = .disk
    ) {
        self.configuration = configuration
        self.fileManager = fileManager
        self.storage = storage
        policySelections = storage == .disk ? PolicySelectionStore.load() : [:]
        guard storage == .disk else { return }
        do {
            try loadFromDisk()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Mutations

    public func upsert(_ profile: ProxyProfile, makeActive: Bool = false) throws {
        var next = profile
        if next.format == .unknown {
            next.format = ProxyProfile.inferredFormat(for: next.rawConfig)
        }
        if let index = profiles.firstIndex(where: { $0.id == next.id }) {
            profiles[index] = next
        } else {
            profiles.append(next)
        }
        if makeActive || activeProfileID == nil {
            activeProfileID = next.id
        }
        try persist(configFor: next)
        rebuildCatalogIfNeeded()
    }

    public func remove(id: UUID) throws {
        profiles.removeAll { $0.id == id }
        if activeProfileID == id {
            activeProfileID = profiles.first?.id
        }
        try persist()
        overlaysByID[id] = nil
        if storage == .disk {
            try? fileManager.removeItem(at: overlayURL(for: id))
        }
        rebuildCatalogIfNeeded()
        try? fileManager.removeItem(at: configURL(for: id))
    }

    public func rename(id: UUID, to name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let index = profiles.firstIndex(where: { $0.id == id }) else {
            throw ProfileStoreError.unknownProfile
        }
        profiles[index].name = trimmed
        try persist()
    }

    /// Validates and saves edits to an existing profile's metadata and raw config.
    @discardableResult
    public func updateContent(
        id: UUID,
        name: String,
        subscriptionURL: URL? = nil,
        rawConfig: String
    ) throws -> [ConfigWarning] {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else {
            throw ProfileStoreError.unknownProfile
        }
        let parsed = try ConfigAdapter.parseWithWarnings(rawString: rawConfig)
        var next = profiles[index]
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            next.name = trimmedName
        }
        next.subscriptionURL = subscriptionURL
        next.rawConfig = rawConfig
        next.format = ProxyProfile.inferredFormat(for: rawConfig)
        next.lastUpdated = Date()
        profiles[index] = next
        try persist(configFor: next)
        rebuildCatalogIfNeeded()
        return parsed.warnings
    }

    public func selectActiveProfile(id: UUID) throws {
        guard profiles.contains(where: { $0.id == id }) else {
            throw ProfileStoreError.unknownProfile
        }
        activeProfileID = id
        try persist()
        rebuildCatalogIfNeeded()
    }

    public func setPolicySelection(_ memberID: String, inGroup groupName: String) {
        policySelections[groupName] = memberID
        PolicySelectionStore.set(memberID, inGroup: groupName)
    }

    public func setSelectedNode(id nodeID: String, groupName: String? = nil) throws {
        guard let index = profiles.firstIndex(where: { $0.id == activeProfileID }) else {
            throw ProfileStoreError.noActiveProfile
        }
        profiles[index].selectedNodeID = nodeID
        if let groupName {
            profiles[index].selectedGroupName = groupName
        }
        try persist()
    }

    /// Replaces the overlay for `id` (default: active). Subscription refresh
    /// does not touch this file.
    public func saveOverlay(_ overlay: ProfileOverlay, for id: UUID? = nil) throws {
        guard let profileID = id ?? activeProfileID else {
            throw ProfileStoreError.noActiveProfile
        }
        guard profiles.contains(where: { $0.id == profileID }) else {
            throw ProfileStoreError.unknownProfile
        }
        overlaysByID[profileID] = overlay
        if storage == .disk {
            try fileManager.createDirectory(at: overlaysURL, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(overlay).write(to: overlayURL(for: profileID), options: .atomic)
        }
        if profileID == activeProfileID {
            self.overlay = overlay
            rebuildCatalogIfNeeded()
        }
    }

    /// Minimal Clash YAML used when a user adds manual nodes before importing
    /// any profile or subscription.
    nonisolated public static let defaultLocalProfileConfig = """
    proxies: []
    proxy-groups:
      - name: Proxy
        type: select
        proxies:
          - DIRECT
    rules:
      - MATCH,Proxy
    """

    /// Ensures there is an active profile to attach local overlay nodes to.
    /// Creates and activates a minimal `"My Nodes"` profile when none exists.
    @discardableResult
    public func ensureActiveProfileForLocalNodes(name: String = "My Nodes") throws -> UUID {
        if let activeProfileID { return activeProfileID }
        let profile = ProxyProfile(
            name: name,
            format: .clash,
            rawConfig: Self.defaultLocalProfileConfig
        )
        try upsert(profile, makeActive: true)
        return profile.id
    }

    /// Default policy group names to attach newly added manual nodes to.
    public var defaultTargetGroupNames: [String] {
        guard let groups = nodeManager?.groups, !groups.isEmpty else {
            return ["Proxy"]
        }
        if let select = groups.first(where: { $0.mode == .select }) {
            return [select.name]
        }
        return [groups[0].name]
    }

    /// Validates and saves one or more local overlay nodes on the active
    /// profile (creating a minimal local profile first if none is active).
    @discardableResult
    public func upsertOverlayNodes(
        _ incoming: [OverlayNode],
        attachDefaultGroupIfEmpty: Bool = true
    ) throws -> [OverlayNode] {
        guard !incoming.isEmpty else { return [] }
        let profileID = try ensureActiveProfileForLocalNodes()
        var next = overlay
        let fallbackGroups = attachDefaultGroupIfEmpty ? defaultTargetGroupNames : []
        var usedNames = Set(profileNodeIDs)
            .union(next.nodes.map(\.name))
            .union(["DIRECT", "REJECT", "REJECT-DROP"])
        var saved: [OverlayNode] = []

        for rawNode in incoming {
            var node = rawNode
            if node.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                node.name = "\(node.server):\(node.port)"
            }
            if node.groupNames.isEmpty, !fallbackGroups.isEmpty {
                node.groupNames = fallbackGroups
            }

            if let existingIndex = next.nodes.firstIndex(where: { $0.id == node.id }) {
                let previousName = next.nodes[existingIndex].name
                usedNames.remove(previousName)
                if node.name != previousName, usedNames.contains(node.name) {
                    node.name = Self.uniqueNodeName(node.name, existing: usedNames)
                }
                _ = try node.compile()
                usedNames.insert(node.name)
                next.nodes[existingIndex] = node
            } else {
                if usedNames.contains(node.name) {
                    node.name = Self.uniqueNodeName(node.name, existing: usedNames)
                }
                _ = try node.compile()
                usedNames.insert(node.name)
                next.nodes.append(node)
            }
            saved.append(node)
        }

        try saveOverlay(next, for: profileID)
        return saved
    }

    /// Removes a local overlay node from the active profile.
    public func removeOverlayNode(id: UUID) throws {
        var next = overlay
        let before = next.nodes.count
        next.nodes.removeAll { $0.id == id }
        guard next.nodes.count != before else { return }
        try saveOverlay(next)
    }

    private static func uniqueNodeName(_ base: String, existing: Set<String>) -> String {
        var suffix = 2
        while existing.contains("\(base) \(suffix)") {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    /// Largest subscription body accepted; anything bigger is not a profile.
    nonisolated public static let maxSubscriptionBytes = 10 * 1024 * 1024

    /// Sent with every subscription download. Panels (V2Board, Xboard, …)
    /// pick the body format from the User-Agent: naming Clash Meta / mihomo
    /// gets Clash YAML with VLESS / REALITY instead of a share-link list.
    nonisolated public static var subscriptionUserAgent: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return "clash.meta mihomo/1.19 PrizmX/\(version)"
    }

    /// Downloads a subscription URL into a new profile. Refuses a body that
    /// yields nothing usable or whose catch-all rule cannot be routed.
    /// Returns the entries the importer skipped.
    @discardableResult
    public func installSubscription(from url: URL, name: String? = nil) async throws -> [ConfigWarning] {
        let (data, response) = try await Self.downloadSubscription(from: url)
        guard let text = Self.decodeSubscriptionBody(data) else {
            throw ProfileStoreError.unreadableSubscription
        }
        // Providers first: a group fed only by them would look empty.
        await ProviderStore.prepare(configText: text)
        let parsed = try Self.validatedSubscription(text)
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var profile = ProxyProfile(
            name: trimmedName.isEmpty ? (url.host ?? "Subscription") : trimmedName,
            subscriptionURL: url,
            lastUpdated: Date(),
            rawConfig: text
        )
        profile.applySubscriptionUserInfo(from: response)
        try upsert(profile)
        return parsed.warnings
    }

    /// Adds a profile from local text (a file or a pasted share-link list).
    /// Unlike a subscription it is kept even when parts do not import, so
    /// the user can fix the file; the skipped entries are returned.
    @discardableResult
    public func importProfile(text: String, name: String) throws -> (id: UUID, warnings: [ConfigWarning]) {
        let body = Self.decodeSubscriptionBody(Data(text.utf8)) ?? text
        let warnings = (try? ConfigAdapter.parseWithWarnings(rawString: body).warnings) ?? []
        let profile = ProxyProfile(name: name, rawConfig: body)
        try upsert(profile)
        return (profile.id, warnings)
    }

    /// Downloads a subscription URL and replaces that profile's raw config.
    /// The previous config stays in place unless the download parses.
    /// Failures are also recorded in `lastError`. Returns the entries the
    /// importer skipped.
    @discardableResult
    public func refreshSubscription(id: UUID) async throws -> [ConfigWarning] {
        do {
            return try await performSubscriptionRefresh(id: id)
        } catch {
            lastError = error.localizedDescription
            throw error
        }
    }

    /// The parser skips malformed entries, so refuse a body that yields
    /// nothing usable, or whose catch-all rule points at a group that was
    /// dropped (every connection would fail), instead of saving it.
    nonisolated static func validatedSubscription(_ text: String) throws -> ConfigParseResult {
        let parsed: ConfigParseResult
        do {
            parsed = try ConfigAdapter.parseWithWarnings(rawString: text)
        } catch {
            throw ProfileStoreError.invalidSubscription(error.localizedDescription)
        }
        if parsed.router.rules.isEmpty, parsed.nodeManager.nodesByID.isEmpty {
            throw ProfileStoreError.invalidSubscription("no proxies or rules")
        }
        if let target = parsed.unroutableCatchAllTarget {
            let reason = parsed.warnings.first { $0.kind == .group && $0.text == target }?.reason
            throw ProfileStoreError.invalidSubscription(
                "the final rule targets \"\(target)\", which could not be imported"
                    + (reason.map { " (\($0))" } ?? "")
            )
        }
        return parsed
    }

    private func performSubscriptionRefresh(id: UUID) async throws -> [ConfigWarning] {
        guard let url = profiles.first(where: { $0.id == id })?.subscriptionURL else {
            throw profiles.contains(where: { $0.id == id })
                ? ProfileStoreError.missingSubscriptionURL
                : ProfileStoreError.unknownProfile
        }
        let (data, response) = try await Self.downloadSubscription(from: url)
        guard let text = Self.decodeSubscriptionBody(data) else {
            throw ProfileStoreError.unreadableSubscription
        }
        await ProviderStore.prepare(configText: text)
        let parsed = try Self.validatedSubscription(text)

        // The profile list may have changed while downloading.
        guard let index = profiles.firstIndex(where: { $0.id == id }) else {
            throw ProfileStoreError.unknownProfile
        }
        var next = profiles[index]
        next.rawConfig = text
        next.format = ProxyProfile.inferredFormat(for: text)
        next.lastUpdated = Date()
        next.applySubscriptionUserInfo(from: response)
        let previous = profiles[index]
        profiles[index] = next
        do {
            try persist(configFor: next)
        } catch {
            if let restore = profiles.firstIndex(where: { $0.id == id }) {
                profiles[restore] = previous
            }
            throw error
        }
        if activeProfileID == id {
            rebuildCatalogIfNeeded()
        }
        return parsed.warnings
    }

    /// Streams the body so an oversized response is cut off early.
    nonisolated private static func downloadSubscription(
        from url: URL
    ) async throws -> (Data, URLResponse) {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue(subscriptionUserAgent, forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ProfileStoreError.subscriptionFailed(http.statusCode)
        }
        if response.expectedContentLength > Int64(maxSubscriptionBytes) {
            throw ProfileStoreError.subscriptionTooLarge
        }
        var data = Data()
        if response.expectedContentLength > 0 {
            data.reserveCapacity(Int(response.expectedContentLength))
        }
        for try await byte in bytes {
            data.append(byte)
            if data.count > maxSubscriptionBytes {
                throw ProfileStoreError.subscriptionTooLarge
            }
        }
        return (data, response)
    }

    /// Re-parses the active profile, e.g. after its providers were
    /// downloaded.
    public func rebuildCatalog() {
        rebuildCatalogIfNeeded()
    }

    // MARK: - Disk

    public func reload() throws {
        try loadFromDisk()
    }

    // MARK: - Private

    private func rebuildCatalogIfNeeded() {
        guard let active = activeProfile, !active.rawConfig.isEmpty else {
            nodeManager = nil
            rules = []
            overlay = .empty
            profileGroupNames = []
            profileNodeIDs = []
            warnings = []
            return
        }
        overlay = loadOverlay(for: active.id)
        do {
            let body = try ConfigAdapter.parseWithWarnings(rawString: active.rawConfig)
            profileGroupNames = Set(body.nodeManager.groupsByName.keys)
            profileNodeIDs = Set(body.nodeManager.nodesByID.keys)
            let parsed = try effectiveOverlay.apply(to: body.tuple)
            rules = parsed.0.rules
            parsed.1.applySelections(PolicySelectionStore.load())
            nodeManager = parsed.1
            warnings = body.warnings
            lastError = nil
        } catch {
            nodeManager = nil
            rules = []
            profileGroupNames = []
            profileNodeIDs = []
            warnings = []
            lastError = error.localizedDescription
        }
    }

    private func loadFromDisk() throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: configsURL, withIntermediateDirectories: true)

        guard fileManager.fileExists(atPath: indexURL.path) else {
            profiles = []
            activeProfileID = nil
            nodeManager = nil
            rules = []
            profileGroupNames = []
            return
        }

        let index: ProfileIndexFile
        do {
            let data = try Data(contentsOf: indexURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            index = try decoder.decode(ProfileIndexFile.self, from: data)
        } catch {
            // A later persist() would overwrite the unreadable index and
            // orphan every profile. Keep a copy the user can recover.
            let backup = StoreFileBackup.preserve(indexURL, fileManager: fileManager)
            let failure = StoreFileBackup.LoadError(file: "index.json", backup: backup, underlying: error)
            unreadableIndex = backup == nil ? failure : nil
            throw failure
        }
        unreadableIndex = nil
        var loaded: [ProxyProfile] = []
        loaded.reserveCapacity(index.profiles.count)
        for record in index.profiles {
            let raw: String
            if let text = try? String(contentsOf: configURL(for: record.id), encoding: .utf8) {
                raw = text
            } else {
                raw = ""
            }
            loaded.append(
                ProxyProfile(
                    id: record.id,
                    name: record.name,
                    format: record.format,
                    subscriptionURL: record.subscriptionURL,
                    selectedNodeID: record.selectedNodeID,
                    selectedGroupName: record.selectedGroupName,
                    lastUpdated: record.lastUpdated,
                    usedBytes: record.usedBytes,
                    totalBytes: record.totalBytes,
                    expiresAt: record.expiresAt,
                    rawConfig: raw
                )
            )
        }
        profiles = loaded
        activeProfileID = index.activeProfileID ?? loaded.first?.id
        rebuildCatalogIfNeeded()
    }

    /// Writes the index, plus `profile`'s config when its body changed.
    /// Other configs are left alone: rewriting them would clobber external
    /// edits, or blank a file that failed to load.
    private func persist(configFor profile: ProxyProfile? = nil) throws {
        guard storage == .disk else { return }
        if let unreadableIndex { throw unreadableIndex }
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: configsURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: overlaysURL, withIntermediateDirectories: true)

        let records = profiles.map { profile in
            ProfileIndexRecord(
                id: profile.id,
                name: profile.name,
                format: profile.format,
                subscriptionURL: profile.subscriptionURL,
                selectedNodeID: profile.selectedNodeID,
                selectedGroupName: profile.selectedGroupName,
                lastUpdated: profile.lastUpdated,
                usedBytes: profile.usedBytes,
                totalBytes: profile.totalBytes,
                expiresAt: profile.expiresAt,
                isActive: profile.id == activeProfileID
            )
        }
        let index = ProfileIndexFile(activeProfileID: activeProfileID, profiles: records)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let profile {
            try profile.rawConfig.write(to: configURL(for: profile.id), atomically: true, encoding: .utf8)
        }
        try encoder.encode(index).write(to: indexURL, options: .atomic)
    }

    private var rootURL: URL {
        configuration.resolvedRoot()
    }

    private var indexURL: URL {
        rootURL.appendingPathComponent("index.json", isDirectory: false)
    }

    private var configsURL: URL {
        rootURL.appendingPathComponent("configs", isDirectory: true)
    }

    private var overlaysURL: URL {
        rootURL.appendingPathComponent("overlays", isDirectory: true)
    }

    private func configURL(for id: UUID) -> URL {
        configsURL.appendingPathComponent("\(id.uuidString).conf", isDirectory: false)
    }

    private func overlayURL(for id: UUID) -> URL {
        overlaysURL.appendingPathComponent("\(id.uuidString).json", isDirectory: false)
    }

    private func loadOverlay(for id: UUID) -> ProfileOverlay {
        if let cached = overlaysByID[id] { return cached }
        guard storage == .disk else { return .empty }
        guard let data = try? Data(contentsOf: overlayURL(for: id)),
              let overlay = try? JSONDecoder().decode(ProfileOverlay.self, from: data)
        else {
            return .empty
        }
        overlaysByID[id] = overlay
        return overlay
    }

    /// Accepts plain YAML/JSON or a base64-wrapped subscription body.
    /// Anything else (error pages, HTML) returns nil instead of being saved.
    nonisolated public static func decodeSubscriptionBody(_ data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let config = configText(trimmed) { return config }
        guard let inner = ProxyURIList.decodeBase64(trimmed) else { return nil }
        return configText(inner.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// A Clash / sing-box body as is, or a share-link list converted to
    /// Clash YAML.
    nonisolated private static func configText(_ text: String) -> String? {
        if looksLikeConfig(text) { return text }
        return ProxyURIList.clashYAML(from: text)
    }

    nonisolated private static func looksLikeConfig(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return false }
        if first == "<" {
            let leading = trimmed.prefix(256).lowercased()
            if leading.hasPrefix("<!doctype") || leading.hasPrefix("<html") || leading.hasPrefix("<?xml") {
                return false
            }
        }
        if first == "{" || first == "[" { return true }

        // Clash YAML often starts with mixed-port / dns / comments, so `proxies:`
        // can sit well past a short header window.
        let sample = trimmed.prefix(16_384).lowercased()
        return sample.contains("proxies:")
            || sample.contains("proxy-groups:")
            || sample.contains("proxy-providers:")
            || sample.contains("outbounds:")
            || sample.contains("rules:")
            || sample.contains("rule-providers:")
            || sample.contains("mixed-port:")
            || sample.contains("socks-port:")
    }
}

public enum ProfileStoreError: Error, Sendable, Equatable, LocalizedError {
    case unknownProfile
    case noActiveProfile
    case missingSubscriptionURL
    case unreadableSubscription
    case subscriptionFailed(Int)
    case subscriptionTooLarge
    case invalidSubscription(String)

    public var errorDescription: String? {
        switch self {
        case .unknownProfile: "The profile no longer exists."
        case .noActiveProfile: "No profile is active."
        case .missingSubscriptionURL: "This profile has no subscription URL."
        case .unreadableSubscription: "The download did not contain a readable profile."
        case .subscriptionFailed(let code): "Subscription download failed (HTTP \(code))."
        case .subscriptionTooLarge: "The subscription is larger than 10 MB."
        case .invalidSubscription(let reason): "The subscription could not be parsed: \(reason)"
        }
    }
}

/// Preserves a store file that failed to load before anything overwrites it.
enum StoreFileBackup {
    struct LoadError: Error, LocalizedError {
        var file: String
        var backup: URL?
        var underlying: Error

        var errorDescription: String? {
            let reason = underlying.localizedDescription
            guard let backup else {
                return "\(file) could not be read: \(reason)"
            }
            return "\(file) could not be read (\(reason)). A copy was saved as \(backup.lastPathComponent)."
        }
    }

    /// Copies `url` to `<name>.corrupt-<timestamp>` next to it. Returns nil
    /// when the copy failed.
    static func preserve(_ url: URL, fileManager: FileManager) -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        var backup = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).corrupt-\(stamp)", isDirectory: false)
        var suffix = 1
        while fileManager.fileExists(atPath: backup.path) {
            backup = url.deletingLastPathComponent()
                .appendingPathComponent("\(url.lastPathComponent).corrupt-\(stamp)-\(suffix)", isDirectory: false)
            suffix += 1
        }
        do {
            try fileManager.copyItem(at: url, to: backup)
            return backup
        } catch {
            return nil
        }
    }
}
