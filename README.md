# Layout

<img src="Resources/AppIcon.png" width="128" align="right" alt="Layout icon">

A macOS menu bar app that saves where your windows are, including which desktop
(Space) each one is on, and puts everything back on demand.

[Polska wersja](README.pl.md)

## Features

- Captures every window on every desktop and display: app, title, position, size,
  desktop number, display, minimized state and whether it is shown on all desktops.
- Restores windows to their desktops and saved positions.
- Matches windows by app and title, so restoring still works after the apps have
  been relaunched. Within the same login session it also matches by window ID.
- Can launch apps that are missing.
- Global shortcuts `⌃⌥⌘1…9` restore the first nine layouts.
- Manager window: windows grouped by desktop, rename, reorder, overwrite, remove
  single windows from a layout, and an activity log.
- Command line interface for scripting (Shortcuts, Raycast, skhd).
- English and Polish UI. It follows the system language; you can change it in
  Settings › General › Language.

## Installation

Download `Layout-<version>.zip` from
[Releases](https://github.com/venglin/layout/releases), unzip it and move
`Layout.app` to `/Applications`. It is a universal build (Apple silicon and Intel)
and needs macOS 14 or later.

The app is not notarized by Apple, so Gatekeeper blocks the first launch. Either
open it once and click **Open Anyway** in System Settings › Privacy & Security, or
remove the quarantine flag:

```sh
xattr -dr com.apple.quarantine /Applications/Layout.app
```

### Permissions

On first use Layout asks for **Accessibility** access (System Settings › Privacy &
Security › Accessibility). It cannot read or move other apps' windows without it.

## Building

Requires Xcode (Swift 6). The project is a SwiftPM package, so you can also open it
in Xcode with `open Package.swift`.

```sh
make app        # build/Layout.app (universal)
make run        # build and launch
make install    # copy to /Applications and launch
make release    # build/Layout-<version>.zip
```

By default the app is signed ad hoc. macOS then treats every rebuild as a new app,
and you have to grant the Accessibility permission again (`make reset-permissions`,
then grant it again). To avoid that, create a local signing certificate once; the
Makefile picks it up automatically:

```sh
scripts/create-signing-cert.sh
make reset-permissions install
```

### Moving windows between desktops

macOS has no public API for moving windows between desktops. Layout tries, in order:

1. a SkyLight private API ("compat workspace"; works without disabling SIP),
2. `SLSMoveWindowsToManagedSpace` (older macOS versions),
3. doing what a person would do: it grabs the window's title bar and presses
   `⌃→`/`⌃←`. You will see the desktops switch, so leave the mouse and keyboard alone
   until it finishes. Layout only grabs blank title bar next to the window buttons and
   skips the window if it cannot find any. On macOS 27 the private APIs no longer move
   other apps' windows, so this is the method actually used. It needs the
   "Move left a space" / "Move right a space" shortcuts enabled in System Settings ›
   Keyboard › Keyboard Shortcuts › Mission Control (they are on by default).

You can force one method in Settings.

### Icon and translations

- `scripts/make-icon.swift` draws the icon; `make icon` regenerates
  `Resources/AppIcon.icns` (and the `AppIcon.png` preview).
- The code uses English text as localization keys. The Polish translations live in
  `scripts/gen-strings.py`; `make strings` regenerates
  `Resources/*.lproj/Localizable.strings`. When you add a new string in the code,
  add it to the `PL` dictionary in that script.

## Command line

```sh
/Applications/Layout.app/Contents/MacOS/Layout --list
/Applications/Layout.app/Contents/MacOS/Layout --save "Work"
/Applications/Layout.app/Contents/MacOS/Layout --restore "Work"
/Applications/Layout.app/Contents/MacOS/Layout --restore "Work" --only Slack
/Applications/Layout.app/Contents/MacOS/Layout --dump       # diagnostics
/Applications/Layout.app/Contents/MacOS/Layout --self-test  # drags Layout's own window
```

When run from a terminal, the terminal app needs the Accessibility permission.

## Data

Layouts are stored in `~/Library/Application Support/Layout/layouts.json`, the activity
log in `~/Library/Logs/Layout.log`. Both contain window titles.

## Limitations

- Windows of full-screen apps are skipped.
- Desktops are remembered by number. Turn off "Automatically rearrange Spaces based on
  most recent use" in System Settings › Desktop & Dock, or the numbers will shift.
- After a restart, apps reveal a window only once its desktop has been shown, so Layout
  visits those desktops briefly when saving and restoring.
- Some apps (e.g. proCertum SmartSign) cannot be dragged to another desktop, not even by
  hand. Use Options › Assign To in the app's Dock menu instead.
- Missing desktops cannot be created programmatically. Such windows go to the last
  existing desktop on that display, and the report shows a warning.
- If a saved display is no longer connected, its windows go to the main display,
  shrunk to fit if needed.

## License

MIT, see [LICENSE](LICENSE).
