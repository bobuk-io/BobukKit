Add clickable toasts to BobukKit

- Extend `ToastController` with an optional `onClick` action, explicit `duration: nil` for display until hidden, and a slot for a status indicator in the shared capsule. Reuse `BobukPanel(.hud)` so the capsule cannot become key or main. `show(message)` still passes clicks through and hides after three seconds.
- Add `ToastControllerTests` for the default timeout, explicit hide, first-click delivery, and replacement of a timed toast by either a persistent or a newly timed toast. Verify that the clickable HUD cannot become key or main and that replacing a clickable toast with a plain one removes its click action. Keep the tests off screen and avoid app activation.
- Raise `VERSION` above `0.19.0`. In the `ToastController` section of `COOKBOOK.md`, include a `show` example with `duration: nil` and `onClick:` on the same line, and explain the default timeout and explicit `hide()`. Add offline gallery samples for the running and completed capsules. Inspect both PNGs for indicator alignment and stable capsule size, and record the result in the Run report.

## Files

- `Sources/BobukUI/Toast.swift`
- `Tests/BobukUITests/ToastControllerTests.swift`
- `Examples/Gallery/main.swift`
- `COOKBOOK.md`
- `VERSION`