<p align="center">
  <img src="docs/logo.png" width="128" height="128" alt="Alarming's icon: a white alarm clock with cat ears for bells, against a starry night sky">
</p>

<h1 align="center">Alarming</h1>

<p align="center">
  <strong>An iPhone alarm clock whose snoozes get shorter.</strong><br>
  Choose when it first rings and how each snooze shrinks, and see when you will actually be up.
</p>

<p align="center">
  <a href="https://github.com/cwlsn/alarming/actions/workflows/test.yml"><img src="https://github.com/cwlsn/alarming/actions/workflows/test.yml/badge.svg" alt="Tests"></a><br>
  <sub>iOS 26.1 or later · Swift 6 · <a href="LICENSE">MIT license</a></sub>
</p>

<p align="center">
  <img src="docs/screenshots/list.png" width="240" alt="The alarm list: a glass card for each alarm over a night sky, with when it leaves you up and its snoozes drawn as shrinking bars">
  <img src="docs/screenshots/editor.png" width="240" alt="The alarm editor: a wake-up graph above snooze styles, first snooze length and number of snoozes">
  <img src="docs/screenshots/editor-light.png" width="240" alt="The alarm editor in light mode">
</p>

Most alarms snooze for the same length every time, so "five more minutes" quietly becomes an hour. Alarming makes each snooze shorter than the one before, and before you go to sleep it shows the time you will really be out of bed.

## What it does

- **Rings through Silent mode and Focus**, using Apple's AlarmKit.
- **Snooze styles**: Linear (every snooze the same), Subtract (minutes shorter each time), Divide (a fraction of the one before) or Off. Uneven divisions round up to the next minute, and snoozes shorter than a minute end the chain.
- **Wake-up graph**: the time of each ring, climbing to when you will be up. Drag across it to read a ring.
- **Quick add**: type `7:30 weekdays gym` or `in 20m nap`. Typed alarms without days are self-destructing.
- **Self-destructing alarms**: ring once without snooze and delete themselves when stopped. **No repeat** alarms stay in the list, turned off.
- **Day groups**: your own sets of days, beside Daily, Weekdays and Weekends.
- **Widgets**: the next alarm on the Home Screen and Lock Screen, a Live Activity while snoozing, and a Control Center button that opens the app.
- **Private**: no account, no network code, no analytics. Alarms stay on the phone.

New alarms start at 15 minutes, minus 5 each time, for 2 snoozes, and then repeat your last choice.

<table>
  <tr>
    <td align="center" valign="top" width="25%"><img src="docs/screenshots/quick-add.png" width="180" alt="Typing gym 7:30am weekdays into the quick add field"><br><b>Quick add</b><br><sub>Just type <code>7:30 gym</code></sub></td>
    <td align="center" valign="top" width="25%"><img src="docs/screenshots/self-destructing.png" width="180" alt="A self-destructing alarm in the editor"><br><b>Self-destructing</b><br><sub>Rings once, then goes</sub></td>
    <td align="center" valign="top" width="25%"><img src="docs/screenshots/day-groups.png" width="180" alt="Editing day groups"><br><b>Day groups</b><br><sub>Your own sets of days</sub></td>
    <td align="center" valign="top" width="25%"><img src="docs/screenshots/sounds.png" width="180" alt="The sound menu"><br><b>Sounds</b><br><sub>Eight wake-up tones</sub></td>
  </tr>
</table>

## Build

You need Xcode 27, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and an iPhone on iOS 26.1 or later.

```sh
brew install xcodegen
xcodegen generate
open Alarming.xcodeproj
```

The Xcode project is generated and not committed, so run `xcodegen generate` after changing `project.yml` or adding a file.

To run on a phone, create `Config/Local.xcconfig` (git ignores it) with your team and a prefix of your own:

```
DEVELOPMENT_TEAM = XXXXXXXXXX
BUNDLE_PREFIX = com.example
```

A free developer account works, with Apple's limit of three such apps on one phone at a time.

## Test

```sh
cd Core && swift test
xcodebuild test -project Alarming.xcodeproj -scheme Alarming -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max'
swiftlint lint --strict
```

Lint needs SwiftLint (`brew install swiftlint`). CI uses version 0.65.1, so another version may disagree with it. The rules are in `.swiftlint.yml`, and no file may pass 1,000 lines.

`Core` tests cover the rules: snooze lengths, scheduling, clock changes, storage, typed entries and what the widget shows. The UI tests drive the app against a stand-in for AlarmKit (the iOS 27 simulator refuses alarm permission), so they never set a real alarm.

Check these by hand on a phone before a release:

- With the phone locked, an alarm rings, Snooze works, and the last ring is visible, audible and ends with **I'm up** or **Stop**.
- The Live Activity counts down while snoozing, and **End** cancels the snooze.
- The Home Screen and Lock Screen widgets follow a change, and the Control Center button opens the app.

After a change to how the app looks, run `Scripts/screenshots.sh` to refresh the logo and screenshots in this README and the [App Store screenshots](docs/app-store/listing.md#screenshots). It runs the UI tests on a fresh iPhone 18 Pro Max simulator with a clean status bar and keeps the screens they capture.

## Contributing

Changes reach GitHub through [no-mistakes](https://github.com/kunchenguid/no-mistakes), which reviews and tests each branch before opening its pull request. Install it, run `no-mistakes init` once, then `git push no-mistakes <branch>`. From a fork, keep `origin` pointed at this repository and run `no-mistakes init --fork-url <your fork>` instead. Its settings are in `.no-mistakes.yaml`.

GitHub Actions runs Lint, Core tests and UI tests on every pull request. A change to only Markdown, `docs` or the license skips the two macOS jobs.

## How it is laid out

| Folder | Contents |
|---|---|
| `Core` | Swift package with every rule and no UI. Knows AlarmKit only through the `AlarmClient` protocol. |
| `App` | SwiftUI screens |
| `Shared` | Built into the app and the widget extension: AlarmKit client, alarm buttons, shared colors and symbol, and the privacy manifest |
| `Widget` | Live Activity, widgets and Control Center button |
| `Resources` | App icon, accent color, the eight tones and the Arbutus Slab title font (SIL Open Font License, in `Fonts/OFL.txt`) |
| `Config` | Build settings. `Local.xcconfig` sets your own team and bundle prefix. |
| `UITests` | UI tests, run with `-uiTesting` |
| `Scripts` | Generate the icon, the symbol, the tones and the README images. Each file's first lines show how to run it. |
| `docs` | README images, [what AlarmKit does on a real phone](docs/alarmkit-findings.md), and the [App Store listing](docs/app-store/listing.md) with its screenshots |

### Decisions worth knowing

- **A snooze is a new alarm.** Tapping Snooze schedules the next ring as a countdown and only then stops the current one, so a failure leaves the alarm ringing.
- **Each ring carries a copy of its alarm.** A snooze never needs the saved file, which may be locked before the first unlock after a restart.
- **The last ring after a snooze has two buttons.** With only Stop, iOS 27.2 shows nothing at all. Apps cannot hide, rename or restyle Stop.
- **An unreadable file is never treated as empty,** so alarms are not cancelled by mistake.
- **The widget reads a copy** of the alarms that will ring, from an app group. A self-destructing alarm leaves it once it rings. While you snooze, it shows the next regular alarm.

## Known limits

- Accessibility > Touch > Prefer Single-Touch Actions replaces iOS's slide-to-stop. Apps cannot set it.
- The interface is in English only.

## License

[MIT](LICENSE)
