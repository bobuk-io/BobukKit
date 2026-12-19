import AppKit
import BobukCore
import SwiftUI
import Testing
@testable import BobukUI

/// Fake time, fake input and a manual timer. Panels are built and placed but never shown.
@MainActor final class FakeToastWorld {
    var now: TimeInterval = 1000
    /// Absolute time of the user's last input; before every toast by default.
    var lastInput: TimeInterval = 0
    var pending: [(id: Int, at: TimeInterval, work: @MainActor () -> Void)] = []
    var presented = 0
    var area = CGRect(x: 0, y: 0, width: 1440, height: 875)
    private var nextID = 0

    var environment: ToastEnvironment {
        ToastEnvironment(
            now: { [unowned self] in now },
            secondsSinceLastInput: { [unowned self] in now - lastInput },
            schedule: { [unowned self] delay, work in
                nextID += 1
                let id = nextID
                pending.append((id, now + delay, work))
                return { [weak self] in self?.pending.removeAll { $0.id == id } }
            },
            screenArea: { [unowned self] in area },
            present: { [unowned self] _ in presented += 1 }
        )
    }

    /// Moves the clock to `time`, running due work in order (as the main queue would).
    func advance(to time: TimeInterval) {
        while let next = pending.min(by: { $0.at < $1.at }), next.at <= time {
            pending.removeAll { $0.id == next.id }
            now = max(now, next.at)
            next.work()
        }
        now = time
    }

    func input(at time: TimeInterval) {
        advance(to: time)
        lastInput = time
    }
}

@MainActor @Suite(.serialized) struct ToastControllerTests {
    private func make(_ world: FakeToastWorld) -> ToastController {
        ToastController(palette: .bobukAmber, theme: nil, mark: nil, environment: world.environment)
    }

    @Test func existingCallsKeepWorking() {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("Copied")
        toast.show("Slow", duration: 10)
        #expect(toast.entries.map(\.kind) == [.confirmation, .confirmation])
        #expect(toast.entries.map(\.duration) == [3, 10])
        toast.show("Failed", kind: .error)
        toast.show("Partial", kind: .warning, duration: 2)
        #expect(toast.entries.map(\.duration) == [10, 6, 2])
    }

    @Test func waitsForInputThenExpiresAfterDuration() {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("Copied")
        #expect(world.presented == 1)
        // The user is away for an hour: the toast stays and keeps polling.
        world.advance(to: 4600)
        #expect(toast.entries.count == 1)
        #expect(toast.hasPendingWork)
        world.input(at: 4600.05)
        world.advance(to: 4600.3)
        #expect(toast.entries.first?.deadline.map { abs($0 - 4603.05) < 1e-6 } == true)
        world.advance(to: 4603)
        #expect(toast.entries.count == 1)
        // More input does not extend it.
        world.input(at: 4603.01)
        world.advance(to: 4603.1)
        #expect(toast.entries.isEmpty)
        #expect(!toast.hasPendingWork)
        #expect(world.pending.isEmpty)
    }

    @Test func eachToastStartsOnItsOwnInput() {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("one")
        world.input(at: 1001)
        world.advance(to: 1001.2)                 // one: deadline 1004
        toast.show("two", kind: .warning)         // shown after that input: waits
        world.advance(to: 1003)
        #expect(toast.entries.map(\.isWaitingForInput) == [false, true])
        world.input(at: 1003.5)                   // two: deadline 1009.5
        world.advance(to: 1004.1)
        #expect(toast.entries.map(\.message) == ["two"])
        world.advance(to: 1009.4)
        #expect(toast.entries.map(\.message) == ["two"])
        world.advance(to: 1009.6)
        #expect(toast.entries.isEmpty)
    }

    @Test func capacityEvictsConfirmationsOrDropsTheIncoming() {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("c1")
        toast.show("e1", kind: .error)
        toast.show("c2")
        guard case .added(_, let evicted) = toast.show("w1", kind: .warning) else { Issue.record("dropped"); return }
        #expect(evicted?.message == "c1")
        #expect(toast.entries.map(\.message) == ["e1", "c2", "w1"])
        toast.show("e2", kind: .error)
        #expect(toast.entries.map(\.message) == ["e1", "w1", "e2"])
        #expect(toast.show("c3") == .dropped)
        #expect(toast.show("e3", kind: .error) == .dropped)
        #expect(toast.entries.map(\.message) == ["e1", "w1", "e2"])
        #expect(world.presented == 5)
    }

    @Test func hideCancelsPendingWorkAndClearsTheStack() {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("one")
        toast.show("two", kind: .error)
        world.input(at: 1001)
        world.advance(to: 1001.2)
        #expect(toast.hasPendingWork)
        toast.hide()
        #expect(toast.entries.isEmpty)
        #expect(!toast.hasPendingWork)
        #expect(world.pending.isEmpty)
        #expect(toast.panel?.isVisible != true)
        // A new toast after hide starts fresh and waits for new input.
        world.advance(to: 1100)
        toast.show("three")
        #expect(toast.entries.map(\.message) == ["three"])
        #expect(toast.entries.first?.isWaitingForInput == true)
    }

    @Test func stackStaysNearTheTopAndShrinksInPlace() throws {
        let world = FakeToastWorld()
        world.area = CGRect(x: 1440, y: 0, width: 1920, height: 1055)
        let toast = make(world)
        toast.show("First")
        let panel = try #require(toast.panel)
        let one = panel.frame
        #expect(abs(one.maxY - (world.area.maxY - ToastController.topInset)) < 0.5)
        #expect(abs(one.midX - world.area.midX) <= 1)
        #expect(world.area.contains(one))

        toast.show("A longer second message", kind: .warning)
        toast.show("Third")
        let three = panel.frame
        #expect(three.height > one.height * 2)
        #expect(abs(three.maxY - one.maxY) < 0.5)

        // Expiry shrinks the stack and keeps its top edge.
        world.input(at: 1001)
        world.advance(to: 1004.5)
        #expect(toast.entries.map(\.message) == ["A longer second message"])
        #expect(panel.frame.height < three.height)
        #expect(abs(panel.frame.maxY - one.maxY) < 0.5)
    }

    @Test func panelIsAClickThroughNonactivatingHUD() throws {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("Saved")
        let panel = try #require(toast.panel)
        #expect(panel.kind == .hud)
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.level == .popUpMenu)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!panel.isVisible)
    }
}
