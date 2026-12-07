import AppKit
import SwiftUI
import PrizmXConfig
import PrizmXNodes
import PrizmXServices
import PrizmXUIComponents
import PrizmXUIEngine

/// Policy groups from the active profile, with member nodes on the right.
struct PoliciesPane: View {
    private static let groupColumnRatio: CGFloat = 0.4

    private struct QRCodeTarget: Identifiable {
        let id = UUID()
        let name: String
        let protocolLabel: String
        let uri: String
    }

    @Environment(AppModel.self) private var appModel
    @State private var selectedGroupID: String?
    @State private var selectedNodeID: String?
    @State private var editor: OverlayGroup?
    @State private var nodeEditor: OverlayNode?
    @State private var isImportURIPresented = false
    @State private var qrCodeTarget: QRCodeTarget?

    var body: some View {
        @Bindable var nodeList = appModel.nodeList
        // Touch nodeManager so Observation re-renders when a profile rebuilds it.
        // (`let _ =`, not `_ =`: ViewBuilder treats bare assignments as views.)
        let _ = appModel.dashboard.profiles.nodeManager
        let groups = nodeList.policyGroupSections

        Group {
            if groups.isEmpty {
                VStack(spacing: 16) {
                    ConsoleEmptyState(
                        title: "No Policies",
                        systemImage: SidebarItem.policies.systemImage,
                        description: appModel.dashboard.profiles.lastError
                            ?? "Import a profile, or add a manual node directly."
                    )
                    HStack(spacing: 10) {
                        Button("Add Node…", systemImage: "plus") {
                            beginNewNode()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Import URI / QR…", systemImage: "qrcode") {
                            isImportURIPresented = true
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.bottom, 24)
                }
            } else if let splitLayout = appModel.hostConfiguration.plugins.policiesSplitLayout {
                splitLayout(AnyView(groupList(groups)), AnyView(memberTable(groups)))
            } else {
                GeometryReader { geo in
                    HStack(spacing: 0) {
                        groupList(groups)
                            .frame(width: geo.size.width * Self.groupColumnRatio)
                        Divider()
                        memberTable(groups)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
        .navigationTitle("Policies")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                IconControlGroup {
                    Menu {
                        Button("Add Node…", systemImage: "server.rack") {
                            beginNewNode()
                        }
                        Button("Import URI / QR Image…", systemImage: "qrcode.viewfinder") {
                            isImportURIPresented = true
                        }
                        Divider()
                        Button("Add Group…", systemImage: "folder.badge.plus") {
                            editor = OverlayGroup(name: "Local", members: ["DIRECT"])
                        }
                        .disabled(appModel.dashboard.profiles.activeProfile == nil)
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                    .menuIndicator(.hidden)
                    .help("Add a node or policy group.")
                    Button("Delete", systemImage: "minus") {
                        deleteSelectedOverlayGroup()
                    }
                    .disabled(selectedOverlayGroup == nil)
                    .help(isProfileGroup(selectedGroupID) ? "Revert to profile" : "Delete")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Ping All", systemImage: "gauge.with.dots.needle.67percent") {
                    guard !nodeList.isPinging else { return }
                    Task { await nodeList.pingAllNodes() }
                }
                .labelStyle(.iconOnly)
                .symbolRenderingMode(.hierarchical)
                .symbolEffect(
                    .variableColor.iterative.dimInactiveLayers,
                    options: .repeating.speed(0.8),
                    isActive: nodeList.isPinging
                )
                .help(nodeList.isPinging ? "Testing delay…" : "Concurrent delay test")
                .allowsHitTesting(!nodeList.isPinging)
            }
            if #available(macOS 26.0, *) {
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItem(placement: .primaryAction) {
                ToolbarSearchField(text: $nodeList.searchText, prompt: "Filter nodes")
            }
        }
        .sheet(item: $editor) { group in
            OverlayGroupEditor(
                title: editorTitle(for: group),
                memberChoices: memberChoices(including: group.members),
                nameLocked: isProfileGroup(group.name),
                initial: group
            ) { saved in
                upsertLocal(saved)
            }
        }
        .sheet(item: $nodeEditor) { node in
            OverlayNodeEditor(
                title: overlay.nodes.contains(where: { $0.id == node.id }) ? "Edit Node" : "Add Node",
                availableGroups: availableGroupNames,
                initial: node
            ) { saved in
                _ = try appModel.upsertOverlayNodes([saved])
                if selectedGroupID == nil {
                    selectedGroupID = appModel.nodeList.policyGroupSections.first?.id
                }
            }
        }
        .sheet(isPresented: $isImportURIPresented) {
            NodeURIImportSheet(
                availableGroups: availableGroupNames,
                defaultGroups: defaultAttachGroups,
                onImportNodes: { nodes in
                    _ = try appModel.upsertOverlayNodes(nodes)
                    if selectedGroupID == nil {
                        selectedGroupID = appModel.nodeList.policyGroupSections.first?.id
                    }
                },
                onDetectedSubscriptionURL: { url in
                    Task {
                        do {
                            _ = try await appModel.dashboard.profiles.installSubscription(from: url)
                            appModel.didChangeActiveProfile()
                        } catch {
                            appModel.dashboard.profiles.recordError(error)
                        }
                    }
                }
            )
        }
        .sheet(item: $qrCodeTarget) { target in
            NodeQRCodeSheet(
                name: target.name,
                protocolLabel: target.protocolLabel,
                uri: target.uri
            )
        }
        .onAppear {
            nodeList.grouping = .policy
            if selectedGroupID == nil {
                selectedGroupID = groups.first?.id
            }
        }
        .onChange(of: appModel.dashboard.profiles.activeProfileID) { _, _ in
            selectedGroupID = appModel.nodeList.policyGroupSections.first?.id
        }
    }

    private func groupList(_ groups: [PolicyGroupSection]) -> some View {
        Table(groups, selection: $selectedGroupID) {
            TableColumn("Group") { (group: PolicyGroupSection) in
                HStack(alignment: .center, spacing: 8) {
                    PolicyGroupIcon(
                        url: appModel.dashboard.profiles.nodeManager?.group(named: group.id)?.iconURL
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(group.title)
                            if isOverlayOnly(group.id) {
                                Text("Local")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(groupSubtitle(group))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .prizmxTableStyle()
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first {
                Button("Edit…") { beginEdit(id) }
                if let overlayGroup = overlay.groups.first(where: { $0.name == id }) {
                    Button(isProfileGroup(id) ? "Revert to Profile" : "Delete", role: .destructive) {
                        deleteLocal(overlayGroup.id)
                    }
                }
            }
        } primaryAction: { ids in
            if let id = ids.first { beginEdit(id) }
        }
    }

    private func memberTable(_ groups: [PolicyGroupSection]) -> some View {
        let members = filteredMembers(groups.first { $0.id == selectedGroupID }?.members ?? [])
        return Table(members, selection: $selectedNodeID) {
            TableColumn("Member") { (member: PolicyMember) in
                HStack {
                    if member.id == selectedID(in: selectedGroupID) {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                            .frame(width: 14, height: 14)
                    } else {
                        Color.clear.frame(width: 14, height: 14)
                    }
                    Text(member.name)
                    if isOverlayNode(member.id) {
                        Text("Local")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            TableColumn("Type") { member in
                Text(member.kindLabel)
                    .foregroundStyle(member.isUnsupported ? Color.orange : Color.primary)
            }
            .width(110)
            TableColumn("Latency") { member in
                if let node = member.node, appModel.nodeList.hasPingResult(for: node) {
                    let ms = appModel.nodeList.latency(for: node)
                    Text(LatencyFormat.label(ms))
                        .foregroundStyle(LatencyFormat.color(ms))
                        .monospacedDigit()
                } else if member.node != nil, appModel.nodeList.isPinging {
                    ProgressView().controlSize(.small)
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .width(90)
        }
        .prizmxTableStyle()
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first, let member = members.first(where: { $0.id == id }) {
                Button("Select") { selectMember(member) }
                    .disabled(member.isUnsupported)
                if let node = member.node {
                    Button("Ping") { Task { await appModel.nodeList.ping(node) } }
                    if let uri = node.shareURI {
                        Divider()
                        Button("Copy Share URI") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(uri, forType: .string)
                        }
                        Button("Show QR Code…") {
                            qrCodeTarget = QRCodeTarget(
                                name: node.name,
                                protocolLabel: node.protocolConfig.displayName,
                                uri: uri
                            )
                        }
                    }
                    Divider()
                    if let local = overlay.nodes.first(where: { $0.name == node.id }) {
                        Button("Edit Node…") {
                            nodeEditor = local
                        }
                        Button("Delete Node", role: .destructive) {
                            appModel.removeOverlayNode(id: local.id)
                        }
                    } else if let duplicate = OverlayNode(from: node, groupNames: defaultAttachGroups) {
                        Button("Duplicate as Local Node…") {
                            var copy = duplicate
                            copy.name = "\(node.name) Copy"
                            nodeEditor = copy
                        }
                    }
                }
            }
        } primaryAction: { ids in
            if let id = ids.first,
               let member = members.first(where: { $0.id == id }),
               !member.isUnsupported {
                selectMember(member)
            }
        }
        .overlay {
            if members.isEmpty {
                ContentUnavailableView {
                    Label("No Members", systemImage: "point.3.connected.trianglepath.dotted")
                } description: {
                    Text(
                        appModel.nodeList.searchText.isEmpty
                            ? "Select a policy group."
                            : "No members match this filter."
                    )
                }
            }
        }
    }

    private func filteredMembers(_ members: [PolicyMember]) -> [PolicyMember] {
        let query = appModel.nodeList.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return members }
        return members.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query)
        }
    }

    private func selectedID(in groupID: String?) -> String? {
        guard let groupID else { return nil }
        return appModel.nodeList.selectedMemberID(inGroup: groupID)
    }

    private func selectMember(_ member: PolicyMember) {
        guard !member.isUnsupported, let groupID = selectedGroupID else { return }
        appModel.selectPolicyMember(member.id, inGroup: groupID)
    }

    private var overlay: ProfileOverlay { appModel.dashboard.profiles.overlay }

    private var availableGroupNames: [String] {
        let names = appModel.nodeList.policyGroupSections.map(\.id)
        return names.isEmpty ? ["Proxy"] : names
    }

    private var defaultAttachGroups: [String] {
        if let selectedGroupID { return [selectedGroupID] }
        return appModel.dashboard.profiles.defaultTargetGroupNames
    }

    private func isOverlayNode(_ nodeID: String) -> Bool {
        overlay.nodes.contains { $0.name == nodeID }
    }

    private func beginNewNode() {
        nodeEditor = OverlayNode(groupNames: defaultAttachGroups)
    }

    private var selectedOverlayGroup: OverlayGroup? {
        overlay.groups.first { $0.name == selectedGroupID }
    }

    private func isOverlayOnly(_ name: String) -> Bool {
        overlay.groups.contains { $0.name == name } && !isProfileGroup(name)
    }

    private func isProfileGroup(_ name: String?) -> Bool {
        guard let name else { return false }
        return appModel.dashboard.profiles.profileGroupNames.contains(name)
    }

    private func editorTitle(for group: OverlayGroup) -> String {
        if overlay.groups.contains(where: { $0.id == group.id }) || isProfileGroup(group.name) {
            return "Edit Group"
        }
        return "Add Group"
    }

    private func beginEdit(_ id: String) {
        if let local = overlay.groups.first(where: { $0.name == id }) {
            editor = local
        } else if let policy = appModel.dashboard.profiles.nodeManager?.group(named: id) {
            editor = OverlayGroup(from: policy)
        }
    }

    private func memberChoices(including extra: [String] = []) -> [String] {
        var names = ["DIRECT", "REJECT"]
        if let manager = appModel.dashboard.profiles.nodeManager {
            names.append(contentsOf: manager.nodesByID.keys.sorted())
            names.append(
                contentsOf: manager.groupsByName.keys.sorted().filter { name in
                    !(manager.group(named: name)?.nodeIDs == [name])
                }
            )
        }
        names.append(contentsOf: extra)
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    private func upsertLocal(_ group: OverlayGroup) {
        var next = overlay
        if let index = next.groups.firstIndex(where: { $0.id == group.id })
            ?? next.groups.firstIndex(where: { $0.name == group.name }) {
            var saved = group
            saved.id = next.groups[index].id
            next.groups[index] = saved
        } else {
            next.groups.append(group)
        }
        appModel.saveOverlay(next)
        selectedGroupID = group.name
    }

    private func deleteSelectedOverlayGroup() {
        guard let id = selectedOverlayGroup?.id else { return }
        deleteLocal(id)
    }

    private func deleteLocal(_ id: UUID) {
        let name = overlay.groups.first { $0.id == id }?.name
        var next = overlay
        next.groups.removeAll { $0.id == id }
        appModel.saveOverlay(next)
        selectedGroupID = name.flatMap { isProfileGroup($0) ? $0 : nil }
    }

    private func groupSubtitle(_ group: PolicyGroupSection) -> String {
        let count = "\(group.members.count) members"
        if let mode = appModel.dashboard.profiles.nodeManager?.group(named: group.id)?.mode {
            return "\(mode.clashType) · \(count)"
        }
        return count
    }
}

#Preview("Policies") {
    PoliciesPane()
        .environment(AppModel.preview)
        .frame(width: 720, height: 480)
}
