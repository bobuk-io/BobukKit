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
    /// Click tests order the panel in off every display (events reach only ordered-in windows).
    var ordersInOffscreen = false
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
            present: { [unowned self] panel in
                presented += 1
                if ordersInOffscreen { panel.orderFrontRegardless() }
            }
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

    /// A world whose panel is ordered in at -30 000 pt, outside every display, for click tests.
    private func offscreenWorld() -> FakeToastWorld {
        let world = FakeToastWorld()
        world.area = CGRect(x: -30_000, y: -30_000, width: 1440, height: 900)
        world.ordersInOffscreen = true
        return world
    }

    private func click(_ panel: NSWindow, at point: CGPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                           windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
                                           clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
            panel.sendEvent(event)
        }
    }

    /// The center of the `index`th capsule in window coordinates.
    private func center(of index: Int, in panel: NSWindow) throws -> CGPoint {
        let host = try #require(panel.contentView as? ToastHostView)
        let rect = host.convert(host.capsuleRects[index], to: nil)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    // MARK: Lifetime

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
        #expect(ToastMetrics.defaultDuration == 3)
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

    @Test func realTimerHidesTheToast() async throws {
        var environment = ToastEnvironment.live
        environment.secondsSinceLastInput = { 0 }   // the user is always back right now
        environment.screenArea = { CGRect(x: -30_000, y: -30_000, width: 1440, height: 900) }
        environment.present = { _ in }
        let toast = ToastController(palette: .bobukAmber, theme: nil, mark: nil, environment: environment)
        toast.show("Short", duration: 0.05)
        #expect(toast.entries.count == 1)
        for _ in 0..<50 where !toast.entries.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(toast.entries.isEmpty)
        #expect(!toast.hasPendingWork)
    }

    // MARK: Persistent toasts

    @Test func persistentToastStaysUntilHide() {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("Running Backup", indicator: .progress, duration: nil)
        #expect(!toast.hasPendingWork)
        world.input(at: 1001)
        world.advance(to: 100_000)
        #expect(toast.entries.map(\.message) == ["Running Backup"])
        toast.hide()
        #expect(toast.entries.isEmpty)
    }

    @Test func nextShowReplacesAPersistentToast() {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("Copied")
        toast.show("Running Backup", indicator: .progress, duration: nil)
        guard case .added(_, let removed) = toast.show("Backup finished", indicator: .success, onClick: {})
        else { Issue.record("dropped"); return }
        #expect(removed.map(\.message) == ["Running Backup"])
        #expect(toast.entries.map(\.message) == ["Copied", "Backup finished"])
    }

    // MARK: Capacity and cancellation

    @Test func capacityEvictsConfirmationsOrDropsTheIncoming() {
        let world = FakeToastWorld()
        let toast = make(world)
        toast.show("c1")
        toast.show("e1", kind: .error)
        toast.show("c2")
        guard case .added(_, let removed) = toast.show("w1", kind: .warning) else { Issue.record("dropped"); return }
        #expect(removed.map(\.message) == ["c1"])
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
        toast.show("two", kind: .error, onClick: {})
        world.input(at: 1001)
        world.advance(to: 1001.2)
        #expect(toast.hasPendingWork)
        toast.hide()
        #expect(toast.entries.isEmpty)
        #expect(!toast.hasPendingWork)
        #expect(world.pending.isEmpty)
        #expect(toast.window?.isVisible != true)
        #expect(toast.window?.ignoresMouseEvents == true)
        // A new toast after hide starts fresh and waits for new input.
        world.advance(to: 1100)
        toast.show("three")
        #expect(toast.entries.map(\.message) == ["three"])
        #expect(toast.entries.first?.isWaitingForInput == true)
    }

    // MARK: Placement and HUD

    @Test func stackStaysNearTheTopAndShrinksInPlace() throws {
        let world = FakeToastWorld()
        world.area = CGRect(x: 1440, y: 0, width: 1920, height: 1055)
        let toast = make(world)
        toast.show("First")
        let panel = try #require(toast.window)
        let one = panel.frame
        #expect(abs(one.maxY - (world.area.maxY - ToastController.topInset)) < 0.5)
        #expect(abs(one.midX - world.area.midX) <= 1)
        #expect(world.area.contains(one))

        toast.show("A longer second message", kind: .warning)
        toast.show("Third")
        let three = panel.frame
        #expect(three.height > one.height * 2)
        #expect(abs(three.maxY - one.maxY) < 0.5)
        // Newest at the bottom, capsules apart by the spacing (flipped host: y grows downwards).
        let rects = try #require(panel.contentView as? ToastHostView).capsuleRects
        #expect(rects.count == 3)
        #expect(rects[0].minY < rects[1].minY && rects[1].minY < rects[2].minY)
        #expect(abs(rects[1].minY - rects[0].maxY - ToastMetrics.spacing) < 0.5)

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
        let panel = try #require(toast.window)
        #expect(panel.kind == .hud)
        #expect(panel.ignoresMouseEvents)
        #expect(panel.contentView?.hitTest(try center(of: 0, in: panel)) == nil)
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.level == .popUpMenu)
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!panel.isVisible)
    }

    // MARK: Clicks

    @Test func firstClickRunsTheActionAndHidesThatToast() throws {
        let world = offscreenWorld()
        let toast = make(world)
        var clicks: [String] = []
        toast.show("Copied")
        toast.show("Backup finished", indicator: .success, onClick: { clicks.append("backup") })
        let panel = try #require(toast.window)
        #expect(!panel.ignoresMouseEvents)
        #expect(panel.contentView?.acceptsFirstMouse(for: nil) == true)
        // The plain capsule above lets clicks through.
        #expect(panel.contentView?.hitTest(try center(of: 0, in: panel)) == nil)
        click(panel, at: try center(of: 0, in: panel))
        #expect(clicks.isEmpty)
        click(panel, at: try center(of: 1, in: panel))
        #expect(clicks == ["backup"])
        #expect(toast.entries.map(\.message) == ["Copied"])
        #expect(panel.ignoresMouseEvents)
        #expect(!panel.isKeyWindow && !panel.isMainWindow)
        #expect(NSApp.keyWindow !== panel)
        toast.hide()
    }

    @Test func clicksInTheTransparentMarginMiss() throws {
        let world = offscreenWorld()
        let toast = make(world)
        var clicks = 0
        toast.show("Running Backup", duration: nil, onClick: { clicks += 1 })
        let panel = try #require(toast.window)
        click(panel, at: CGPoint(x: 2, y: 2))
        #expect(clicks == 0)
        #expect(toast.entries.count == 1)
        // The capsule itself does take the click: the margin test is not vacuous.
        click(panel, at: try center(of: 0, in: panel))
        #expect(clicks == 1)
        #expect(toast.entries.isEmpty)
    }

    @Test func expiredClickableToastDropsItsAction() throws {
        let world = offscreenWorld()
        let toast = make(world)
        var clicks = 0
        toast.show("Done", onClick: { clicks += 1 })
        let panel = try #require(toast.window)
        let point = try center(of: 0, in: panel)
        world.input(at: 1001)
        world.advance(to: 1005)
        #expect(toast.entries.isEmpty)
        #expect(panel.ignoresMouseEvents)
        click(panel, at: point)
        #expect(clicks == 0)
    }

    @Test func indicatorsKeepTheCapsuleSize() {
        let sizes = [ToastIndicator.progress, .success, .failure].map { indicator in
            NSHostingView(rootView: ToastCapsule(message: "Backup Photos", indicator: indicator, palette: .bobukAmber)).fittingSize
        }
        #expect(Set(sizes.map(\.width)).count == 1)
        #expect(Set(sizes.map(\.height)).count == 1)
        let plain = NSHostingView(rootView: ToastCapsule(message: "Backup Photos", palette: .bobukAmber)).fittingSize
        #expect(plain.height == sizes[0].height)
        let error = NSHostingView(rootView: ToastCapsule(message: "Backup Photos", kind: .error, palette: .bobukAmber)).fittingSize
        #expect(error == plain)
    }
}
