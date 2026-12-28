# macOS 27.3 native popups

Tested on macOS 27.3 (26C62), December 15, 2026, SIP enabled. This supersedes the "unresolved" conclusion for 27.2.

- Moving a MenuBarAgent system-banner window offscreen works again. Both the Accessibility readback and WindowServer bounds stay offscreen. On 27.2 the move was undone immediately.
- 27.3 puts the window back once per content update and once when the closing animation starts. Each reset posts `AXMoved` or `AXResized`, and hiding it again takes a few milliseconds.
- The lifetime limit of four writes, added for 27.2, therefore gave up during repeated changes. `NativeBannerPositioner` now uses a refilling budget (30 writes, 15 per second) on 27.3 and later; 27.2 and earlier keep four.

Production hiding code against real volume banners, visibility sampled from WindowServer about every 3 ms:

| Volume changes | Limit | Time onscreen |
| --- | --- | --- |
| 20, 200 ms apart | old | 4,691 ms |
| 1 | new | 4 ms |
| 20, 200 ms apart | new | 143 ms total |
| 60, 90 ms apart | new | 238 ms total |
| 6, 1,150 ms apart | new | 57 ms total |

The banners were triggered with synthesized volume keys, not AirPods swipes. Both use `volume-system-banner`.

Other identifiers in 27.3: `smart-routing`, `focus`, `low-battery`, `listening-mode`, `display-brightness`, `keyboard-brightness` and `accessory-…`. Connection and Focus use the same hiding code but were not tested live. Low battery is now hidden only after Dynamite shows its own warning and only without buttons; also not tested live. Listening mode is left alone because Dynamite has no replacement for it.

Notification Center banners accept the Close action, and their window can be moved. AirDrop still uses Notification Center; a real transfer was not tested.
