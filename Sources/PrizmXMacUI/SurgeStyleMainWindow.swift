import AppKit
import SwiftUI
import PrizmXServices
import PrizmXUIComponents
import PrizmXUIEngine

/// Console: Home + Sources / Routing / Advanced / System, Inspector pops out.
public struct SurgeStyleMainWindow: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.prizmxSurfaceTheme) private var surfaceTheme
    public init() {}
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // Native NavigationSplitView sidebar toolbar: omitting
            // `.toolbar(removing:)` preserves macOS 26 sidebar item retention
            // and lockstep animation during collapse and expand.
            sidebarColumn
                .toolbar {
                    ToolbarItem(placement: .automatic) {
                        InspectorToolbarButton()
                    }
                }
        } detail: {
            detail
                .frame(minWidth: WidgetGrid.minDetailWidth, maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            if appModel.dashboard.lastError != nil {
                ToolbarItem(placement: .confirmationAction) {
                    ErrorToolbarButton()
                }
            }
        }
        .hiddenWindowToolbarBackground(hidesToolbarBackground)
    }

    /// On themed scrollable card panes (Settings and host panes opting into
    /// automatic toolbar backgrounds), let macOS manage the toolbar background
    /// automatically so the frosted scroll-edge effect fades in as content
    /// scrolls beneath the titlebar. Keep `.hidden` on Home, table panes, and
    /// unthemed builds.
    private var hidesToolbarBackground: Bool {
        guard surfaceTheme.windowBackdrop != nil else { return true }
        switch appModel.selectedSidebarItem {
        case .settings:
            return false
        case .plugin(let id):
            return !(appModel.plugins.sidebarItem(for: id)?.usesAutomaticToolbarBackground ?? false)
        default:
            return true
        }
    }

    // MARK: - Sidebar

    @ViewBuilder
    private var sidebarColumn: some View {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "PRIZMX_BARE_SIDEBAR") {
            plainSidebar
        } else {
            fullSidebar
        }
        #else
        fullSidebar
        #endif
    }

    private var fullSidebar: some View {
        @Bindable var appModel = appModel
        return NativeSidebarList(
            selection: $appModel.selectedSidebarItem,
            showsApps: appModel.capabilities.supportsProcessAttribution,
            extraSections: appModel.hostConfiguration.plugins.extraSidebarSections,
            usesAccentIcons: surfaceTheme.usesAccentSidebarIcons
        )
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 360)
    }

    /// Debug bisection (`PRIZMX_BARE_SIDEBAR=1`): no selection.
    private var plainSidebar: some View {
        List {
            Text("Home")
            Text("Policies")
        }
        .consoleSidebarColumn()
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        Group {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "PRIZMX_BARE_DETAIL") {
                Color.clear
            } else {
                detailContent
            }
            #else
            detailContent
            #endif
        }
        .scrollContentBackground(surfaceTheme.usesTransparentTables ? .hidden : .automatic)
        .background {
            if let backdrop = surfaceTheme.windowBackdrop {
                backdrop(appModel.isVPNOn)
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch appModel.selectedSidebarItem {
        case .home:
            HomePane()
        case .apps:
            AppsPane()
        case .hosts:
            HostsPane()
        case .lan:
            LANPane()
        case .policies:
            PoliciesPane()
        case .rules:
            RulesPane()
        case .profiles:
            ProfilesPane()
        case .plugin(let id):
            if let item = appModel.hostConfiguration.plugins.sidebarItem(for: id) {
                item.makeView(appModel)
            } else {
                ConsoleEmptyState(title: id, systemImage: "puzzlepiece.extension", description: "Not configured.")
            }
        case .events:
            EventsPane()
        case .settings:
            SettingsPane()
        case .scripts:
            ScriptsPane()
        case .module:
            ModulesPane()
        }
    }
}

private extension View {
    /// Wide enough for window controls + Inspector + the system sidebar toggle.
    func consoleSidebarColumn() -> some View {
        listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 360)
    }
}

public struct AppCommands: Commands {
    public var appModel: AppModel
    @Environment(\.openWindow) private var openWindow
    public init(appModel: AppModel) { self.appModel = appModel }

    public var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") {
                appModel.presentSettings(using: openWindow)
            }
            .keyboardShortcut(",", modifiers: .command)
        }

        CommandMenu("VPN") {
            Button(appModel.isVPNOn ? "Disconnect" : "Connect") {
                appModel.tunModeEnabled.toggle()
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])

            Button("Select Node…") {
                appModel.presentNodePicker(using: openWindow)
            }
            .keyboardShortcut("k", modifiers: .command)
        }

        CommandGroup(after: .windowList) {
            Button("Main Console") {
                appModel.presentMain(using: openWindow)
            }
            .keyboardShortcut("0", modifiers: .command)

            Button("Inspector") {
                appModel.presentInspector(using: openWindow)
            }
            .keyboardShortcut("i", modifiers: .command)
        }
    }
}

#Preview("Main Window") {
    SurgeStyleMainWindow()
        .environment(AppModel.preview)
        .frame(width: 980, height: 640)
}
