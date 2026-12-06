import AppKit
import SwiftUI

/// AppKit source list. SwiftUI `List` is rebuilt when NavigationSplitView
/// collapses, and the new NSTableView never sees `didBecomeKey` — so the
/// accent highlight stays gray until the window cycles focus. This outline
/// view owns that refresh.
struct NativeSidebarList: NSViewRepresentable {
    @Binding var selection: SidebarItem
    var showsApps: Bool = true
    var extraSections: [MacHostSidebarSection] = []
    var usesAccentIcons: Bool = false

    func makeCoordinator() -> Coordinator {
        Coordinator(
            selection: $selection,
            showsApps: showsApps,
            extraSections: extraSections,
            usesAccentIcons: usesAccentIcons
        )
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = SidebarOutlineView()
        outline.style = .sourceList
        outline.headerView = nil
        outline.allowsEmptySelection = false
        outline.allowsMultipleSelection = false
        outline.rowSizeStyle = .default
        outline.floatsGroupRows = false
        outline.focusRingType = .none
        outline.backgroundColor = .clear
        // SwiftUI sets the scroll view frame directly on split-view drags;
        // the width mask keeps the column autoresizing chain engaged.
        outline.autoresizingMask = [.width]
        outline.delegate = context.coordinator
        outline.dataSource = context.coordinator

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("label"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.documentView = outline
        scroll.borderType = .noBorder

        context.coordinator.outline = outline
        outline.reloadData()
        outline.expandItem(nil, expandChildren: true)
        context.coordinator.applySelection(selection, force: true)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.selection = $selection
        context.coordinator.applySelection(selection, force: false)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.isActive = false
        let outline = (scroll.documentView as? SidebarOutlineView) ?? coordinator.outline
        outline?.delegate = nil
        outline?.dataSource = nil
        outline?.tearDown()
        coordinator.outline = nil
    }

    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        var selection: Binding<SidebarItem>
        weak var outline: SidebarOutlineView?
        var isActive = true

        let root: [Node]
        let usesAccentIcons: Bool

        init(selection: Binding<SidebarItem>, showsApps: Bool, extraSections: [MacHostSidebarSection], usesAccentIcons: Bool) {
            self.selection = selection
            self.usesAccentIcons = usesAccentIcons
            self.root = Node.makeTree(showsApps: showsApps, extraSections: extraSections)
        }

        func applySelection(_ item: SidebarItem, force: Bool) {
            // No window requirement: selectRowIndexes works off-window, so
            // the initial (or a recreated) list keeps its real selection
            // instead of falling back to the auto-selected first row.
            guard isActive, let outline else { return }
            guard let node = findNode(item) else { return }
            let row = outline.row(forItem: node)
            guard row >= 0 else { return }
            if !force, outline.selectedRow == row { return }
            outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }

        private func findNode(_ item: SidebarItem) -> Node? {
            for node in root {
                if node.item == item { return node }
                if let child = node.children.first(where: { $0.item == item }) {
                    return child
                }
            }
            return nil
        }

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            guard let node = item as? Node else { return root.count }
            return node.children.count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            let children = (item as? Node)?.children ?? root
            return children[index]
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            ((item as? Node)?.children.isEmpty) == false
        }

        func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
            (item as? Node)?.isGroup == true
        }

        func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
            false
        }

        func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
            false
        }

        func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
            guard let node = item as? Node, let item = node.item else { return false }
            return item.isEnabled
        }

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let node = item as? Node else { return nil }
            if node.isGroup {
                let cell = outlineView.makeView(
                    withIdentifier: NSUserInterfaceItemIdentifier("group"),
                    owner: nil
                ) as? NSTableCellView ?? makeGroupCell()
                cell.textField?.stringValue = node.title
                return cell
            }
            let cell = outlineView.makeView(
                withIdentifier: NSUserInterfaceItemIdentifier("item"),
                owner: nil
            ) as? SidebarItemCellView ?? makeItemCell()
            guard let item = node.item else { return cell }
            cell.textField?.stringValue = node.title
            cell.textField?.textColor = item.isEnabled ? .labelColor : .secondaryLabelColor
            cell.imageView?.image = NSImage(
                systemSymbolName: node.systemImage ?? item.systemImage,
                accessibilityDescription: node.title
            )
            cell.usesAccentIcon = usesAccentIcons
            cell.isItemEnabled = item.isEnabled
            cell.updateIconTint()
            return cell
        }

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard isActive, let outline, outline.window != nil, outline.selectedRow >= 0 else { return }
            guard let node = outline.item(atRow: outline.selectedRow) as? Node else { return }
            guard let item = node.item, item.isEnabled else { return }
            if selection.wrappedValue != item {
                selection.wrappedValue = item
            }
        }

        private func makeItemCell() -> SidebarItemCellView {
            let cell = SidebarItemCellView()
            cell.identifier = NSUserInterfaceItemIdentifier("item")
            let image = NSImageView()
            image.translatesAutoresizingMaskIntoConstraints = false
            image.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            let field = NSTextField(labelWithString: "")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.lineBreakMode = .byTruncatingTail
            field.font = .systemFont(ofSize: NSFont.systemFontSize)
            cell.addSubview(image)
            cell.addSubview(field)
            cell.imageView = image
            cell.textField = field
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 18),
                image.heightAnchor.constraint(equalToConstant: 18),
                field.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        private func makeGroupCell() -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = NSUserInterfaceItemIdentifier("group")
            let field = NSTextField(labelWithString: "")
            field.translatesAutoresizingMaskIntoConstraints = false
            field.font = .systemFont(ofSize: 11, weight: .semibold)
            field.textColor = .secondaryLabelColor
            cell.addSubview(field)
            cell.textField = field
            NSLayoutConstraint.activate([
                field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
                field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }
    }

    final class Node: NSObject {
        let title: String
        let systemImage: String?
        let item: SidebarItem?
        let children: [Node]
        var isGroup: Bool { item == nil }

        init(title: String, systemImage: String? = nil, item: SidebarItem?, children: [Node] = []) {
            self.title = title
            self.systemImage = systemImage
            self.item = item
            self.children = children
        }

        static func makeTree(showsApps: Bool, extraSections: [MacHostSidebarSection]) -> [Node] {
            var sources: [Node] = []
            if showsApps {
                sources.append(Node(title: SidebarItem.apps.title, item: .apps))
            } else {
                sources.append(Node(title: SidebarItem.hosts.title, item: .hosts))
            }
            sources.append(Node(title: SidebarItem.lan.title, item: .lan))

            var tree: [Node] = [
                Node(title: SidebarItem.home.title, item: .home),
                Node(title: "SOURCES", item: nil, children: sources),
                Node(title: "ROUTING", item: nil, children: [
                    Node(title: SidebarItem.profiles.title, item: .profiles),
                    Node(title: SidebarItem.policies.title, item: .policies),
                    Node(title: SidebarItem.rules.title, item: .rules)
                ]),
            ]
            for section in extraSections where !section.items.isEmpty {
                tree.append(
                    Node(
                        title: section.title,
                        item: nil,
                        children: section.items.map { entry in
                            Node(title: entry.title, systemImage: entry.systemImage, item: .plugin(entry.id))
                        }
                    )
                )
            }
            tree.append(contentsOf: [
                Node(title: "ADVANCED", item: nil, children: [
                    Node(title: SidebarItem.module.title, item: .module),
                    Node(title: SidebarItem.scripts.title, item: .scripts)
                ]),
                Node(title: "SYSTEM", item: nil, children: [
                    Node(title: SidebarItem.settings.title, item: .settings),
                    Node(title: SidebarItem.events.title, item: .events)
                ])
            ])
            return tree
        }
    }
}

private final class SidebarItemCellView: NSTableCellView {
    var usesAccentIcon = false
    var isItemEnabled = true

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateIconTint() }
    }

    func updateIconTint() {
        guard let imageView else { return }
        if !isItemEnabled {
            imageView.contentTintColor = .tertiaryLabelColor
        } else if usesAccentIcon {
            imageView.contentTintColor = (backgroundStyle == .emphasized) ? .white : .controlAccentColor
        } else {
            imageView.contentTintColor = .secondaryLabelColor
        }
    }
}

final class SidebarOutlineView: NSOutlineView {
    /// Keep the single filling column pinned to the clip width. SwiftUI sets
    /// the scroll view frame directly during a split-view drag, which can
    /// bypass the autoresizing chain that drives column autoresizing.
    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        guard let clipWidth = enclosingScrollView?.contentView.bounds.width,
              clipWidth > 0 else { return }
        if abs(frame.width - clipWidth) > 0.5 {
            setFrameSize(NSSize(width: clipWidth, height: frame.height))
        }
        sizeLastColumnToFit()
    }

    func tearDown() {
        NotificationCenter.default.removeObserver(self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            NotificationCenter.default.removeObserver(self)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(windowKeyChanged),
            name: NSWindow.didBecomeKeyNotification,
            object: window
        )
        center.addObserver(
            self,
            selector: #selector(windowKeyChanged),
            name: NSWindow.didResignKeyNotification,
            object: window
        )
        refreshEmphasis()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func windowKeyChanged() {
        refreshEmphasis()
    }

    func refreshEmphasis() {
        guard window != nil else { return }
        let emphasized = window?.isKeyWindow ?? false
        enumerateAvailableRowViews { rowView, _ in
            if rowView.isEmphasized != emphasized {
                rowView.isEmphasized = emphasized
            }
        }
        needsDisplay = true
    }
}
