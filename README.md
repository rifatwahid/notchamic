<div align="center">

<img src="docs/images/notchamic-logo.svg" alt="" width="112">

# Notchamic

**Put your Mac's notch or Dynamic Island to work.**

Rest the pointer on it for your music, next meeting, AI limits, notes and tools. Move away and it's gone.

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-7C5CFF?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/rifatwahid/notchamic/releases/latest/download/Notchamic.dmg)
[![Try it in your browser](https://img.shields.io/badge/Try_it_in_your_browser-1A1232?style=for-the-badge)](https://rifatwahid.github.io/notchamic/#try)

[![Latest release](https://img.shields.io/github/v/release/rifatwahid/notchamic?label=release&color=7C5CFF)](https://github.com/rifatwahid/notchamic/releases/latest)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-7C5CFF)
![Apple silicon and Intel](https://img.shields.io/badge/Mac-Apple_silicon_%26_Intel-7C5CFF)
![Made with Swift](https://img.shields.io/badge/made_with-Swift-7C5CFF)
[![License: MIT](https://img.shields.io/badge/license-MIT-7C5CFF)](LICENSE)

<a href="https://rifatwahid.github.io/notchamic/#try">
<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/notchamic-demo-1.0.1-still.jpg">
  <img src="docs/images/notchamic-demo-1.0.1.webp" alt="Animation: the island opens into a dashboard, starts a focus timer, shows AI limits, tools and the clipboard, drops alerts, takes a file and turns into a notch" width="100%">
</picture>
</a>

**What does your Mac have?** Pick one and play with Notchamic in your browser.

<a href="https://rifatwahid.github.io/notchamic/?mac=island#try"><img src="docs/images/try-island.webp" alt="Try it on a Mac with a Dynamic Island" width="30%"></a>
<a href="https://rifatwahid.github.io/notchamic/?mac=notch#try"><img src="docs/images/try-notch.webp" alt="Try it on a Mac with a notch" width="30%"></a>
<a href="https://rifatwahid.github.io/notchamic/?mac=none#try"><img src="docs/images/try-none.webp" alt="Try it on a Mac with neither" width="30%"></a>

<sub>The animation and the simulator use made-up data. [Screenshots of the real app](#screenshots) are below.</sub>

[What it does](#what-it-does) · [Screenshots](#screenshots) · [Install](#install) · [Using it](#using-it) · [Permissions](#permissions) · [Help](#help) · [Build](#build-it-yourself)

</div>

- **Free and open source.** No account, no subscription, and nothing about you is shared unless you say yes.
- **No permission needed to start.** macOS only asks when you turn on something that needs one.
- **Native.** Written in Swift, with no web view and nothing else to install.
- **Compact.** Only cards with something to show appear, on glass you can make as clear as you like.
- **For every Mac screen.** Notch, Dynamic Island, or neither.

## What it does

### At a glance

| Card | What it shows |
|---|---|
| 🎵 **Music** | Cover, title, progress and controls for whatever is playing: any website in any browser, live streams, Spotify, Apple Music, podcasts and more |
| 📅 **Next meeting** | What's next and how long until it starts, with a Join button when the event has a link |
| ✨ **AI limits** | Claude's five-hour and weekly limits, plus tokens per day and per model for Claude Code and Codex |
| 📝 **Quick note** | One note that is always there and saves itself |
| ⏱️ **Focus timer** | Rounds of 15 to 90 minutes, 5 minutes of break, and a 15-minute break after every fourth round |

Cards without anything to show hide by themselves, and Settings can turn any of them off. While the note and the timer are
not in use, they are two small buttons.

### When something needs you

| Alert | When |
|---|---|
| 🤖 **Claude Code** | It's done, or waiting for your answer. Click the alert to open Claude |
| 🔌 **Power** | The charger is connected or removed, or the battery falls to 20, 10 or 5% |
| 🎧 **Bluetooth** | Headphones and other devices connect or leave, with their battery if they report it |

They fold away by themselves. Rest the pointer on one to keep it. Each kind has its own switch in Settings.

### Tools

| Tool | What it does |
|---|---|
| 📋 **Clipboard history** | Your last 60 copies, with search and pins. Skips what password managers mark as secret |
| 📥 **File tray** | Drop files or links on the notch, then drag them out or AirDrop them later |
| ⬇️ **Recent downloads** | Your newest downloads, next to the clipboard |
| 🔍 **Text from the screen** | Select an area and copy the words in it |
| 🎨 **Quick actions** | Screenshot, colour picker, keep awake, dark mode, mute and display sleep |
| ✅ **Reminders and clocks** | Tick off, add and rename reminders, and see the time in any city |
| 📊 **System** | CPU, memory, disk and network, and the batteries of your Bluetooth devices |

### A tidy menu bar

macOS 27 tucks away the icons that don't fit by itself, behind its « button. Notchamic can hide icons too, and lets you
choose which ones. It is off until you turn it on in Settings.

## Screenshots

The real app, filled with sample content. Click a picture to see it larger.

### Everything at once

Music, your next meeting, AI usage, a quick note and the focus timer, around a Dynamic Island.

<img src="docs/images/app2-dashboard.webp" alt="The dashboard around a Dynamic Island, with music, next meeting, AI usage, a note and a focus timer" width="100%">

### Only what you use

On a notch, with nothing in the calendar and no note yet: fewer cards, and a narrower panel. On a screen without either, it hangs from the top edge.

<img src="docs/images/app2-compact-notch.webp" alt="A narrower dashboard hanging from a notch, with music, AI usage and buttons for a new note and the timer" width="100%">

### AI limits

How much of your Claude and Codex limits is used, with tokens per day and per model.

<img src="docs/images/app2-ai-limits.webp" alt="Claude and Codex limits as bars, tokens per day and models" width="100%">

### Tools

System load, quick actions, reminders, world clocks and the batteries of your devices.

<img src="docs/images/app2-tools.webp" alt="System meters, quick actions, reminders, world clocks and device batteries" width="100%">

### Clipboard and downloads

Search what you copied, pin what you need often, and find what you just downloaded.

<img src="docs/images/app2-clipboard-downloads.webp" alt="A searchable list of copied text next to recent downloads" width="100%">

### File tray

Drop files and links here, then drag them out or AirDrop them all.

<img src="docs/images/app2-file-tray.webp" alt="Files and a link waiting in the tray" width="100%">

### Alerts

They drop out of the notch and fold away by themselves.

<img src="docs/images/app2-alerts.webp" alt="Three alerts: Claude needs you, charger connected, and AirPods Pro connected" width="100%">

## Install

**With [Homebrew](https://brew.sh)**, which opens right away:

```bash
brew install --cask rifatwahid/tap/notchamic
```

**Or by hand:** [download Notchamic.dmg](https://github.com/rifatwahid/notchamic/releases/latest/download/Notchamic.dmg), open it
and drag Notchamic onto Applications. Then allow it once, because macOS blocks the first start:

1. **Open Notchamic, and click Done** in the warning. Don't click *Move to Trash*, even though that button is blue.
2. Go to **System Settings → Privacy & Security** and scroll down to **Security**. Click **Open Anyway** next to Notchamic, and
   confirm with your password or Touch ID. The button only appears after step 1.

<img src="docs/images/first-start.webp" alt="First click Done in the warning, not Move to Trash. Then click Open Anyway in System Settings, under Privacy & Security." width="100%">

Either way, **look for it at the top of your screen.** Notchamic has no Dock or menu bar icon at first: rest the pointer on the notch.

<details>
<summary><b>Why does macOS block it?</b></summary>

Apple only lets apps start right away when their developer pays for a yearly membership and has every version checked by Apple
("notarized"). Notchamic is free and isn't notarized, so macOS can't tell you who made it. The code is all here, and you can
[build it yourself](#build-it-yourself). Homebrew compares the download with the checksum in
[this file](https://github.com/rifatwahid/homebrew-tap/blob/main/Casks/notchamic.rb), and then removes the block, for Notchamic only.
Updates from inside the app are checked with a signature of their own and don't need this again. Replacing the app by hand does.

</details>

| | Homebrew | By hand |
|---|---|---|
| **Update** | In the app, or `brew upgrade --cask notchamic` | In the app |
| **Remove** | `brew uninstall --cask notchamic` | Quit it and delete the app |

**Updates:** Notchamic looks twice a day for a new version and tells you in the notch. Click the message, or **Update** at the top of the open notch, then **Install Update**.
Settings shows the installed version, a button to look right away, and a switch to turn the check off. Versions before 1.0.2 can't do this yet,
so replace those once by hand or with Homebrew.

Your settings and notes stay in both cases. `brew uninstall --zap --cask notchamic` removes those too.

> [!NOTE]
> Developed on macOS 27 with a Dynamic Island. The notch and plain-screen layouts were checked by simulating them.
> Older macOS versions and Intel Macs have not been tried yet, so please
> [tell me how it goes](https://github.com/rifatwahid/notchamic/issues) on yours.

## Using it

| Do this | To |
|---|---|
| Rest the pointer on the notch, or press <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>N</kbd> | Open the dashboard |
| Drop a file on the notch | Put it in the file tray |
| Click a city, or **+** next to Time | Change, remove or add a clock |
| Click **25 min** under the timer | Change the length of a focus round |
| Click a reminder's title | Rename it. Press Return to save |
| Click the gear, or open Notchamic again | Settings, with Quit at the bottom |

In Settings you can choose the cards, how see-through the panel is, the alerts, opening on hover, the shortcut, starting at
login, and an icon in the menu bar.

**With "Hide menu bar icons with Notchamic" on:**

| Do this | To |
|---|---|
| <kbd>⌘</kbd>-drag a menu bar icon to the left of the `┃` divider | Tuck it away |
| Click the Notchamic icon | See the tucked-away icons, then click or right-click one to use it |
| <kbd>⌥</kbd>-click the Notchamic icon | Show them in the menu bar again, or hide them |

## Permissions

**None to start.** Music, covers, AI limits, notes, the timer, the clipboard, the file tray, alerts and dark mode work
without any permission. Only these ask, and only after you click them:

| Click this | macOS asks for |
|---|---|
| **Next meeting** in Settings | Calendar |
| **Add reminder** on the Tools page | Reminders |
| **Show them here** under Recent downloads | Downloads folder |
| **Capture** or **Copy text** on the Tools page | Screen Recording |
| **Hide menu bar icons with Notchamic** in Settings | Accessibility, to find and click the icons |

### Privacy

Notchamic has no account. By itself it goes online for one thing only: twice a day it reads the version number
of the newest release from its website on GitHub, and you can turn that off in Settings. (After **Connect**, see
[Help](#help), it also loads covers from the picture servers of Spotify and YouTube.) Notes, clips and settings stay on your Mac.
Claude Code and Codex logs are read there to add up usage, and never sent.

**Anonymous statistics** are off unless you turn them on in Settings, which also shows exactly what your Mac would send, once
a day: the versions of Notchamic and macOS, Apple silicon or Intel, the kind of screen, and if it is the
first time this month. There is no ID in it. The service only adds it to a few sums and stores no IP addresses. It runs at
Cloudflare, which sees your IP address when you connect, like that of any website visitor. You can read
[what is sent](Sources/Notchamic/Statistics.swift) and [what is kept](statistics/src/worker.js), and turn it off in Settings.

The clipboard history is kept in memory only and can be turned off in Settings. Pinned entries are saved on your Mac,
unencrypted, so don't pin passwords.

## Help

<details>
<summary><b>The music card asks me to connect my music app</b></summary>

macOS normally tells Notchamic what is playing in any app. If your version of macOS doesn't, Notchamic has to ask the app
itself. Click **Connect**, and macOS asks if Notchamic may control it. That works with Spotify, Apple Music, and YouTube
in Safari, Chrome, Edge, Brave, Opera, Vivaldi, Arc or Orion. For the cover and progress of YouTube, also turn on **View → Developer → Allow JavaScript
from Apple Events** in the browser (in Safari and Orion: **Develop**).

A track that was paused more than an hour ago disappears from the dashboard.

</details>

<details>
<summary><b>The Claude percentages are old or missing</b></summary>

They are the real ones, as the Claude desktop app last saw them, and Notchamic shows how old they are. Open the usage
page in Claude to update them. Without that app the limit is an estimate from your own busiest five hours or a
community figure for your plan.

Codex limits show up only when Codex has logged them. The Gemini app keeps no usage figures on the Mac, so you only
see whether it is running.

</details>

<details>
<summary><b>Claude finished, but there was no alert</b></summary>

Turns shorter than 8 seconds are not announced, and neither is a finished desktop session while Claude is in front.
Notchamic reads `~/.claude/sessions` and adds nothing to Claude's settings.

</details>

<details>
<summary><b>I can't find Notchamic after opening it</b></summary>

It has no window and no icon at first. Rest the pointer on the notch, or on the middle of the top edge if your screen has
neither. To get an icon, open Notchamic again and turn on **Show Notchamic in the menu bar**.

</details>

<details>
<summary><b>My menu bar icons don't hide</b></summary>

Turn on **Hide menu bar icons with Notchamic** in Settings. Then check that Accessibility is on for Notchamic, and that the
icons are to the **left** of the `┃` divider. The divider
stays visible until there is something to hide.

</details>

<details>
<summary><b>What is the « button in my menu bar?</b></summary>

macOS 27 shows it by itself when icons are hidden or do not fit. It is not part of Notchamic.

</details>

Something else? [Open an issue](https://github.com/rifatwahid/notchamic/issues) with your Mac model and macOS version.

## Build it yourself

Needs only the Command Line Tools (`xcode-select --install`).

```bash
scripts/build.sh            # build/Notchamic.app, for this Mac
open build/Notchamic.app
scripts/package.sh          # dist/Notchamic.dmg, for Apple silicon and Intel
```

macOS ties privacy grants to the signature. Without a certificate the app is signed ad-hoc, and you have
to grant again after every build. To avoid that, create a self-signed *code signing* certificate named
`Notchamic Dev` in Keychain Access; `scripts/build.sh` finds it by itself.

To check the layout for another kind of screen:

```bash
open build/Notchamic.app --args -simulateDisplay notch    # or island, or none
build/Notchamic.app/Contents/MacOS/Notchamic --check-displays
```

What is playing and the switch for dark mode come from private macOS frameworks, and Claude's sessions and limits from
files that Anthropic does not document. An update of either may break those parts.

<details>
<summary><b>How it works</b></summary>

- None of this runs unless **Hide menu bar icons with Notchamic** is on.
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

Updates are installed by [Sparkle](https://sparkle-project.org). It runs in a small app of its own inside Notchamic, because
it needs a weaker protection against foreign code than an app with your permissions should have. The feed and every
download are signed with a key that only the maintainer has, and anything else is refused.

A build with `DEBUG_HOOKS=1 scripts/build.sh` adds a log and hooks for testing (`DebugLog.swift`, `DebugHooks.swift`).
Released builds have none of that, because it would let other programs see and steer the app.

</details>

## License

[MIT](LICENSE) © Rifat Wahid Alif. Updates use [Sparkle](https://github.com/sparkle-project/Sparkle), also under the MIT license. If Notchamic is useful to you, a ⭐ helps others find it.
