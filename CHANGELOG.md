# What's new

## 1.0.5

### New
- **Music from any website.** The music card now shows whatever macOS shows in Control Center, from any site and any browser, still without a permission. New are live streams such as web radio and Twitch, private windows in Safari and Orion, and pages without a title.
- Buttons that a site doesn't offer are greyed out, as macOS does it. Without a cover you see the app's icon.
- **An Update button in the open notch.** It stays there, on every page, until you have the newest version.
- **You hear about updates sooner.** Notchamic now looks twice a day instead of once.
- Settings shows the installed version next to the update button, and when it last looked for a new one.

### Fixed
- On older macOS versions the music card could stay empty. Notchamic now asks those versions directly, without "Connect".
- The message about a new version could go unnoticed, because it also came while the Mac was locked or nobody was there. It now waits until you use your Mac, and stays longer.
- On smaller screens, the last line of Settings was cut off.

## 1.0.4

### New
- **Anonymous statistics, only if you turn them on.** With the new switch in Settings, your Mac is counted once a day, so I can see how many people use Notchamic and on which Macs. Settings shows exactly what is sent: the versions of Notchamic and macOS, the processor, the kind of screen, and if it is the first time this month. No name, no ID, nothing you do.

### Fixed
- The Settings window fits on smaller screens: the **Quit Notchamic** button always stays visible, and only the settings above it scroll.

## 1.0.3

### New
- **No permission questions at the start.** Notchamic opens and shows its dashboard without asking for anything. macOS only asks after you click something that needs it: your calendar, reminders, the Downloads folder, screenshots, or hiding menu bar icons.
- **Music from any app.** Safari, podcasts and video players too, with cover and controls, and without "wants to control" questions.
- Bluetooth alerts and dark mode no longer need a permission.
- Covers come from macOS itself instead of the internet.

### Changed
- Hiding menu bar icons is off for new users on every macOS. If you use it already, it stays on.

## 1.0.2

### New
- **Updates from the app.** Notchamic looks once a day for a new version and tells you in the notch. Click it to see what's new and update. Settings has a button to check right away, and a switch to turn the daily check off.
- Settings tells you when Calendar or Reminders access was refused, and where to change it.

### Fixed
- Turning off the clipboard history also removes what it had collected. Pinned entries stay.
- A garbled sentence about Screen Recording in Settings.

## 1.0.1

### New
- **See-through panel.** Dark glass instead of black, with a slider in Settings.
- **Only what you use.** Cards without anything to show hide, and the panel gets narrower. Settings can turn cards off.
- **Clipboard and recent downloads on one page**, and device batteries on the Tools page.
- **Edit everything:** clocks for any city, the length of a focus round, and the titles of reminders.
- **No menu bar icon at first.** Settings can bring it back. Rest the pointer on the notch to open Notchamic.
- **Hiding menu bar icons is a switch now.** It is off from macOS 27, which tucks icons away by itself, and on before that.

### Fixed
- Play, next and seek now reach the YouTube tab that is on the card, also with several tabs open.
- An open but idle music app no longer hides a paused song.
- ⌘C, ⌘V and ⌘Z work in the note and the search field.
- A file dragged onto the notch always opens the file tray.
- The AI page fits when Codex reports its limits.
- Clicks beside the panel reach what is there, and close it.

### Security
- Other programs can no longer load code into Notchamic and use its permissions.
- Covers are only loaded from the picture servers of Spotify and YouTube, and only real YouTube pages are read.
- The Join button no longer accepts lookalike meeting addresses.
- The clipboard history can be turned off.

### Removed
- Window layouts, the camera mirror and the AI app shortcuts.

## 1.0.0

The first version.
