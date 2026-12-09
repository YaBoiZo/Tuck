# Tuck

Menu bar item hider for macOS 27. Replaces Thaw.

## Use
- Click the thin chevron (far left of your icons) to open the list. Flip a switch to show or hide an item. Changes are instant and saved.
- ⌃⌥Space (changeable in the panel) shows everything for 30 seconds. Press again to tuck back. ⌥-click the chevron does the same.
- Anything not switched on is hidden, so new apps start hidden.
- Can't find the chevron? Launch Tuck again (Spotlight, `open -a Tuck`) and the list opens.
- Quit Tuck and every item comes back. Opens at login via `~/Library/LaunchAgents/local.tuck.login.plist`.

## How it hides
macOS 27 draws all menu bar items in MenuBarAgent. Tuck holds the system's own menu bar allowlist
(`MBAssessmentModeAssertion` in the private MenuBarClientCore framework, the same thing Thaw 3 uses):
only allowed apps and Apple items are drawn. No ⌘-drags, no spacer items, no polling.
Apple item numbers (tested on 27.3): 0 battery, 1 bluetooth, 2 clock, 3 display, 4 keyboard, 5 sound, 6 Wi-Fi, 7-8 Control Center, 9 screen mirroring.

Limits (macOS, not Tuck): Live Activity / recording / screen-sharing pills (like the blue stack pill) can't be
kept visible while anything is hidden. Hiding is per app, not per item.

## Optional
Give Tuck Accessibility (System Settings > Privacy & Security > Accessibility) and the list becomes exact
(otherwise it guesses which running apps have an item).

## Build
`./build.sh`, then copy `build/Tuck.app` to `/Applications` (never ~/Applications).
