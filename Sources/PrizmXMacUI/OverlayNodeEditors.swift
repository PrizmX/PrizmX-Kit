import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PrizmXConfig
import PrizmXNodes
import PrizmXProtocols
import PrizmXUIComponents

// MARK: - Manual Node Editor

struct OverlayNodeEditor: View {
    @Environment(\.dismiss) private var dismiss

    var title: String
    var availableGroups: [String]
    var initial: OverlayNode
    var onSave: (OverlayNode) throws -> Void

    @State private var draft: OverlayNode
    @State private var portText: String
    @State private var alpnText: String
    @State private var selectedGroups: Set<String>
    @State private var showAdvanced = false
    @State private var errorMessage: String?

    init(
        title: String,
        availableGroups: [String],
        initial: OverlayNode,
        onSave: @escaping (OverlayNode) throws -> Void
    ) {
        self.title = title
        self.availableGroups = availableGroups
        self.initial = initial
        self.onSave = onSave
        _draft = State(initialValue: initial)
        _portText = State(initialValue: String(initial.port))
        _alpnText = State(initialValue: initial.alpn.joined(separator: ", "))
        _selectedGroups = State(initialValue: Set(initial.groupNames))
    }

    var body: some View {
        VStack(spacing: 0) {
            PrizmXSheetHeader(title, systemImage: "server.rack") {
                Button("Fill from Clipboard", systemImage: "doc.on.clipboard") {
                    fillFromClipboard()
                }
                .controlSize(.small)
                .help("Parse a proxy share link from the clipboard into this form")
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
            }

            Form {
                generalSection
                protocolCredentialsSection
                advancedSection
                if !groupOptions.isEmpty {
                    groupsSection
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            SheetActionBar(
                doneTitle: "Save",
                doneEnabled: canSave,
                onDone: save
            ) {
                Button("Cancel", action: dismiss.callAsFunction)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .frame(minWidth: 480, minHeight: 460)
        .prizmxSheetSurface()
        .onChange(of: draft.kind) { oldKind, newKind in
            if draft.port == oldKind.defaultPort {
                draft.port = newKind.defaultPort
                portText = String(newKind.defaultPort)
            }
            if draft.cipher.isEmpty || draft.cipher == OverlayNode.defaultCipher(for: oldKind) {
                draft.cipher = OverlayNode.defaultCipher(for: newKind)
            }
            if newKind == .trojan || newKind == .anytls {
                draft.tls = true
            }
        }
    }

    private var generalSection: some View {
        Section("General") {
            Picker("Protocol", selection: $draft.kind) {
                ForEach(OverlayNode.Kind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            TextField("Name", text: $draft.name, prompt: Text(verbatim: "e.g. Tokyo VLESS"))
            TextField("Server", text: $draft.server, prompt: Text(verbatim: "example.com or 1.2.3.4"))
            TextField("Port", text: $portText, prompt: Text(verbatim: "\(draft.kind.defaultPort)"))
        }
    }

    @ViewBuilder
    private var protocolCredentialsSection: some View {
        Section("Authentication") {
            switch draft.kind {
            case .shadowsocks:
                Picker("Cipher", selection: $draft.cipher) {
                    ForEach(ShadowsocksCipher.allCases, id: \.rawValue) { cipher in
                        Text(cipher.rawValue).tag(cipher.rawValue)
                    }
                }
                SecureField("Password", text: $draft.password)

            case .vless:
                TextField("UUID", text: $draft.uuid, prompt: Text(verbatim: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"))
                TextField("Flow", text: $draft.flow, prompt: Text(verbatim: "xtls-rprx-vision (optional)"))

            case .trojan:
                SecureField("Password", text: $draft.password)

            case .vmess:
                TextField("UUID", text: $draft.uuid, prompt: Text(verbatim: "xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"))
                Picker("Security", selection: $draft.cipher) {
                    ForEach(VMessSecurity.allCases, id: \.rawValue) { sec in
                        Text(sec.rawValue).tag(sec.rawValue)
                    }
                }

            case .anytls:
                SecureField("Password", text: $draft.password)

            case .http, .socks5:
                TextField("Username", text: $draft.username, prompt: Text("Optional"))
                SecureField("Password", text: $draft.password)
                if draft.kind == .socks5 {
                    Toggle("Enable UDP Relay", isOn: $draft.udp)
                }

            case .shadowsocksR:
                Picker("Cipher", selection: $draft.cipher) {
                    ForEach(SSRCipher.allCases, id: \.rawValue) { cipher in
                        Text(cipher.rawValue).tag(cipher.rawValue)
                    }
                }
                SecureField("Password", text: $draft.password)
                Picker("Protocol", selection: $draft.ssrProtocol) {
                    ForEach(SSRProtocolKind.allCases, id: \.rawValue) { proto in
                        Text(proto.rawValue).tag(proto.rawValue)
                    }
                }
                TextField("Protocol Param", text: $draft.ssrProtocolParam, prompt: Text("Optional"))
                Picker("Obfs", selection: $draft.ssrObfs) {
                    ForEach(SSRObfsKind.allCases, id: \.rawValue) { obfs in
                        Text(obfs.rawValue).tag(obfs.rawValue)
                    }
                }
                TextField("Obfs Param", text: $draft.ssrObfsParam, prompt: Text("Optional"))
            }
        }
    }

    @ViewBuilder
    private var advancedSection: some View {
        switch draft.kind {
        case .shadowsocks:
            Section {
                DisclosureGroup("Plugin & Advanced", isExpanded: $showAdvanced) {
                    Picker("Plugin", selection: $draft.ssPlugin) {
                        ForEach(OverlayNode.ShadowsocksPluginKind.allCases) { plugin in
                            Text(plugin.displayName).tag(plugin)
                        }
                    }
                    if draft.ssPlugin != .none {
                        TextField("Plugin Host", text: $draft.ssPluginHost, prompt: Text(verbatim: "bing.com"))
                    }
                    if draft.ssPlugin == .obfsHTTP || draft.ssPlugin == .v2rayWS {
                        TextField("Plugin Path", text: $draft.ssPluginPath, prompt: Text(verbatim: "/"))
                    }
                    if draft.ssPlugin == .v2rayWS {
                        Toggle("TLS", isOn: $draft.ssPluginTLS)
                        Toggle("Mux", isOn: $draft.ssPluginMux)
                        if draft.ssPluginTLS {
                            Toggle("Skip Cert Verify", isOn: $draft.skipCertVerify)
                        }
                    }
                }
            }

        case .vless, .trojan, .vmess:
            Section {
                DisclosureGroup("Transport & TLS", isExpanded: $showAdvanced) {
                    Picker("Transport", selection: $draft.transport) {
                        ForEach(OverlayNode.TransportKind.allCases) { transport in
                            Text(transport.displayName).tag(transport)
                        }
                    }
                    if draft.transport == .ws || draft.transport == .httpUpgrade {
                        TextField("Path", text: $draft.wsPath, prompt: Text(verbatim: "/"))
                        TextField("Host Header", text: $draft.wsHost, prompt: Text("Optional"))
                    } else if draft.transport == .grpc {
                        TextField("Service Name", text: $draft.grpcServiceName, prompt: Text(verbatim: "grpc-service"))
                    }

                    if draft.kind == .vless {
                        Toggle("TLS", isOn: $draft.tls)
                        Toggle("REALITY", isOn: $draft.realityEnabled)
                    } else if draft.kind == .vmess {
                        Toggle("TLS", isOn: $draft.tls)
                    }

                    if draft.kind == .trojan || draft.tls || draft.realityEnabled {
                        TextField("SNI / Server Name", text: $draft.sni, prompt: Text("Optional"))
                        if !draft.realityEnabled {
                            Toggle("Skip Cert Verify", isOn: $draft.skipCertVerify)
                        }
                        if draft.kind == .vless || draft.kind == .vmess {
                            TextField("ALPN", text: $alpnText, prompt: Text(verbatim: "h2, http/1.1"))
                        }
                    }

                    if draft.kind == .vless && draft.realityEnabled {
                        TextField("Public Key", text: $draft.realityPublicKey, prompt: Text("Base64 / Hex X25519 key"))
                        TextField("Short ID", text: $draft.realityShortID, prompt: Text("Hex (optional)"))
                        TextField("Spider X", text: $draft.realitySpiderX, prompt: Text(verbatim: "/ (optional)"))
                    }
                }
            }

        case .anytls:
            Section {
                DisclosureGroup("TLS Settings", isExpanded: $showAdvanced) {
                    TextField("SNI", text: $draft.sni, prompt: Text("Defaults to server"))
                    Toggle("Skip Cert Verify", isOn: $draft.skipCertVerify)
                }
            }

        case .http, .socks5:
            Section {
                DisclosureGroup("TLS Settings", isExpanded: $showAdvanced) {
                    Toggle("TLS (HTTPS / SOCKS5-TLS)", isOn: $draft.tls)
                    if draft.tls {
                        TextField("SNI", text: $draft.sni, prompt: Text("Optional"))
                        Toggle("Skip Cert Verify", isOn: $draft.skipCertVerify)
                    }
                }
            }

        case .shadowsocksR:
            EmptyView()
        }
    }

    private var groupsSection: some View {
        Section("Attach to Policy Groups") {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(groupOptions, id: \.self) { group in
                        Toggle(group, isOn: Binding(
                            get: { selectedGroups.contains(group) },
                            set: { enabled in
                                if enabled { selectedGroups.insert(group) }
                                else { selectedGroups.remove(group) }
                            }
                        ))
                        .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 110)
        }
    }

    private var groupOptions: [String] {
        var names = availableGroups
        for existing in selectedGroups where !names.contains(existing) {
            names.append(existing)
        }
        return names
    }

    private var canSave: Bool {
        let host = draft.server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, let p = Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)), (1...65535).contains(p) else {
            return false
        }
        switch draft.kind {
        case .vless, .vmess:
            return !draft.uuid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .shadowsocks, .trojan, .anytls, .shadowsocksR:
            return !draft.password.isEmpty
        case .http, .socks5:
            return true
        }
    }

    private func fillFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            errorMessage = "Clipboard does not contain text."
            return
        }
        let batch = OverlayNode.parseURIList(text)
        if let first = batch.nodes.first {
            let keptID = draft.id
            let keptGroups = selectedGroups
            draft = first
            draft.id = keptID
            draft.groupNames = Array(keptGroups)
            portText = String(first.port)
            alpnText = first.alpn.joined(separator: ", ")
            showAdvanced = first.tls || first.realityEnabled || first.transport != .tcp || first.ssPlugin != .none
            errorMessage = nil
        } else if let proto = batch.unsupportedProtocols.first {
            errorMessage = "Unsupported protocol: \(proto)."
        } else if batch.subscriptionURL != nil {
            errorMessage = "Clipboard contains a subscription URL. Use Profiles -> From URL instead."
        } else {
            errorMessage = "Clipboard text is not a recognized proxy URI."
        }
    }

    private func save() {
        var next = draft
        next.port = Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? draft.kind.defaultPort
        next.alpn = alpnText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        next.groupNames = groupOptions.filter { selectedGroups.contains($0) }
        do {
            _ = try next.compile()
            try onSave(next)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - URI / QR Image Import Sheet

struct NodeURIImportSheet: View {
    @Environment(\.dismiss) private var dismiss

    var availableGroups: [String]
    var defaultGroups: [String]
    var onImportNodes: ([OverlayNode]) throws -> Void
    var onDetectedSubscriptionURL: ((URL) -> Void)?

    @State private var rawText = ""
    @State private var selectedGroups: Set<String>
    @State private var statusError: String?
    @State private var isDropTargeted = false

    init(
        availableGroups: [String],
        defaultGroups: [String],
        onImportNodes: @escaping ([OverlayNode]) throws -> Void,
        onDetectedSubscriptionURL: ((URL) -> Void)? = nil
    ) {
        self.availableGroups = availableGroups
        self.defaultGroups = defaultGroups
        self.onImportNodes = onImportNodes
        self.onDetectedSubscriptionURL = onDetectedSubscriptionURL
        _selectedGroups = State(initialValue: Set(defaultGroups))
    }

    private var parsed: OverlayNodeBatchParseResult {
        OverlayNode.parseURIList(rawText)
    }

    var body: some View {
        VStack(spacing: 0) {
            PrizmXSheetHeader(
                "Import Nodes from URI or QR",
                subtitle: "Paste share links (ss://, vless://, vmess://, trojan://, anytls://, socks5://, http://, ssr://) or drop a QR image below.",
                systemImage: "qrcode.viewfinder"
            ) {
                HStack(spacing: 6) {
                    Button("QR Image…", systemImage: "qrcode.viewfinder") {
                        pickQRImage()
                    }
                    .controlSize(.small)
                    Button("Paste", systemImage: "doc.on.clipboard") {
                        pasteClipboard()
                    }
                    .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                PrizmXSheetInsetCard(cornerRadius: 10) {
                    TextEditor(text: $rawText)
                        .font(.system(.body, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 140)
                        .padding(8)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(isDropTargeted ? Color.accentColor : Color.clear, lineWidth: 2)
                )
                .onDrop(of: [.image, .fileURL], isTargeted: $isDropTargeted) { providers in
                    handleImageDrop(providers)
                }

                previewStatus

                if !availableGroups.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Attach to Policy Groups")
                            .font(.subheadline.weight(.medium))
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(availableGroups, id: \.self) { group in
                                    Toggle(group, isOn: Binding(
                                        get: { selectedGroups.contains(group) },
                                        set: { on in
                                            if on { selectedGroups.insert(group) }
                                            else { selectedGroups.remove(group) }
                                        }
                                    ))
                                    .toggleStyle(.checkbox)
                                }
                            }
                        }
                    }
                }
            }
            .padding(20)

            SheetActionBar(
                doneTitle: parsed.nodes.count > 1 ? "Import \(parsed.nodes.count) Nodes" : "Import Node",
                doneEnabled: !parsed.nodes.isEmpty,
                onDone: commitImport
            ) {
                Button("Cancel", action: dismiss.callAsFunction)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .frame(minWidth: 540, minHeight: 440)
        .prizmxSheetSurface()
    }

    @ViewBuilder
    private var previewStatus: some View {
        if let statusError {
            Text(statusError)
                .font(.caption)
                .foregroundStyle(.red)
        }

        if let subURL = parsed.subscriptionURL, parsed.nodes.isEmpty {
            HStack {
                Label("Detected a subscription URL: \(subURL.host ?? subURL.absoluteString)", systemImage: "link.badge.plus")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Spacer()
                if let onDetectedSubscriptionURL {
                    Button("Install Subscription") {
                        dismiss()
                        onDetectedSubscriptionURL(subURL)
                    }
                    .controlSize(.small)
                }
            }
        }

        if !parsed.unsupportedProtocols.isEmpty {
            Label(
                "Unsupported protocols skipped: \(parsed.unsupportedProtocols.joined(separator: ", "))",
                systemImage: "exclamationmark.triangle"
            )
            .font(.caption)
            .foregroundStyle(.orange)
        }

        if !parsed.nodes.isEmpty {
            PrizmXSheetInsetCard(cornerRadius: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recognized \(parsed.nodes.count) node\(parsed.nodes.count == 1 ? "" : "s"):")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(parsed.nodes) { node in
                                HStack(spacing: 8) {
                                    Text(node.kind.shortLabel)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                    Text(node.name)
                                        .font(.caption)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(node.server):\(node.port)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 90)
                }
                .padding(10)
            }
        }
    }

    private func pasteClipboard() {
        statusError = nil
        let pb = NSPasteboard.general
        if let str = pb.string(forType: .string), !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawText = rawText.isEmpty ? str : "\(rawText)\n\(str)"
            return
        }
        if let image = NSImage(pasteboard: pb),
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        {
            let payloads = QRCodeCodec.decodePayloads(from: cgImage)
            if payloads.isEmpty {
                statusError = "No QR code found in the clipboard image."
            } else {
                appendPayloads(payloads)
            }
            return
        }
        statusError = "Clipboard has no text or QR code image."
    }

    private func pickQRImage() {
        statusError = nil
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var decoded: [String] = []
        for url in panel.urls {
            if let data = try? Data(contentsOf: url) {
                decoded.append(contentsOf: QRCodeCodec.decodePayloads(from: data))
            }
        }
        if decoded.isEmpty {
            statusError = "No QR code found in the selected image."
        } else {
            appendPayloads(decoded)
        }
    }

    private func handleImageDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil),
                          let fileData = try? Data(contentsOf: url)
                    else { return }
                    let payloads = QRCodeCodec.decodePayloads(from: fileData)
                    Task { @MainActor in
                        if payloads.isEmpty {
                            statusError = "No QR code found in dropped file."
                        } else {
                            appendPayloads(payloads)
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                handled = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    let payloads = QRCodeCodec.decodePayloads(from: data)
                    Task { @MainActor in
                        if payloads.isEmpty {
                            statusError = "No QR code found in dropped image."
                        } else {
                            appendPayloads(payloads)
                        }
                    }
                }
            }
        }
        return handled
    }

    private func appendPayloads(_ payloads: [String]) {
        statusError = nil
        let joined = payloads.joined(separator: "\n")
        rawText = rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? joined
            : "\(rawText)\n\(joined)"
    }

    private func commitImport() {
        let targetGroups = availableGroups.filter { selectedGroups.contains($0) }
        let nodes = parsed.nodes.map { node -> OverlayNode in
            var copy = node
            copy.groupNames = targetGroups
            return copy
        }
        do {
            try onImportNodes(nodes)
            dismiss()
        } catch {
            statusError = error.localizedDescription
        }
    }
}

// MARK: - QR Code Share Sheet

struct NodeQRCodeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let name: String
    let protocolLabel: String
    let uri: String
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            PrizmXSheetHeader(name, subtitle: protocolLabel, systemImage: "qrcode")

            VStack(spacing: 14) {
                PrizmXSheetInsetCard(cornerRadius: 14) {
                    QRCodeImageView(payload: uri, size: 220)
                        .padding(12)
                }

                Text(uri)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(20)

            SheetActionBar(
                doneTitle: "Done",
                doneEnabled: true,
                onDone: dismiss.callAsFunction
            ) {
                Button(copied ? "Copied!" : "Copy URI", systemImage: copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(uri, forType: .string)
                    copied = true
                }
            }
        }
        .frame(width: 360)
        .prizmxSheetSurface()
        .fittedSheetPresentation()
    }
}
