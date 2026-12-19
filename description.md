Тост: останавливать анимацию индикатора при скрытии

Bug in BobukKit main (landed with tingtoast#01). In Sources/BobukUI/Toast.swift, ToastController.hide() calls only panel?.orderOut(nil) and host?.onClick = nil. It keeps panel.contentView and self.host. After a toast with indicator: .progress is hidden (by hide(), by timeout or by the first click), ToastIndicatorView's TimelineView(.animation) in the hidden panel keeps ticking on the main thread at display refresh rate (~120 ticks/s) until the next show(). NSHostingView.rootView also keeps the ToastCapsule onClick closure.

Fix: in hide(), after orderOut, set panel?.contentView = nil and host = nil. show() already sets a new host, so a later show() must still work.

Criteria:
- After hide() (explicit, timed, and click), the panel has no contentView and the controller keeps no host.
- show() after hide() shows the toast again with the new message and click action.
- Add cases to Tests/BobukUITests/ToastControllerTests.swift (off screen, no app activation): show with .progress then hide -> window?.contentView == nil; the same after the timed hide (captured schedule) and after the click path; then show again -> contentView is set and isVisible.
- Raise VERSION above 0.20.0 (patch). Ting picks the fix up later with Scripts/update_bobukkit.sh.

Narrow test: swift test --filter ToastControllerTests

A Finding of the review after main of tingtoast#01.

Severity: medium
Place: Sources/BobukUI/Toast.swift:105

ToastController.hide() calls panel?.orderOut(nil) and host?.onClick = nil without clearing panel?.contentView and self.host. After hiding or clicking a toast with indicator: .progress (the primary Ting running_panel: toast flow), ToastIndicatorView's TimelineView(.animation) inside the hidden panel keeps ticking on the main thread at display refresh rate (~120 Hz, verified empirically: 121 ticks/s after orderOut(nil) vs 0 after panel.contentView = nil) until another show() replaces contentView. Leaving contentView attached also retains ToastCapsule.onClick in NSHostingView.rootView after hide(). Clearing panel?.contentView = nil and host = nil in hide() fixes both.