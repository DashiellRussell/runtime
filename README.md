# Runtime

A macOS menu bar app that keeps your Mac and its screen on, on a timer, until you stop it, or while Claude agents are working. It lets the Mac sleep again when the battery falls below a floor you set while unplugged, when it runs hot, or when Low Power Mode is on.

It holds standard macOS idle-sleep assertions for the system and the display. Closing the lid still sleeps the Mac, and macOS drops the holds automatically if Runtime quits or crashes. If macOS refuses a hold, or a cutoff ends a session early, the menu bar says so. See [PLAN.md](PLAN.md) for the architecture and milestones.

## Live Activity

On macOS 27.3 and later Runtime shows a Live Activity around the notch (or in the menu bar on Macs without one) while a session runs, with +1 hr and Stop buttons. It's drawn by the `RuntimeWidgets` extension, which needs Xcode 27.3 to build and a real signing identity (`make SIGN="Apple Development: …"`). macOS only lets an app start an activity while it's on screen, so a session started from `runtimectl` or by plugging in gets its activity the next time you open the menu. Turn it off in Settings › General.

## Lid closed

"Stay awake with lid closed" installs `runtime-helper`, a launchd daemon that runs as root and does one thing: turn system sleep off (`pmset disablesleep`) while a session runs. macOS asks you to allow it in System Settings › General › Login Items.

The helper only keeps sleep off while the app holds a lease of at most 90 seconds, renewed every 15. Sleep comes back on its own when:

- the session ends, or the app quits, hangs or crashes (the lease lapses or the connection drops)
- the battery falls below your floor while unplugged, or macOS reports serious or critical heat (the helper checks both itself every 5 seconds)
- the helper is stopped, or restarts after a crash or a reboot (a marker file records that it turned sleep off)

To test it without root: `runtime-helper --dry-run --mach <name>` keeps the setting in memory, and the app talks to it when launched with `RUNTIME_HELPER_DEV=<name>`.

With an ad hoc signature the helper accepts clients by bundle identifier only. Build with `make SIGN="Developer ID Application: …"` (or an Apple Development identity) and it also requires the client to carry the same team ID.

Keep Runtime in /Applications. The helper (launchd label `local.runtime.lidhelper`) and the login item are registered against the app's location. If you move the app, it registers both again from the new place on its next launch, and macOS asks you to allow the helper again. If macOS still has the helper tied to an old copy, `sudo launchctl bootout system/local.runtime.lidhelper` clears it before relaunching.

Settings › General can start a session when you plug in, stop it when you unplug, and open Runtime at login.

## Build

Requires macOS 14 or later and Swift 6 (Xcode or the Command Line Tools).

```sh
make          # runs the tests, then builds .build/Runtime.app
make previews # renders preview images into .build
ditto .build/Runtime.app /Applications/Runtime.app  # macOS remembers where the helper was registered, so run it from here
```

The app is signed ad hoc for local use.

## Command line

`Runtime.app/Contents/MacOS/runtimectl` lets scripts, tools and AI agents drive the running app. To put it on your `PATH`:

```sh
ln -s "/Applications/Runtime.app/Contents/MacOS/runtimectl" /usr/local/bin/runtimectl
```

```sh
runtimectl status [--json]      # is the Mac being kept awake, and why or why not
runtimectl start [90m|1h 30m]   # keep awake for a while, or until stopped
runtimectl extend 30m           # add time to a running countdown
runtimectl stop
runtimectl run -- make test     # keep awake while a command runs, then exit with its status
runtimectl agent working|waiting|done [--id ID]
runtimectl login on|off         # open Runtime at login, or stop
runtimectl hooks                # print a Claude Code hooks snippet
```

Battery floor (only while unplugged), heat and Low Power Mode cutoffs still apply: `start` exits with status 3 if one of them refuses. If Runtime isn't running, `runtimectl` opens it unless you pass `--no-launch`.

### Claude Code

`runtimectl hooks` prints hooks for `~/.claude/settings.json`. They keep the Mac awake while Claude works on a prompt, keep it awake while Claude waits for a permission answer, and let it sleep 10 seconds after Claude stops. Each session is tracked by its id, and a session that goes quiet for two hours is dropped.
