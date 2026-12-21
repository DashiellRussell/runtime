# Runtime

A macOS menu bar app that keeps your Mac awake on a timer, until you stop it, or while Claude agents are working. It lets the Mac sleep again when the battery falls below a floor you set, when it runs hot, or when Low Power Mode is on.

It holds a standard macOS idle-sleep assertion, so the display can still sleep, closing the lid still sleeps the Mac, and macOS drops the hold automatically if Runtime quits or crashes. Staying awake with the lid closed needs a privileged helper and isn't built yet. See [PLAN.md](PLAN.md) for the architecture and milestones.

Settings › General can start a session when you plug in, stop it when you unplug, and open Runtime at login.

## Build

Requires macOS 14 or later and Swift 6 (Xcode or the Command Line Tools).

```sh
make          # runs the tests, then builds .build/Runtime.app
make previews # renders preview images into .build
open .build/Runtime.app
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
runtimectl hooks                # print a Claude Code hooks snippet
```

Battery floor, heat and Low Power Mode cutoffs still apply: `start` exits with status 3 if one of them refuses. If Runtime isn't running, `runtimectl` opens it unless you pass `--no-launch`.

### Claude Code

`runtimectl hooks` prints hooks for `~/.claude/settings.json`. They keep the Mac awake while Claude works on a prompt, keep it awake while Claude waits for a permission answer, and let it sleep 10 seconds after Claude stops. Each session is tracked by its id, and a session that goes quiet for two hours is dropped.
