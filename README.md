# Runtime

A macOS menu bar app that keeps your Mac awake on a timer, until you stop it, or while Claude agents are working. It lets the Mac sleep again when the battery falls below a floor you set, when it runs hot, or when Low Power Mode is on.

This is an early preview. See [PLAN.md](PLAN.md) for the architecture and milestones.

## Build

Requires macOS 14 or later and Swift 6 (Xcode or the Command Line Tools).

```sh
make          # runs the tests, then builds .build/Runtime.app
make previews # renders preview images into .build
open .build/Runtime.app
```

The app is signed ad hoc for local use.
