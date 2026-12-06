import Foundation
import Testing
import PrizmXConfig
import PrizmXServices

@Suite("ManualNodeStore")
struct ManualNodeStoreTests {

    @Test("Cold-start upsert creates default local profile and attaches node to Proxy group")
    @MainActor
    func coldStartCreatesDefaultProfile() throws {
        let store = ProfileStore(storage: .memory)
        #expect(store.profiles.isEmpty)
        #expect(store.activeProfile == nil)

        let node = OverlayNode(
            name: "Tokyo SS",
            kind: .shadowsocks,
            server: "jp.example.com",
            port: 8388,
            password: "secret",
            cipher: "aes-256-gcm"
        )
        let saved = try store.upsertOverlayNodes([node])
        #expect(saved.count == 1)
        #expect(store.activeProfile?.name == "My Nodes")
        #expect(store.nodeManager?.node(id: "Tokyo SS") != nil)
        let proxyGroup = try #require(store.nodeManager?.group(named: "Proxy"))
        #expect(proxyGroup.nodeIDs.contains("Tokyo SS"))

        // Adding another node with the same name auto-deduplicates instead of clobbering.
        let duplicate = OverlayNode(
            name: "Tokyo SS",
            kind: .trojan,
            server: "jp2.example.com",
            port: 443,
            password: "pwd",
            tls: true
        )
        let second = try store.upsertOverlayNodes([duplicate])
        #expect(second.first?.name == "Tokyo SS 2")
        #expect(store.overlay.nodes.count == 2)

        // Editing an existing node by ID updates in place.
        var edited = try #require(saved.first)
        edited.server = "jp-new.example.com"
        _ = try store.upsertOverlayNodes([edited])
        #expect(store.overlay.nodes.count == 2)
        #expect(store.nodeManager?.node(id: "Tokyo SS")?.protocolConfig.serverEndpoint?.host.description == "jp-new.example.com")

        // Removing the node removes it from overlay and active catalog.
        try store.removeOverlayNode(id: edited.id)
        #expect(store.overlay.nodes.count == 1)
        #expect(store.nodeManager?.node(id: "Tokyo SS") == nil)
    }
}
