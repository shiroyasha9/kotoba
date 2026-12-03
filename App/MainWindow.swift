import AppKit
import KotobaCore
import Observation
import SwiftUI

/// One page of the main window. To add a pane, add its case to `PaneID` (the case order is the sidebar order) with
/// its title, symbol and color, write `extension Pane { static func name(…) -> Self }` in its own file and add
/// it to the list in `MainWindowController`.
struct Pane: Identifiable {
    let id: PaneID
    /// The count on the page's sidebar row (Dictionary's word suggestions), as Mail's unread count; none at 0. Read while
    /// the sidebar draws, so an `@Observable` source redraws the row when it changes.
    var badge: @MainActor () -> Int = { 0 }
    let content: @MainActor () -> AnyView

    var title: String { id.title }
}

/// In sidebar order: the app's own pages first, then the settings, where the pages a new user needs first come first
/// (docs/research/ui-redesign.md, "Page map").
/// A page's name, symbol and tint (its identity and order are `PaneID` in KotobaCore).
extension PaneID {
    var title: String {
        switch self {
        case .home: "Home"
        case .history: "History"
        case .activity: "Activity"
        case .shortcuts: "Shortcuts"
        case .speech: "Speech"
        case .dictionary: "Dictionary"
        case .modes: "Cleanup"
        case .microphones: "Microphone"
        case .general: "General"
        }
    }

    /// The page's symbol, white on the page's tint in its sidebar tile and header card (`SymbolTile`, which draws the
    /// filled form where the symbol has one). A row elsewhere that shows a page's symbol uses the page's tint.
    var systemImage: String {
        switch self {
        case .home: "house"
        case .history: "clock"
        case .activity: "chart.bar"
        case .shortcuts: "keyboard"
        case .speech: "waveform"
        case .dictionary: "character.book.closed"
        // The pill's cleanup wand (`PillView`), so one symbol names one thing.
        case .modes: "wand.and.sparkles"
        case .microphones: "mic"
        case .general: "gearshape"
        }
    }

    var tint: Color {
        switch self {
        case .home: .blue
        case .history: .pink
        case .activity: .indigo
        case .shortcuts: .gray
        case .speech: .teal
        case .dictionary: .orange
        case .modes: .purple
        case .microphones: .red
        case .general: .gray
        }
    }
}

/// The main window: Home, History, Activity and the settings in one sidebar. Built when the owner opens it and
/// released when they close it, with every pane model; while it is closed it costs nothing but SwiftUI's loaded
/// runtime. SwiftUI is used only for on-demand windows (docs/spec.md, Platform and UI).
@MainActor
final class MainWindow: NSObject, NSWindowDelegate, NSMenuItemValidation {
    private static let frameName = "Main"

    /// Runs when the window closes, so the owner of the pane models releases them.
    var onClose: @MainActor () -> Void = {}
    private var window: NSWindow?
    /// The open window's pane; nil while it is closed.
    private var selection: Selection?

    /// The pane the open window shows; nil while it is closed.
    var shownPane: PaneID? { selection?.pane.current }

    private var content: MainContent? { window?.contentViewController as? MainContent }

    /// Shows the window, building it with `panes` when it is not open. `id` picks the pane to show; nil keeps the
    /// pane already shown, or opens at the pane the window showed last (Home the first time).
    func show(_ panes: @autoclosure () -> [Pane], selecting id: Pane.ID? = nil) {
        WindowFront.activate()
        if window != nil, let id {
            selection?.id = id
        }
        let window = window ?? makeWindow(panes: panes(), showing: id)
        self.window = window
        WindowFront.show(window)
    }

    /// Edit > Find… (⌘F): no view in the window answers it, so AppKit sends it to the window's delegate. The cursor
    /// goes into the page's search field.
    @objc func performTextFinderAction(_ sender: Any?) {
        content?.toolbar.focusSearch()
    }

    /// Find is on only in a page with a search field, and off while a sheet is open: AppKit also sends the sheet's
    /// actions to this window when no view in the sheet answers them, and the field is behind the sheet.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem.action == #selector(performTextFinderAction(_:)) else { return true }
        return content?.toolbar.hasSearch == true && window?.attachedSheet == nil
    }

    func windowWillClose(_ notification: Notification) {
        // A window that is still being freed keeps the name, and a new window with the same name would not save its
        // frame.
        window?.setFrameAutosaveName("")
        window = nil
        selection = nil
        onClose()
    }

    // In full screen AppKit draws the title bar's background itself: with a transparent title bar it laid the sidebar's
    // part of it over the top of the sidebar, a band that hid the top of the divider (owner, 2026-12-03). The title bar
    // is transparent only in a window.
    func windowWillEnterFullScreen(_ notification: Notification) {
        window?.titlebarAppearsTransparent = false
    }

    func windowDidFailToEnterFullScreen(_ window: NSWindow) {
        window.titlebarAppearsTransparent = true
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        window?.titlebarAppearsTransparent = true
    }

    private func makeWindow(panes: [Pane], showing id: Pane.ID?) -> NSWindow {
        let selection = Selection(panes: panes, showing: id, last: AppDefaults.lastPane)
        self.selection = selection
        let window = Self.window(panes: panes, selection: selection) { [weak self] pane in
            // The window title follows the pane, as in System Settings (`window(panes:selection:)` names the first);
            // the next window opens at it.
            self?.window?.title = pane.title
            AppDefaults.lastPane = pane
        }
        window.delegate = self
        // The size and place the owner left it at; centred at the default size the first time.
        if !window.setFrameUsingName(Self.frameName) {
            window.setContentSize(PageMetrics.defaultWindowSize)
            window.center()
        }
        window.setFrameAutosaveName(Self.frameName)
        return window
    }

    /// The window, as Notes builds it: AppKit's sidebar split view and toolbar, with the sidebar list and the page as
    /// SwiftUI views (`MainContent`). A SwiftUI `NavigationSplitView` in the window drew the sidebar without the
    /// toolbar's tracking separator: in full screen the toolbar was a band of its own above the sidebar, and the
    /// sidebar's divider began under it (owner, 2026-12-03). The snapshot run draws the same window. Titled with the
    /// page it opens on (owner QA 2, R6: every window after the first opened titled with the app's name).
    static func window(
        panes: [Pane], selection: Selection, identity: AppIdentity = .running,
        scrollIndicators: ScrollIndicatorVisibility = .automatic, onShow: @escaping (PaneID) -> Void = { _ in }
    ) -> NSWindow {
        let content = MainContent(
            panes: panes, selection: selection, identity: identity, scrollIndicators: scrollIndicators, onShow: onShow)
        let window = NSWindow(contentViewController: content)
        window.title = selection.pane.current.title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        content.toolbar.attach(to: window)
        // In a window the page runs up under the toolbar, as in Notes: an opaque title bar drew a band over every page
        // (owner, 2026-12-02). Full screen turns it opaque (`windowWillEnterFullScreen`).
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        // No maximum, as Notes: full screen fills the screen (owner, 2026-12-03). The minimum is the area under the
        // toolbar, so the title bar's height goes on top.
        let titleBar = window.frame.height - window.contentLayoutRect.height
        window.contentMinSize = NSSize(
            width: PageMetrics.minimumWindowSize.width, height: PageMetrics.minimumWindowSize.height + titleBar)
        return window
    }
}

/// The window's content: AppKit's split view, with the sidebar list and the shown page, each a SwiftUI view, and the
/// window's toolbar (`MainToolbar`), kept here because `NSToolbar` holds its delegate weakly.
@MainActor
final class MainContent: NSSplitViewController {
    let toolbar = MainToolbar()

    init(
        panes: [Pane], selection: Selection, identity: AppIdentity, scrollIndicators: ScrollIndicatorVisibility,
        onShow: @escaping (PaneID) -> Void
    ) {
        super.init(nibName: nil, bundle: nil)
        let order = PaneID.allCases
        let panes = panes.sorted { order.firstIndex(of: $0.id) ?? 0 < order.firstIndex(of: $1.id) ?? 0 }
        let sidebar = NSSplitViewItem(
            sidebarWithViewController: Self.host(
                MainSidebar(panes: panes, selection: selection, identity: identity).scrollIndicators(scrollIndicators)))
        sidebar.minimumThickness = PageMetrics.sidebarWidth
        sidebar.maximumThickness = PageMetrics.sidebarWidth
        addSplitViewItem(sidebar)
        // The page's minimum is the window's, not its content's: a page's side margins follow its last width, so its
        // own minimum grew with the window, and the window coming out of full screen was narrower than it, which
        // collapsed the sidebar (owner, 2026-12-03).
        addSplitViewItem(
            NSSplitViewItem(
                viewController: Self.host(
                    MainPage(panes: panes, selection: selection, toolbar: toolbar.page, onShow: onShow)
                        .scrollIndicators(scrollIndicators)
                        .frame(
                            minWidth: PageMetrics.minimumWindowSize.width - PageMetrics.sidebarWidth,
                            maxWidth: .infinity))))
    }

    /// The view's minimum size only: the window takes any size above it. The default also gave the window the
    /// content's ideal and maximum size, and a page with nothing in it shrank the window to its sidebar.
    private static func host(_ view: some View) -> NSViewController {
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = .minSize
        return controller
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("not used")
    }
}

/// The pane the sidebar shows (`PaneSelection`, KotobaCore), for one open window.
@MainActor
@Observable
final class Selection {
    var pane: PaneSelection<PaneID>

    /// Shows `id`, else `last`, else Home; a pane missing from `panes` is skipped.
    init(panes: [Pane], showing id: PaneID?, last: PaneID? = nil) {
        pane = PaneSelection(panes: Set(panes.map(\.id)), showing: id, last: last, home: .home)
    }

    /// The sidebar's selection (the sidebar, a page's link, the menu). Optional only for the sidebar list, which sends
    /// nil on a ⌘-click; the window always shows a pane.
    var id: Pane.ID? {
        get { pane.current }
        set { pane.select(newValue) }
    }
}

/// The sidebar: the app's name, then the pages and the settings.
private struct MainSidebar: View {
    let panes: [Pane]
    @Bindable var selection: Selection
    /// The name and icon at the top of the sidebar.
    let identity: AppIdentity

    var body: some View {
        List(selection: $selection.id) {
            // The app's name at the top of the sidebar on every page (owner, 2026-10-25: the window looked like
            // another System Settings pane). A row that cannot be selected, so it takes the list's own insets and its
            // icon sits in the tiles' column; the traffic lights and the sidebar button keep the title bar above it.
            Label {
                // Bold, as a title: the sidebar list sets its own size on row text, so only the weight is set.
                Text(identity.name)
                    .fontWeight(.bold)
            } icon: {
                SidebarAppIcon(icon: identity.icon)
            }
            .selectionDisabled()
            .accessibilityAddTraits(.isHeader)
            Section {
                rows(panes.filter { !$0.id.isSetting })
            }
            Section("Settings") {
                rows(panes.filter(\.id.isSetting))
            }
        }
        .listStyle(.sidebar)
    }

    private func rows(_ panes: [Pane]) -> some View {
        ForEach(panes) { pane in
            Label {
                Text(pane.title)
            } icon: {
                SidebarTile(systemImage: pane.id.systemImage, tint: pane.id.tint)
            }
            .badge(pane.badge())
        }
    }
}

/// The shown pane, with its controls in the window toolbar.
private struct MainPage: View {
    let panes: [Pane]
    let selection: Selection
    let toolbar: PageToolbar
    /// Gets each pane the window shows.
    let onShow: (PaneID) -> Void

    private var shown: Pane? {
        panes.first { $0.id == selection.pane.current }
    }

    var body: some View {
        ZStack {
            if let pane = shown {
                pane.content()
                    // A new pane each time, so its toolbar controls come and go with it.
                    .id(pane.id)
                    .environment(\.pageToolbar, toolbar)
                    // A pane opens another one (Home's "Show All"); the selection lives in the window.
                    .environment(\.openPane, OpenPaneAction { selection.id = $0 })
            }
        }
        .onChange(of: shown?.id, initial: true) { _, id in
            if let id { onShow(id) }
        }
    }
}

/// The app's icon at the sidebar's tile size.
private struct SidebarAppIcon: View {
    let icon: NSImage
    @Environment(\.sidebarRowSize) private var rowSize

    var body: some View {
        AppIconView(icon: icon, side: PageMetrics.sidebarTileSide(rowSize))
    }
}

/// The name and icon at the top of the sidebar.
struct AppIdentity {
    var name: String
    var icon: NSImage

    /// This install's, as the Dock shows it: "kotoba Dev" and the DEV icon in a development build.
    @MainActor static var running: Self {
        Self(name: Install.displayName, icon: NSApplication.shared.applicationIconImage)
    }

    /// The release's, for the README images: a development build carries the release icon too (`AppIcon`).
    @MainActor static var release: Self {
        guard let icon = NSImage(named: "AppIcon") else { preconditionFailure("The build has no release icon") }
        return Self(name: Install.releaseDisplayName, icon: icon)
    }
}

/// Shows another pane of the main window, from inside a pane.
struct OpenPaneAction {
    let open: @MainActor (PaneID) -> Void

    @MainActor func callAsFunction(_ pane: PaneID) {
        open(pane)
    }
}

extension EnvironmentValues {
    @Entry var openPane = OpenPaneAction { _ in }
}
