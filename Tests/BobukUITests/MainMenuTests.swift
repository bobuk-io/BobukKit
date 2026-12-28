import AppKit
import BobukCore
import Testing
@testable import BobukUI

/// Builds menus only; `install` would change the menu bar of the test runner.
@MainActor struct MainMenuTests {
    final class Target: NSObject { @objc func act() {} }
    let target = Target()

    private func rows(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.title } }

    @Test func standardMenus() throws {
        let menu = MainMenu(app: "Demo", target: target, settings: #selector(Target.act))
        menu.file { $0.line(); $0.item("Open", #selector(Target.act), "o"); $0.line(); $0.line() }
        menu.edit()
        menu.window { $0.item("Map", #selector(Target.act), "1") }
        #expect(menu.bar.items.map(\.title) == ["Demo", "File", "Edit", "Window"])
        let menus = menu.bar.items.compactMap(\.submenu)
        #expect(rows(menus[0]) == ["About Demo", "-", "Settings…", "-", "Services", "-", "Hide Demo", "Hide Others", "Show All", "-", "Quit Demo"])
        #expect(rows(menus[1]) == ["Open"])
        #expect(rows(menus[2]) == ["Undo", "Redo", "-", "Cut", "Copy", "Paste", "Paste and Match Style", "Delete", "Select All"])
        #expect(rows(menus[3]) == ["Map", "Minimize"])
        // The app's own actions go to its target, the standard ones to the responder chain.
        #expect(menus[0].items[2].target === target && menus[0].items.last?.target == nil && menus[3].items[0].target === target)
        #expect(menus[0].items[7].keyEquivalentModifierMask == [.command, .option] && menus[2].items[1].keyEquivalentModifierMask == [.command, .shift])
    }

    @Test func anOwnUndoTakesThePlaceOfBoth() {
        let menu = MainMenu(app: "Demo", target: target)
        let edit = menu.edit(undo: { $0.item("Put Back", #selector(Target.act), "z") }, more: { $0.item("Find", #selector(Target.act), "f") })
        #expect(rows(edit) == ["Put Back", "-", "Cut", "Copy", "Paste", "Paste and Match Style", "Delete", "Select All", "-", "Find"])
        #expect(edit.items.filter { $0.keyEquivalent == "z" }.count == 1)
        #expect(rows(menu.bar.items[0].submenu!).prefix(3) == ["About Demo", "-", "Services"])
    }
}
