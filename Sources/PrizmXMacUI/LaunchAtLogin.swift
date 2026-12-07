import AppKit
import ServiceManagement
import SwiftUI

/// Main-app login item. System Settings → General → Login Items is the source of truth.
enum LaunchAtLogin {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static func setEnabled(_ enabled: Bool) throws {
        let status = SMAppService.mainApp.status
        if enabled {
            switch status {
            case .enabled, .requiresApproval:
                return
            default:
                try SMAppService.mainApp.register()
            }
        } else if status != .notRegistered {
            try SMAppService.mainApp.unregister()
        }
    }
}

public struct LaunchAtLoginToggle: View {
    @State private var status: SMAppService.Status = .notRegistered
    @State private var errorMessage: String?

    public init() {}

    public var body: some View {
        Toggle(isOn: Binding(
            get: { status == .enabled || status == .requiresApproval },
            set: setEnabled
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Open at Login")
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refresh()
        }
    }

    private var subtitle: String {
        if let errorMessage { return errorMessage }
        let appName = Bundle.main.appDisplayName
        if status == .requiresApproval {
            return "Allow \(appName) in System Settings → General → Login Items."
        }
        return "Start \(appName) when you log in."
    }

    private func refresh() {
        status = LaunchAtLogin.status
        if status == .enabled { errorMessage = nil }
    }

    private func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            try LaunchAtLogin.setEnabled(enabled)
        } catch {
            errorMessage = error.localizedDescription
        }
        refresh()
        if enabled, status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
