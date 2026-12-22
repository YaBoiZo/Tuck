<p align="center"><img src="icon/AppIcon-1024.png" width="128" alt="Tuck icon"></p>

<h1 align="center">Tuck</h1>

<p align="center">Hide the menu bar icons you don't use. One switch per app.</p>

<p align="center"><img src="docs/panel.png" width="420" alt="Tuck panel with a switch for each menu bar app"></p>

[Watch the launch video](promo/Tuck-launch.mp4)

## What it does

- **One switch per app:** click the thin chevron at the far left of your icons and flip a switch. Changes are instant and saved.
- **Peek:** ⌃⌥Space shows everything for 30 seconds. Press it again to tuck it back. You can change the shortcut in the panel, and ⌥-clicking the chevron does the same thing.
- **New apps start hidden:** nothing shows up unless you switch it on.
- **Opens at login:** if you want it to.
- **Easy to undo:** quit Tuck and every icon comes back.

## Install

Needs macOS 27 on Apple silicon and the Xcode command line tools (`xcode-select --install`).

```bash
git clone https://github.com/YaBoiZo/Tuck.git
cd Tuck
./build.sh
cp -R build/Tuck.app /Applications/
open /Applications/Tuck.app
```

Optional: turn on Tuck in System Settings > Privacy & Security > Accessibility. That makes the app list exact. Without it, Tuck guesses which running apps have a menu bar icon.

Can't find the chevron? Open Tuck again and the list pops up.

## How it hides

macOS 27 draws all menu bar items in MenuBarAgent. Tuck uses the system's own menu bar allowlist (`MBAssessmentModeAssertion` in the private MenuBarClientCore framework), so only allowed apps and Apple items are drawn. There are no ⌘-drags, spacer items or polling.

Because that framework is private, a macOS update could break it.

Apple item numbers (tested on 27.3): 0 battery, 1 bluetooth, 2 clock, 3 display, 4 keyboard, 5 sound, 6 Wi-Fi, 7-8 Control Center, 9 screen mirroring.

## Limits

These come from macOS, not Tuck:

- Live Activity, recording and screen-sharing pills can't stay visible while anything is hidden.
- Hiding is per app, not per icon.

## License

[MIT](LICENSE)
