import BobukCore
import BobukTestSupport
import BobukUpdates
import Foundation
import Testing

/// A run always ends: a cancel at any moment, and a helper that died without a result. `brew` and
/// `open` are fake scripts in a temporary folder.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1))) struct HomebrewCancelTests {
    private let root: TemporaryDirectory
    private let demo = AppUpdateIdentity(displayName: "Demo App", executableName: "DemoApp",
                                         cask: HomebrewCask(name: "demo-app", appBundleName: "Demo App.app"),
                                         bundleIdentifier: "io.bobuk.demo-app", keptNotice: "Settings are kept.")

    init() throws { root = try TemporaryDirectory(prefix: "bobukkit-brew-cancel") }

    /// A brew that works in a child process, as the real one does while it refreshes the taps. It
    /// records its own pid, the child's and the helper's (its parent), each on a line of `pids`.
    private func runner(shell: URL = URL(fileURLWithPath: "/bin/sh")) throws -> HomebrewUpdateRunner {
        let pids = root.url.appendingPathComponent("pids").path
        _ = try root.executable("prefix/bin/brew", script: """
            #!/bin/sh
            echo started
            sleep 20 &
            printf '%s\\n' $$ $! $PPID >'\(pids).tmp' && mv '\(pids).tmp' '\(pids)'
            wait
            echo 'demo-app was successfully upgraded!'
            """)
        let prefix = root.url.appendingPathComponent("prefix")
        let caskroom = prefix.appendingPathComponent("Caskroom/demo-app")
        try FileManager.default.createDirectory(at: caskroom.appendingPathComponent("1.0/Demo App.app"),
                                                withIntermediateDirectories: true)
        let install = try #require(HomebrewDetection.install(of: caskroom.appendingPathComponent("1.0/Demo App.app"),
                                                             cask: demo.cask, prefixes: [prefix]))
        let opener = try root.executable("bin/open", script: "#!/bin/sh\n")
        _ = try root.executable("Source/Demo App.app/Contents/MacOS/DemoApp", script: "#!/bin/sh\n")
        return HomebrewUpdateRunner(app: demo, install: install, base: root.url.appendingPathComponent("runs"),
                                    opener: opener, shell: shell,
                                    viewerSource: root.url.appendingPathComponent("Source/Demo App.app"), pollInterval: 0.05)
    }

    /// Nil when `value` stays nil for 20 seconds, so a run that never ends is a failure, not a hang.
    private func wait<T>(for value: () -> T?) async throws -> T? {
        let deadline = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < deadline {
            if let value = value() { return value }
            try await Task.sleep(for: .milliseconds(10))
        }
        return value()
    }

    private func brewProcesses() -> (brew: pid_t, child: pid_t, helper: pid_t)? {
        let text = try? String(contentsOf: root.url.appendingPathComponent("pids"), encoding: .utf8)
        let pids = (text ?? "").split(separator: "\n").compactMap { pid_t($0) }
        return pids.count == 3 ? (pids[0], pids[1], pids[2]) : nil
    }

    private func isGone(_ pid: pid_t) async throws -> Bool {
        try await wait { kill(pid, 0) != 0 ? true : nil } ?? false
    }

    private func isCancel(_ outcome: HomebrewUpdateOutcome?) -> Bool {
        if case .cancelled = outcome { return true }
        return false
    }

    @Test func cancelRightAfterStartEndsTheRun() async throws {
        let runner = try runner()
        var outcome: HomebrewUpdateOutcome?
        runner.start(onOutput: { _ in }, onFinish: { outcome = $0 })
        runner.cancel()
        let end = try await wait { outcome }
        #expect(isCancel(end), "\(String(describing: end))")
        #expect(!runner.isRunning)
        if let pids = brewProcesses() { #expect(try await isGone(pids.brew)) }
        runner.acknowledge(relaunch: false)
    }

    /// The first moments of a run, step by step: the helper before its first line, before brew, with brew.
    @Test func cancelAtAnyMomentEndsTheRun() async throws {
        for delay in [1, 3, 6, 10, 15, 25, 40, 80, 160] {
            let runner = try runner()
            var outcome: HomebrewUpdateOutcome?
            runner.start(onOutput: { _ in }, onFinish: { outcome = $0 })
            try await Task.sleep(for: .milliseconds(delay))
            runner.cancel()
            let end = try await wait { outcome }
            #expect(isCancel(end), "after \(delay) ms: \(String(describing: end))")
            runner.acknowledge(relaunch: false)
            guard end != nil else { return }
        }
    }

    @Test func cancelStopsBrewAndWhatItStarted() async throws {
        let runner = try runner()
        var outcome: HomebrewUpdateOutcome?
        runner.start(onOutput: { _ in }, onFinish: { outcome = $0 })
        let pids = try #require(try await wait { brewProcesses() })
        runner.cancel()
        #expect(isCancel(try await wait { outcome }))
        #expect(try await isGone(pids.brew))
        #expect(try await isGone(pids.child))
        runner.acknowledge(relaunch: false)
    }

    /// The copy that started the run and a copy that only watches it both notice the death.
    @Test(arguments: [false, true]) func deadHelperIsAFailure(watching: Bool) async throws {
        var owner: HomebrewUpdateRunner? = try runner()
        var outcome: HomebrewUpdateOutcome?
        owner?.start(onOutput: { _ in }, onFinish: { outcome = $0 })
        let pids = try #require(try await wait { brewProcesses() })
        let watcher = HomebrewUpdateRunner(app: demo, install: nil, base: root.url.appendingPathComponent("runs"),
                                           viewerSource: nil, pollInterval: 0.05)
        if watching {
            let directory = try #require(owner?.directory)
            owner = nil // The app that started the update has quit.
            watcher.watch(directory, onOutput: { _ in }, onFinish: { outcome = $0 })
        }
        kill(pids.helper, SIGKILL)
        let end = try await wait { outcome }
        if case .failed(let code, let text) = end {
            #expect(code == -1)
            #expect(text.contains("started"))
            #expect(text.contains("The update helper stopped without a result"))
        } else {
            Issue.record("Expected a failure, got \(String(describing: end))")
        }
        #expect(try await isGone(pids.brew))
        #expect(try await isGone(pids.child))
    }

    @Test func helperThatDiesBeforeBrewIsAFailure() async throws {
        let runner = try runner(shell: root.executable("bin/sh", script: "#!/bin/sh\nexit 1\n"))
        var outcome: HomebrewUpdateOutcome?
        runner.start(onOutput: { _ in }, onFinish: { outcome = $0 })
        let end = try await wait { outcome }
        guard case .failed(-1, let text) = end else { Issue.record("Expected a failure, got \(String(describing: end))"); return }
        #expect(text == "The update helper stopped without a result, so the update may be incomplete. Try again.")
    }

    /// The person cancelled, and the helper died before it could answer: still a cancel, and no brew is left.
    @Test func cancelWithADyingHelperIsStillACancel() async throws {
        let runner = try runner()
        var outcome: HomebrewUpdateOutcome?
        runner.start(onOutput: { _ in }, onFinish: { outcome = $0 })
        let pids = try #require(try await wait { brewProcesses() })
        kill(pids.helper, SIGSTOP)
        runner.cancel()
        kill(pids.helper, SIGKILL)
        #expect(isCancel(try await wait { outcome }))
        #expect(try await isGone(pids.brew))
        #expect(try await isGone(pids.child))
    }
}
