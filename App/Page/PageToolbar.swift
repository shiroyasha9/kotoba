import AppKit
import SwiftUI

// A page's controls in the window toolbar, always in view as in Mail, Notes and Passwords (owner QA 1, Q12): its search,
// and its buttons (Dictionary's + and Import). The toolbar is AppKit's, as Notes' (`MainToolbar`): a page declares its
// controls with `pageSearch` and `pageToolbar`, and the window's toolbar shows them after the sidebar's.

extension View {
    /// The page's search field in the window toolbar, at its trailing end. Edit > Find… (⌘F) puts the cursor in it.
    func pageSearch(text: Binding<String>, prompt: String) -> some View {
        modifier(PageSearch(text: text, prompt: prompt))
    }

    /// The page's buttons in the window toolbar, before its search, in order.
    func pageToolbar(_ buttons: [PageToolbar.Button]) -> some View {
        modifier(PageButtons(buttons: buttons))
    }
}

/// The controls the shown page puts in the window toolbar. One per window; the page sets them as it appears and clears
/// them as it goes, and the window's toolbar (`MainToolbar`) shows them on each change.
@MainActor
final class PageToolbar {
    /// A symbol button with its title as the help tag and VoiceOver label, as Notes' toolbar buttons.
    struct Button: Equatable {
        let title: String
        let systemImage: String
        /// The help tag, when the title alone says too little.
        let help: String?
        let isDisabled: Bool
        let action: @MainActor () -> Void

        init(
            _ title: String, systemImage: String, help: String? = nil, isDisabled: Bool = false,
            action: @escaping @MainActor () -> Void
        ) {
            self.title = title
            self.systemImage = systemImage
            self.help = help
            self.isDisabled = isDisabled
            self.action = action
        }

        /// What the toolbar shows; the actions are taken again with a change to it.
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.title == rhs.title && lhs.systemImage == rhs.systemImage && lhs.help == rhs.help
                && lhs.isDisabled == rhs.isDisabled
        }
    }

    struct Search {
        let text: Binding<String>
        let prompt: String
    }

    /// Each page's modifier, so a page that goes after the next one came clears only its own controls.
    final class Owner {}

    private(set) var buttons: [Button] = [] {
        didSet { onChange() }
    }

    private(set) var search: Search? {
        didSet { onChange() }
    }

    private weak var buttonsOwner: Owner?
    private weak var searchOwner: Owner?
    private let onChange: @MainActor () -> Void
    private let onSearchTextChange: @MainActor () -> Void

    /// `onChange` gets a change to the buttons or the search field, `onSearchTextChange` one to the search text alone.
    init(onChange: @escaping @MainActor () -> Void, onSearchTextChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        self.onSearchTextChange = onSearchTextChange
    }

    func show(_ buttons: [Button], by owner: Owner) {
        buttonsOwner = owner
        self.buttons = buttons
    }

    func removeButtons(by owner: Owner) {
        guard buttonsOwner === owner else { return }
        buttonsOwner = nil
        buttons = []
    }

    func show(_ search: Search, by owner: Owner) {
        searchOwner = owner
        self.search = search
    }

    func removeSearch(by owner: Owner) {
        guard searchOwner === owner else { return }
        searchOwner = nil
        search = nil
    }

    /// The search text changed, typed in the field or set by the page (Dictionary clears it for a new word).
    func searchTextChanged() {
        onSearchTextChange()
    }
}

extension EnvironmentValues {
    /// The shown page's controls in the window toolbar; nil outside the main window (a pane's own snapshot).
    @Entry var pageToolbar: PageToolbar?
}

private struct PageSearch: ViewModifier {
    @Binding var text: String
    let prompt: String
    @Environment(\.pageToolbar) private var toolbar
    @State private var owner = PageToolbar.Owner()

    func body(content: Content) -> some View {
        content
            .onAppear { toolbar?.show(PageToolbar.Search(text: $text, prompt: prompt), by: owner) }
            .onDisappear { toolbar?.removeSearch(by: owner) }
            .onChange(of: text) { toolbar?.searchTextChanged() }
    }
}

private struct PageButtons: ViewModifier {
    let buttons: [PageToolbar.Button]
    @Environment(\.pageToolbar) private var toolbar
    @State private var owner = PageToolbar.Owner()

    func body(content: Content) -> some View {
        content
            .onAppear { toolbar?.show(buttons, by: owner) }
            .onDisappear { toolbar?.removeButtons(by: owner) }
            .onChange(of: buttons) { toolbar?.show(buttons, by: owner) }
    }
}

/// The main window's toolbar, as Notes': the sidebar button by the traffic lights, the tracking separator that keeps
/// the sidebar's part of the toolbar over the sidebar (in full screen too), then the shown page's buttons and search.
/// AppKit's toolbar, not SwiftUI's: SwiftUI's replaces the whole window toolbar and has no tracking separator outside
/// a SwiftUI scene, so in full screen the toolbar drew a band of its own over the sidebar (owner, 2026-12-03).
@MainActor
final class MainToolbar: NSObject, NSToolbarDelegate, NSSearchFieldDelegate {
    private let toolbar = NSToolbar(identifier: "Main")
    private(set) lazy var page = PageToolbar(
        onChange: { [weak self] in self?.update() },
        onSearchTextChange: { [weak self] in
            // Only the field: a keystroke changes no button.
            if let item = self?.searchItem { self?.configure(item) }
        })

    private static let fixed: [NSToolbarItem.Identifier] = [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace]
    private static let search = NSToolbarItem.Identifier("search")

    override init() {
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
    }

    /// Puts the toolbar in `window`, unified with its title bar.
    func attach(to window: NSWindow) {
        window.toolbar = toolbar
        window.toolbarStyle = .unified
    }

    /// The page has a search field, so Edit > Find… is on.
    var hasSearch: Bool { page.search != nil }

    func focusSearch() {
        searchItem?.beginSearchInteraction()
    }

    private var searchItem: NSSearchToolbarItem? {
        toolbar.items.lazy.compactMap { $0 as? NSSearchToolbarItem }.first
    }

    private var identifiers: [NSToolbarItem.Identifier] {
        Self.fixed + page.buttons.map { Self.identifier(of: $0) } + (page.search == nil ? [] : [Self.search])
    }

    private static func identifier(of button: PageToolbar.Button) -> NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("button \(button.title)")
    }

    private func button(for identifier: NSToolbarItem.Identifier) -> PageToolbar.Button? {
        page.buttons.first { Self.identifier(of: $0) == identifier }
    }

    private func update() {
        let identifiers = identifiers
        if toolbar.itemIdentifiers != identifiers {
            toolbar.itemIdentifiers = identifiers
        }
        for item in toolbar.items {
            configure(item)
        }
    }

    private func configure(_ item: NSToolbarItem) {
        if let item = item as? NSSearchToolbarItem, let search = page.search {
            item.searchField.placeholderString = search.prompt
            if item.searchField.stringValue != search.text.wrappedValue {
                item.searchField.stringValue = search.text.wrappedValue
            }
        } else if let button = button(for: item.itemIdentifier) {
            item.image = NSImage(systemSymbolName: button.systemImage, accessibilityDescription: button.title)
            item.label = button.title
            item.toolTip = button.help ?? button.title
            item.isEnabled = !button.isDisabled
        }
    }

    @objc private func buttonClicked(_ item: NSToolbarItem) {
        button(for: item.itemIdentifier)?.action()
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField else { return }
        page.search?.text.wrappedValue = field.stringValue
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        identifiers
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        identifiers
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        let item: NSToolbarItem
        if identifier == Self.search {
            let search = NSSearchToolbarItem(itemIdentifier: identifier)
            search.searchField.delegate = self
            item = search
        } else {
            // AppKit makes its own items (the sidebar button, the separator, the space).
            guard button(for: identifier) != nil else { return nil }
            item = NSToolbarItem(itemIdentifier: identifier)
            item.isBordered = true
            item.autovalidates = false
            item.target = self
            item.action = #selector(buttonClicked(_:))
        }
        configure(item)
        return item
    }
}
