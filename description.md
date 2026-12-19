Merge BobukKit PR #5 for 0.19.0

First run `git merge gh/pr-5` in the BobukKit work branch to retain @Dimentium's commits. Restore the original single initializer line containing `stdinSource` and `onStdout`. Update the English `inheritSession` doc comment to retain the isolated-session guidance and explain that a child group in the caller's terminal session is a background group and may stop on SIGTTIN or SIGTTOU. Keep the PR's implementation and COOKBOOK recipe. The PR head must be an ancestor of HEAD.

`ChildProcessTests/sessionChoiceKeepsAnIndependentGroup` passes all four combinations of new or inherited session and timeout or cancellation. The child leads its own group. On timeout and cancellation, `killpg` stops the leader and its descendant while a neighboring group survives. Retain `VERSION` 0.19.0 and credit @Dimentium for PR #5 in `CONTRIBUTORS.md` and the English notes in `docs/releases/v0.19.0.md`.

On macOS, the build, full test suite and offline sync test pass. Render the offline gallery into a temporary directory and inspect its PNGs in the Worker run. Scope is BobukKit only. The Merge train handles landing.

## Files

- `Sources/BobukCore/ChildProcess.swift`
- `Tests/BobukCoreTests/CoreTests.swift`
- `COOKBOOK.md`
- `VERSION`
- `CONTRIBUTORS.md`
- `docs/releases/v0.19.0.md`