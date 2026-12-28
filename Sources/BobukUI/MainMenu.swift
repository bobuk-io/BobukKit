import AppKit
import BobukCore

/// The menu bar of an app. The standard items (About, Settings, Services, Hide, Quit, Undo…Select All,
/// Minimize) come translated from the kit; the app adds its own.
///
///     let menu = MainMenu(app: "Ahti", target: self, settings: #selector(showSettings))
///     menu.file { $0.item(L("Move to Trash"), #selector(sweep), "\u{8}") }
///     menu.edit()
///     menu.window { $0.item(L("Map"), #selector(showMap), "1") }
///     menu.install()
///
/// Menus stand in the order of the calls. The app menu is always the first.
@MainActor public final class MainMenu {
    public let bar = NSMenu()
    private weak var target: AnyObject?
    private var services: NSMenu?
    private var windows: NSMenu?

    /// `target` gets the actions of `Items.item`. Without `settings` there is no Settings item.
    public init(app name: String, target: AnyObject?, settings: Selector? = nil, more: (Items) -> Void = { _ in }) {
        self.target = target
        menu(name) { items in
            items.pass(L("About \(name)"), #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
            items.line()
            if let settings { items.item(L("Settings…"), settings, ",") }
            more(items)
            items.line()
            let services = NSMenu(title: L("Services"))
            items.menu.addItem(withTitle: services.title, action: nil, keyEquivalent: "").submenu = services
            self.services = services
            items.line()
            items.pass(L("Hide \(name)"), #selector(NSApplication.hide(_:)), "h")
            items.pass(L("Hide Others"), #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
            items.pass(L("Show All"), #selector(NSApplication.unhideAllApplications(_:)))
            items.line()
            items.pass(L("Quit \(name)"), #selector(NSApplication.terminate(_:)), "q")
        }
    }

    /// Any other menu, with a title the app has translated.
    @discardableResult public func menu(_ title: String, _ fill: (Items) -> Void) -> NSMenu {
        let menu = NSMenu(title: title)
        fill(Items(menu: menu, target: target))
        if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
        bar.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
        return menu
    }

    @discardableResult public func file(_ fill: (Items) -> Void) -> NSMenu { menu(L("File"), fill) }
    @discardableResult public func view(_ fill: (Items) -> Void) -> NSMenu { menu(L("View"), fill) }

    /// Undo and Redo, then the clipboard.
    @discardableResult public func edit(more: (Items) -> Void = { _ in }) -> NSMenu {
        edit(undo: { items in
            items.pass(L("Undo"), Selector(("undo:")), "z")
            items.pass(L("Redo"), Selector(("redo:")), "z", [.command, .shift])
        }, more: more)
    }

    /// For an app with an undo of its own: `undo` takes the place of both standard items.
    @discardableResult public func edit(undo: (Items) -> Void, more: (Items) -> Void = { _ in }) -> NSMenu {
        menu(L("Edit")) { items in
            undo(items)
            items.line()
            items.pass(L("Cut"), #selector(NSText.cut(_:)), "x")
            items.pass(L("Copy"), #selector(NSText.copy(_:)), "c")
            items.pass(L("Paste"), #selector(NSText.paste(_:)), "v")
            items.pass(L("Paste and Match Style"), #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift])
            items.pass(L("Delete"), #selector(NSText.delete(_:)))
            items.pass(L("Select All"), #selector(NSText.selectAll(_:)), "a")
            items.line()
            more(items)
        }
    }

    /// The app's windows, then Minimize. AppKit adds the open windows below.
    @discardableResult public func window(_ first: (Items) -> Void = { _ in }) -> NSMenu {
        let menu = menu(L("Window")) { items in
            first(items)
            items.pass(L("Minimize"), #selector(NSWindow.performMiniaturize(_:)), "m")
        }
        windows = menu
        return menu
    }

    /// Makes it the menu bar of the running app.
    public func install() {
        let app = NSApplication.shared
        app.mainMenu = bar
        app.servicesMenu = services
        app.windowsMenu = windows
    }

    @MainActor public struct Items {
        public let menu: NSMenu
        let target: AnyObject?

        /// An action of the app's own target.
        @discardableResult public func item(_ title: String, _ action: Selector, _ key: String = "",
                                            _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = pass(title, action, key, modifiers)
            item.target = target
            return item
        }

        /// An action for the responder chain: the key window, its field, the app.
        @discardableResult public func pass(_ title: String, _ action: Selector, _ key: String = "",
                                            _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }

        /// A separator; never the first and never two together.
        public func line() {
            if let last = menu.items.last, !last.isSeparatorItem { menu.addItem(.separator()) }
        }
    }
}
