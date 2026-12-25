<div align="center">

<img src="docs/images/notchamic-logo.svg" alt="" width="96">

# Notchamic

**A native dashboard for your Mac's notch or Dynamic Island.**

[![Latest release](https://img.shields.io/github/v/release/rifatwahid/notchamic?label=release&color=7C5CFF)](https://github.com/rifatwahid/notchamic/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-7C5CFF)](LICENSE)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-informational)

[Website](https://rifatwahid.github.io/notchamic/) · [Install](#install) · [Using it](#using-it) · [Alerts](#alerts) · [Privacy](#privacy) · [Build](#build-it-yourself)

<img src="docs/images/dashboard-island.png" alt="The dashboard around a Dynamic Island: music, next meeting, AI usage, a note and a focus timer" width="820">

</div>

Rest the pointer on the notch or island and it opens. Move away and it is gone.

## Features

- **Music:** what is playing in Spotify, Apple Music or YouTube, with cover, progress and controls.
- **AI usage:** Claude's five-hour and weekly limits, and tokens per day and model for Claude Code and Codex.
- **Alerts:** when Claude Code is done or needs you, for the charger and a low battery, and for Bluetooth devices.
- **Your day:** the next meeting, reminders, a quick note, a focus timer and world clocks.
- **Tools:** clipboard history, a file tray, window layouts, text from the screen, a colour picker and a camera mirror.
- **Menu bar:** hides the icons that the notch would swallow, and keeps them one click away.

| Dynamic Island | Notch |
|:---:|:---:|
| <img src="docs/images/dashboard-island.png" alt="The dashboard floating around a Dynamic Island" width="400"> | <img src="docs/images/dashboard-notch.png" alt="The dashboard hanging from a notch" width="400"> |

The red outline marks the camera. On a screen without either, the dashboard hangs from the top edge.

## Install

1. Download `Notchamic-<version>.dmg` from the [latest release](https://github.com/rifatwahid/notchamic/releases/latest).
2. Open it and drag **Notchamic** onto **Applications**.
3. Open Notchamic. macOS stops it the first time, because the app is not notarized by Apple.
   Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.
4. Grant **Accessibility** when asked. Notchamic needs it to find and click menu bar icons.

Everything else is optional, and macOS asks when it is first used: Bluetooth, Calendar, Reminders,
Camera, Downloads, and Automation for your music apps. Screen Recording is only for live icon pictures.

**Update:** quit Notchamic and replace the app in Applications with the new one.
**Remove:** quit it and delete the app.

### What it runs on

| | |
|---|---|
| macOS | 14 or later. Developed on macOS 27; older versions have not been tried |
| Dynamic Island | Developed and tested on a MacBook Pro with one |
| Notch | Earlier versions were developed on a MacBook Pro with a notch. This version's layout was checked by simulating one |
| No notch | Layout checked by simulating it |
| Processor | Apple silicon. The Intel version is built but has not been tried |

Something wrong on your Mac? Please open an issue with your model and macOS version.

## Using it

1. Hold ⌘ and drag icons to the **left** of the `┃` divider.
2. Click the Notchamic icon (or press ⌃⌥N) to open the tray.
3. Click a tray icon to use it, right-click for its secondary menu.
4. ⌥-click the Notchamic icon to expand hidden icons in the menu bar instead.
5. Right-click the Notchamic icon for Settings and Quit.

## Notch dashboard

Rest the pointer on the notch. Pages: Dashboard (music, next meeting, AI usage, note, timer),
AI usage, Tools, Extras (window layouts, device batteries, downloads), Clipboard, File tray, Mirror.

- **AI usage** reads Claude Code's logs in `~/.claude/projects` and Codex's in `~/.codex/sessions`.
  Claude's five-hour and weekly percentages are the real ones, as the Claude desktop app last saw them
  (`plan-usage-history.json`), with their age. Opening the usage card in Claude updates them. Without
  that app the limit is an estimate (your own peak five-hour window, or a community plan figure).
  Codex limit bars appear only when Codex has logged rate-limit data. The Gemini app stores no usage
  figures on the Mac, so only whether it is running is shown.
- **YouTube Music** is read from its tab or web app in Chrome, Canary, Brave, Edge or Orion. Turn on
  *View > Developer > Allow JavaScript from Apple Events* in that browser for artwork and progress
  (in Orion: *Develop > Allow JavaScript from Apple Events*). Orion also works without it:
  title, position and seeking then come from macOS's own now-playing info.

## Alerts

![An alert below the camera: Claude needs you](docs/images/alert.png)

A short message drops out of the notch when the charger is connected or removed, the battery is low,
a Bluetooth device connects or leaves, or a Claude Code session is done or needs you. Each kind can be
turned off in Settings. Rest the pointer on an alert to keep it; click a Claude one to open Claude.

- Claude sessions are read from `~/.claude/sessions`. Nothing is added to Claude's settings. Turns
  shorter than 8 seconds are not announced, nor is a finished desktop session while Claude is in front.
- Bluetooth alerts need the Bluetooth permission, which macOS asks for at the first start.

## Privacy

Notchamic has no account and collects nothing. It goes online only to load the cover picture of the
song that is playing, from the address that the music app or YouTube gives. Notes, clips and settings
stay on your Mac. Claude Code and Codex logs are read there to add up usage, and never sent.

## How it works

- The divider is a status item. Up to macOS 26, collapsing stretches it to 10 000 pt, which pushes every
  icon to its left off the screen. macOS 27 ignores a divider that wide, so there it becomes just too wide
  for the free space. macOS then leaves it out, with every icon to its left, and shows its own `«` button.
- Apps on macOS 27 no longer list an icon that is left out. `MenuBarAgent`, which draws the menu bar, keeps
  a place for it that tells which app owns it.
- Icons are found through the Accessibility API (`AXExtrasMenuBar` of each running app).
  Anything whose frame is left of the visible area (collapsed away, off-screen, or
  behind the notch) is shown in the tray.
- With Screen Recording, each hidden icon is photographed with ScreenCaptureKit.
  Without it the tray shows the owning app's icon.
- Clicking a tray icon briefly re-opens the bar, presses the real item with
  `AXPress` (falling back to a synthetic click), and folds the bar back afterwards.

`build/Notchamic.app/Contents/MacOS/Notchamic --dump` prints what the scanner sees.
Launch it through `open -n build/Notchamic.app --args --dump /tmp/out.txt` so the
permissions of the app, not of your terminal, are used.

## Build it yourself

Needs only the Command Line Tools (`xcode-select --install`).

```bash
scripts/build.sh            # build/Notchamic.app, for this Mac
open build/Notchamic.app
scripts/package.sh          # dist/Notchamic-<version>.dmg, for Apple silicon and Intel
```

macOS ties privacy grants to the signature. Without a certificate the app is signed ad-hoc, and you have
to grant again after every build. To avoid that, create a self-signed *code signing* certificate named
`Notchamic Dev` in Keychain Access; `scripts/build.sh` finds it by itself.

To check the layout for another kind of screen:

```bash
open build/Notchamic.app --args -simulateDisplay notch    # or island, or none
build/Notchamic.app/Contents/MacOS/Notchamic --check-displays
```

Now-playing details for Orion come from a private macOS framework, and Claude's sessions and limits from
files that Anthropic does not document. An update of either may break those parts.

## License

[MIT](LICENSE)
