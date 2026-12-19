Start toast timers on input and stack messages

Extend ToastController.show with a message kind while preserving existing calls and explicit durations. Confirmations default to 3 s. Warnings and errors default to 6 s. Each toast waits indefinitely until the first new pointer movement, click or key press in any app. Use CGEventSource.secondsSinceLastEventType without interception or permission prompts. Start each deadline once. Stack up to three, newest at the bottom, with independent expiry. At capacity evict the oldest confirmation, or drop the incoming toast if all three entries are warnings or errors. Keep the stack near the top of the screen under the pointer, click-through and nonactivating. Cancel pending work and clear the stack on hide. Keep pure lifetime and eviction logic in BobukCore. Add the named test suites with fake input and time for timing, capacity and cancellation. Test placement and HUD properties without showing windows. Document the API in English, raise VERSION and inspect offline gallery renders. The kit owns this shared behavior so Ting can take it through the sync script.

## Files

- `Sources/BobukUI/Toast.swift`
- `Sources/BobukCore/ToastLifetime.swift`
- `Tests/BobukCoreTests/ToastLifetimeTests.swift`
- `Tests/BobukUITests/ToastControllerTests.swift`
- `README.md`
- `COOKBOOK.md`
- `VERSION`