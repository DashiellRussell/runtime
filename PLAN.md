# Runtime · macOS menu bar utility

The Sand hourglass is blue during a session, coral on a warning and outlined when off. Glass adapts to light and dark appearances. Add an hour to any running countdown without resetting it. The first build simulates every state.

## Architecture

**App** • Swift 6, SwiftUI, strict concurrency, no dependencies. An LSUIElement hosts a window-style MenuBarExtra. Its main-actor model owns UI intent. Once the helper exists, only verified helper status can show a real hold.

**Helper** • Register a signed launchd daemon with [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice). Require admin approval and check both [XPC peers](https://developer.apple.com/documentation/foundation/nsxpcconnection/setcodesigningrequirement%28_%3A%29) against the expected Developer ID, team and bundle ID. Use hold(reason:), release() and status(). Only the daemon may change sleep settings. Serialize operations, verify readback and log each reason.

**Watchdog** • Bind a renewable lease to the connection. Release on disconnect, expiry, missing readings, battery below the floor while unplugged (20% default), serious heat when enabled, critical heat, or Low Power Mode on battery. Clear orphaned holds at startup. On failed release, retry and report an unknown state until confirmed. Never silently rearm.

**Safety gate** • [Idle assertions](https://developer.apple.com/documentation/iokit/kiopmassertiontypepreventuseridlesystemsleep) permit lid sleep. A persistent disablesleep write can survive a crash. Do not ship that path without verified recovery and explicit consent. If automatic release cannot be guaranteed, keep closed-lid support unavailable.

## Milestones · stop and test after each

1. **Preview** — working menu icon, glass popover, simulated sessions and cutoffs, pure decision tests. No changes to power or Claude settings.
2. **Helper** — signed XPC, lease and watchdog. Validate readback and recovery, then test closed-lid operation and process termination only with approval and working cutoffs.
3. **Sensors** — replace simulated readings with IOKit and ProcessInfo. Test on AC and battery, including missing data.
4. **Agents** — bundled runtime CLI, per-session events over user XPC, bounded grace period, installable hooks snippet. Test overlapping sessions, missed exits and waiting.
5. **Live Activity** — ActivityKit and WidgetKit on macOS 27.3+ where enabled. Test compact and expanded views, actions and menu-only fallback.
6. **Release** — login choice, full settings, accessibility, Developer ID signing and notarization. Test a clean install, update and removal.

## Status (2026-12-21)

- Lid open: done. System and display idle-sleep assertions, released by macOS if the app exits.
- Lid closed: helper built (`Sources/Helper`), lease rules in `Sources/RuntimeCore/Lease.swift` with tests. Verified in dry-run under launchd: hold, client disconnect, client SIGKILL, lease lapse, unsafe floor, explicit release, helper SIGTERM, helper SIGKILL then relaunch. Verified for real with an Apple Development signature: SMAppService registration and approval, `SleepDisabled 1` while a session runs, `0` after `runtimectl stop` with the marker removed, and `0` within 2 s of the app being SIGKILLed. Not yet verified: an actual lid close, and the battery and heat releases on real hardware.
