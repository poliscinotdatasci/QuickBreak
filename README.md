# QuickBreak

<p align="center">
  <a href="https://github.com/poliscinotdatasci/QuickBreak/releases/latest"><img src=".github/download-dmg.svg" alt="⬇ 下载 DMG · Download for Mac" width="250"></a>
  <br>
  <sub>Apple silicon: macOS 11 or later · Intel: macOS 13 or later · English and Chinese</sub>
</p>

English | [中文](README.zh-CN.md)

A Mac menu-bar app for people who sit at a computer all day. It makes you get up and move, and uses the camera to check that you really did. It also reminds you to drink water and scores each work day.

![The work report, with made-up sample data](docs/report-en.jpg)

<sub>The work report window, showing made-up sample data.</sub>

## Features

**Stretch breaks**
- After 50 minutes of work, a full-screen break page opens. Time counts only while you are using the computer, and being away for 5 minutes counts as a break.
- Each break has four moves, one each for the neck, shoulders, lower back and legs, drawn at random from 17 so you rarely get the same set twice. Lines drawn on your body show whether you are being tracked.
- The screen unlocks as soon as you finish. If you'd rather not do the moves, it unlocks by itself after 5 minutes, with no effect on your score.
- It leaves you alone while the camera or microphone is in use (in a meeting, for example), and during its own Do Not Disturb or a macOS Focus mode.

**Water**
- It estimates from your body weight how much to drink while at the computer, and shows a small reminder in the corner. One click logs a cup. Not thirsty? Ignore it: it goes away by itself after a minute.

**Work report**
- Every 10 seconds it records the app in use. From that it works out effective hours, efficiency, focus blocks and a score out of 100, with a history of every day.
- You decide which apps and sites count as work.

## Install

1. Download the DMG, open it, and drag QuickBreak into Applications.
2. Open it from Applications. **macOS will block it the first time**, because the app has no paid Apple developer signature. If you trust it:
   1. Click Done in the message.
   2. Open System Settings → Privacy & Security, scroll down to QuickBreak, click Open Anyway, and enter your Mac password.
3. Choose your language, fill in your weight in the settings window, and click Save. You can change the language later in Settings….
4. Click 🧍 in the menu bar → Take a Break Now to try it. Tracking works better when you stand far enough back for the camera to see your knees.

If you can't find the menu-bar icon (it may be hidden behind the notch), open QuickBreak again and its settings window appears.

If you would rather not run a downloaded app, you can [build it yourself](#build-it-yourself).

## Permissions

| Permission | Used for | If you decline |
|---|---|---|
| Camera | Recognizing the moves while a break page is open | Break pages still open, and unlock after 5 minutes |
| Controlling the browser (Edge, Chrome, Safari) | Reading the domain of the current tab | The report can't tell sites apart, and browser time counts as neutral |

## Privacy

- No account, no server, and the app makes no network connections. All records stay on your Mac in `~/Library/Application Support/QuickBreak/`.
- The camera is used only while a break page is open, and no images are saved.
- For browsers, only the domain is recorded (such as `github.com`), never the full address or page title. In Settings you can turn off site recording, or work recording altogether.

## Customize

Common options are under Settings… in the menu. The rest are in two files in the data folder (menu → Open Data Folder):

- **`config.json`**: number of squats, hold times, auto-unlock time, cup size, how long the water reminder stays (`waterShowSec`) and so on. Click Reload Settings File after editing.
- **`rules.json`**: which apps and sites count as deep work, shallow work, neutral or distraction. Reopen the report after editing.
  - `videoPenalty`: the discount for work done with a video playing, 0.6 by default. Set it to 1.0 if you like having a video on and don't want to lose points for it.
  - `companionHosts`: video sites you keep beside your work, such as `["youtube.com"]`. Clicking into one counts as work if you were working within 5 minutes of it.

<details><summary>How the score works</summary>

- **Effective time** = time × weight. Deep work 1.0, shallow work (email, chat, meetings) 0.6, neutral 0.2, distraction 0.
- A minute with more than 4 switches between apps or sites counts for 80%. Time stops after 3 minutes without input, or 8 minutes in a PDF reader.
- **Time points (70)**: effective time ÷ daily goal (5 hours by default).
- **Focus points (30)**: 6 points for each block of at least 25 minutes of deep work, up to 5 blocks.

</details>

## Uninstall

1. In Settings…, untick Start at login and save, then quit from the menu.
2. Delete QuickBreak from Applications.
3. To remove your records too, delete `~/Library/Application Support/QuickBreak`.

## Build it yourself

You only need the Xcode command line tools (`xcode-select --install`). There are no third-party dependencies:

```bash
git clone https://github.com/poliscinotdatasci/QuickBreak.git
cd QuickBreak
./build.sh
```

The app and DMG are written to `dist/`. macOS asks for camera access again after each rebuild.

## Notes

- QuickBreak uses a USB camera if one is plugged in, otherwise the Mac's own camera. It never uses an iPhone (Continuity Camera), which macOS may otherwise prefer.
- Moves are estimated from an ordinary camera, so some will be missed or misread. When that happens, use the skip button on the break page.
- The moves and water amounts are general suggestions, not medical advice. If you have an injury, or a move hurts, stop and ask a doctor.

- QuickBreak was called DeskGuard before version 0.3. The new version takes over your old records and settings; afterwards you can delete DeskGuard from Applications.
- It is not related to the iPhone app of the same name on the App Store.

[MIT License](LICENSE)
