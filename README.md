<div align="center">
  <img src="Resources/AppIcon.png" width="160" alt="OpenKeyboardCleanTool macOS app icon">
  <h1>OpenKeyboardCleanTool</h1>
  <p><strong>Lock the keys, the mouse, and the trackpad. Clean your Mac.</strong></p>
  <p>
    <img alt="macOS 13+" src="https://img.shields.io/badge/macOS-13%2B-111827?logo=apple">
    <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
    <img alt="MIT License" src="https://img.shields.io/badge/license-MIT-22c55e">
    <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-06b6d4">
  </p>
  <p><a href="https://github.com/max1874/open-keyboard-clean-tool/releases/latest"><strong>Upstream releases</strong></a> do not include this fork's trackpad lock. Build this repo to get it.</p>
</div>

This repository ([i-Qbu/open-keyboard-clean-tool](https://github.com/i-Qbu/open-keyboard-clean-tool)) is a fork of [max1874/open-keyboard-clean-tool](https://github.com/max1874/open-keyboard-clean-tool) with trackpad and mouse lock, and a new unlock combo: both Command keys plus the trackpad, held together for 10 seconds.

OpenKeyboardCleanTool is a lightweight, open-source KeyboardCleanTool alternative for macOS. This fork temporarily locks keyboard, mouse, and trackpad input—including modifier, function, and media keys, clicks, dragging, scrolling, and trackpad gestures—so you can clean a MacBook keyboard without anything typing or clicking. The app adds no menu bar item, background process, login item, telemetry, or third-party dependency.

<p align="center">
  <a href="https://max1874.com/open-keyboard-clean-tool/"><img src="docs/demo.en.gif" width="800" alt="Upstream demo. This fork also locks the trackpad and mouse."></a>
  <br>
  <sub>A recorded demo of the upstream app from <a href="https://max1874.com/open-keyboard-clean-tool/">max1874.com/open-keyboard-clean-tool</a>. In that build the trackpad stays active. This fork locks it.</sub>
</p>

<p align="center">
  <img src="docs/app-preview.png" width="720" alt="OpenKeyboardCleanTool macOS keyboard cleaner app">
</p>

## Why use this instead of KeyboardCleanTool?

[KeyboardCleanTool](https://folivora.ai/downloads) is a well-known free utility for blocking keyboard input during cleaning. OpenKeyboardCleanTool offers the same focused cleaning workflow for people who want a macOS keyboard lock whose source they can inspect, build, and modify themselves.

| Area | OpenKeyboardCleanTool behavior |
| --- | --- |
| Source | Open-source Swift and SwiftUI code under the MIT License |
| Keyboard coverage | Normal, modifier, function, brightness, volume, and media keys |
| Pointer access | Mouse and trackpad movement, clicks, drags, scrolling, and gestures are blocked while the lock is on |
| App lifecycle | Runs only when opened; optional lock on launch and quit after cleaning |
| Background activity | No menu-bar item, login item, daemon, background helper, networking, or telemetry |

## Features

- **Open only when needed.** No menu-bar item, login item, daemon, or background helper.
- **Pointer stays locked too.** Movement, clicks, dragging, scrolling, and trackpad gestures are swallowed until the lock ends.
- **Deliberate unlock.** Hold the left Command key, the right Command key, and the trackpad (or the left mouse button) together for 10 seconds. Releasing any one of them starts the 10 seconds over.
- **Optional auto-unlock.** A timer in the window can end the lock if that hold cannot be completed. It is off unless you turn it on.
- **Optional instant lock.** Choose whether input locks as soon as the app opens.
- **Your finish behavior.** After the lock ends, quit automatically, or stay open for another round.
- **Native on macOS.** SwiftUI with Liquid Glass on macOS 26 and a material fallback on earlier releases.
- **Private by design.** No network access, analytics, telemetry, or third-party dependencies.

## Requirements

- macOS 13 or later
- Apple silicon Mac
- Accessibility permission, required by macOS to intercept keyboard and pointer events. macOS may also ask for Input Monitoring.

## How do I install this macOS keyboard cleaner?

The steps below install an upstream release. Those builds do not lock the trackpad and still unlock with a click. For this fork, build from source instead.

1. Download the DMG and matching `.sha256` file from the [upstream release](https://github.com/max1874/open-keyboard-clean-tool/releases/latest).
2. Verify the download in Terminal:

   ```sh
   shasum -a 256 -c OpenKeyboardCleanTool-*.dmg.sha256
   ```

3. Open the DMG and drag OpenKeyboardCleanTool to **Applications**.
4. Open the app.
5. In **System Settings → Privacy & Security → Accessibility**, enable OpenKeyboardCleanTool. Return to the app and click **Check Again**.

Released disk images are signed with the maintainer's Developer ID certificate, built with the hardened runtime, notarized by Apple, and stapled, so Gatekeeper opens them without a security override. The signature carries the maintainer's certificate name and Apple Developer team identifier, which is what lets Apple vouch for the build.

Every released image is re-checked end to end before it is published: Developer ID signature, hardened runtime, secure timestamp, a stapled ticket on the image and another on the app inside it, and a Gatekeeper verdict of `source=Notarized Developer ID`.

## Build from source

```sh
git clone https://github.com/i-Qbu/open-keyboard-clean-tool.git
cd open-keyboard-clean-tool
make app
open build/OpenKeyboardCleanTool.app
```

On first launch, allow OpenKeyboardCleanTool in **System Settings → Privacy & Security → Accessibility**, return to the app, and click **Check Again**.

The build uses a local Apple Development certificate so Accessibility permission remains attached across rebuilds. To select one explicitly:

```sh
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" make app
```

For a one-off ad-hoc-signed local build:

```sh
SIGN_IDENTITY=- make app
```

Ad-hoc signatures can change identity after rebuilding, so macOS may ask for Accessibility permission again.

## Development

```sh
make test       # Run the Swift test suite
make icon       # Regenerate the app icon asset catalog from Resources/AppIcon.png
make release    # Signed, notarized, stapled DMG — maintainers only
```

`make release` runs on the maintainer's own machine rather than in CI, so the Developer ID certificate never leaves it. This repo only builds the app; the signing, notarization, stapling, and DMG steps are the `asc notarize` command from the maintainer's account-level tooling, which also holds the App Store Connect credentials. Nothing about the account lives in this repo. The app bundle is notarized and stapled first, then the disk image, so a copy dragged out of the image validates offline too.

## How does the lock work?

Filtering lives entirely inside the foreground process. While cleaning mode is active, a Quartz event tap returns no event for:

- key down, key up, and modifier changes (`flagsChanged`)
- system-defined keys (brightness, volume, and other media keys)
- mouse and trackpad movement, left, right, and other buttons, and drags
- scroll wheel
- trackpad gestures: swipe, pinch zoom (magnify), rotate, and smart magnify, including the gesture begin and end events

Returning no event drops the click, scroll, or keystroke before another app sees it. macOS still moves the cursor from HID motion when those move events are dropped, so the lock also uncouples the cursor from the mouse and warps it back if it drifts. Both are undone when the lock ends. Quitting the app removes the event tap. A hard kill skips normal cleanup; confirm the cursor moves again afterward, and log out if it does not.

## How do I unlock it?

Hold all three of these at the same time, without letting go, for 10 seconds:

1. Left Command (keycode 55)
2. Right Command (keycode 54)
3. The trackpad click, or the left mouse button

The lock screen shows the count as a progress bar. Its instruction is 「左右のCommandを押しながら、トラックパッドを10秒押し続けると解除」. If any one of the three comes up, the count returns to zero.

There is no Finish button and no click-to-quit control during the lock, and the Quit menu item is disabled so a single key or a click cannot end it. The optional auto-unlock timer is the safety net. It is off by default. Turn it on and choose a duration before you start if you might not be able to hold both Command keys. While the lock is on, keyboard shortcuts are swallowed too, including the Force Quit shortcut. The power button still forces the Mac off.

## Security and privacy

Accessibility access is powerful. This app uses it only to discard keyboard and pointer events while cleaning mode is active. The implementation is small enough to audit, performs no networking, and installs no persistent component.

## License

[MIT](LICENSE) © 2026 MAX LIN
