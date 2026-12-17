# Mousecape

<p align="center">
  <img src="docs/images/hero.svg" alt="Mousecape — find, draw and animate your Mac's cursors" width="100%">
</p>

<p align="center">
  <a href="https://github.com/SkillzNoLogic/Mousecape-modern/releases/latest"><img src="docs/images/buttons/download.svg" alt="Download DMG"></a>
  <a href="#feature-tour"><img src="docs/images/buttons/tour.svg" alt="Feature Tour"></a>
  <a href="https://github.com/SkillzNoLogic/Mousecape-modern/releases"><img src="docs/images/buttons/releases.svg" alt="Releases"></a>
  <a href="https://github.com/SkillzNoLogic/Mousecape-modern/issues/new"><img src="docs/images/buttons/issues.svg" alt="Report an Issue"></a>
</p>

<p align="center">
  <img alt="Release" src="https://img.shields.io/github/v/release/SkillzNoLogic/Mousecape-modern?style=for-the-badge&amp;label=release&amp;labelColor=0F172A&amp;color=2563EB">
  <img alt="macOS 26+" src="https://img.shields.io/badge/macOS-26%2B-0EA5E9?style=for-the-badge&amp;labelColor=0F172A">
  <img alt="Universal" src="https://img.shields.io/badge/Universal-ARM64%20%2B%20x86__64-10B981?style=for-the-badge&amp;labelColor=0F172A">
  <img alt="SwiftUI" src="https://img.shields.io/badge/SwiftUI-Liquid%20Glass-7C3AED?style=for-the-badge&amp;labelColor=0F172A">
  <img alt="License" src="https://img.shields.io/badge/License-Non--commercial-3B82F6?style=for-the-badge&amp;labelColor=0F172A">
  <img alt="Stars" src="https://img.shields.io/github/stars/SkillzNoLogic/Mousecape-modern?style=for-the-badge&amp;labelColor=0F172A&amp;color=F59E0B">
</p>

<p align="center">
  <strong>Change every cursor on your Mac — install a set, import one from Windows, or draw your own.</strong><br>
  Explore · Draw · Animate · Import · Switch from the menu bar<br>
  <sub>A modern rebuild of <a href="https://github.com/alexzielenski/Mousecape">Mousecape</a> by <a href="https://github.com/alexzielenski">Alex Zielenski</a>, maintained by <a href="https://github.com/SkillzNoLogic">SkillzNoLogic</a>.</sub>
</p>

> [!IMPORTANT]
> Requires **macOS 26 or later**, on Apple silicon or Intel.

> [!WARNING]
> Release builds are **ad hoc signed and not Apple-notarized**. The first time, macOS blocks the app until you approve it in **System Settings → Privacy & Security → Open Anyway**. Only approve a download you trust.

---

## Contents

- [Highlights](#highlights)
- [Screenshots](#screenshots)
- [Installation](#installation)
- [Quick Start](#quick-start)
- [Feature Tour](#feature-tour)
- [Performance](#performance)
- [Troubleshooting](#troubleshooting)
- [Building from Source](#building-from-source)
- [Publishing Updates](#publishing-updates)
- [Credits and License](#credits-and-license)

---

## Highlights

A **cape** is a set of cursors you switch on together.

| | What it brings |
| --- | --- |
| **Home** | Every cape as a card. One click to apply, export, rename or go back to the macOS cursors. |
| **Explore** | Browse [Cursors-4U](https://www.cursors-4u.com) inside the app and install whole sets in one press. |
| **Draw** | A cursor editor with layers, animation frames, onion skin, effects, and pixel or smooth brushes. |
| **Import** | `.ani`, `.cur`, `.cape`, GIF, PNG and ZIP files, or a whole Windows cursor folder at once. |
| **Animate** | Up to **512 frames** per cursor. macOS alone stops at 24. |
| **Automate** | Menu bar switching, separate capes for Light and Dark Mode, and a guard that puts your cape back if the pointer resets. |
| **Light on resources** | The background helper uses about **6 MB of memory** and almost no CPU with normal capes. |

---

## Screenshots

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/screenshots/home.png" alt="Homepage with cape cards" width="100%">
      <br><sub><strong>Home</strong> — apply any cape in one click</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/screenshots/draw.png" alt="Drawing editor" width="100%">
      <br><sub><strong>Draw</strong> — layers, brushes and a live preview</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/images/screenshots/edit.png" alt="Cape overview with the inspector open" width="100%">
      <br><sub><strong>Every cursor at a glance</strong> — see what is set, click to change it</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/images/screenshots/animate.png" alt="Editing an animated cursor" width="100%">
      <br><sub><strong>Animate</strong> — frames, timing and onion skin</sub>
    </td>
  </tr>
</table>

---

## Installation

1. Download the DMG from the [latest release](https://github.com/SkillzNoLogic/Mousecape-modern/releases/latest).
2. Open it and drag **Mousecape** to **Applications**.
3. Open Mousecape. When macOS blocks it, go to **System Settings → Privacy & Security** and click **Open Anyway**.

After that, Mousecape keeps itself up to date.

---

## Quick Start

1. Choose **Explore** in the sidebar and open a cursor set you like.
2. Press **Install**. The set is sorted into the right cursor types for you.
3. Press **Apply**.

To go back to the normal pointer, use **Restore Defaults** or press <kbd>⌘</kbd><kbd>R</kbd>.

> [!TIP]
> To keep your cape after a restart, turn on **Settings → Automation → Run in the background**.

---

## Feature Tour

### Import

| Drop in | What happens |
| --- | --- |
| **One `.ani` or `.cur` file** | Opens a preview. Click the exact spot that should click, pick the cursor type, then apply. |
| **Several files or a folder** | Puts them all in one cape, matched by name or the pack's `install.inf`, or makes a separate cape from each. |
| **The same cursor in several sizes** | Merges them into one sharp cursor. |
| **An image, GIF or several frames** | Works out the size, resolution and frame count. |

Drop a file on a slot to use it there, or anywhere in the window to let Mousecape decide. A single cursor can also fill every slot.

### Draw

| Area | Details |
| --- | --- |
| **Tools** | Pencil, brush, eraser, fill, line, rectangle, ellipse, move, select, color picker and click point, each with a one-key shortcut. |
| **Layers** | Reorder, hide, duplicate and fade them. |
| **Frames** | Add, copy and reorder frames, set the timing, and see the previous frame through onion skin. |
| **Effects** | Outline, shadow, flip and rotate, on one frame or all of them. |
| **Start from** | A blank canvas from 16 to 256 px, any image, an `.ani` file, a macOS cursor, or a cursor in one of your capes. |
| **Finish** | Add it to a cape, or export a PNG or `.ani`. |

### Animation

Choose how animations play in **Settings → General**:

| Setting | Behavior |
| --- | --- |
| **Up to 24** | macOS plays the animation by itself, using no extra power. Longer ones are sampled evenly and keep their speed. |
| **Up to 512** | Mousecape plays every frame while it is open, or all the time with **Run in the background** on. |

Capes keep all of their frames either way.

### Automation and settings

| Feature | Details |
| --- | --- |
| **Menu bar** | Switch capes without opening the app. Turn it on with the menu bar button on the homepage. |
| **Light and Dark Mode** | A different cape for each, switched automatically. |
| **Pointer guard** | Puts your cape back when something resets the pointer. |
| **Pointer** | Size, shadow, and mirrored cursors for left-handed use. |
| **Simple view** | Edits cursors that look alike together, such as all of the resize arrows. |
| **Finder** | Previews and icons for `.cape`, `.ani` and `.cur` files. |

---

## Performance

Mousecape is meant to run all day without you noticing it.

| | Memory | CPU |
| --- | --- | --- |
| **In the background**, still cursors or up to 24 frames | **6 MB** | **0.06%** |
| **In the background**, with the menu bar button | **14 MB** | **about 0%** |
| **In the background**, playing every frame of a 64-frame cursor | **15 MB** | **under 2%** |
| **App window open**, idle on the homepage | **37 MB** | **about 0%** |

Before it was optimized, the helper took 29 MB and the app 158 MB.

<sub>Measured with version 2.0, and 2.1 for the menu bar button, on an M2 Pro MacBook Pro running macOS 27.3, with a library of three capes. Memory is the footprint macOS reports, and CPU is the share of one core averaged over 15 to 20 seconds. Larger libraries use more memory while the window is open. With the window closed and <strong>Run in the background</strong> off, nothing runs at all.</sub>

---

## Troubleshooting

| Symptom | What to try |
| --- | --- |
| **The app can't be opened** | Approve it under **System Settings → Privacy & Security**. Releases aren't notarized. |
| **The pointer is back to normal after a restart** | Turn on **Run in the background** in **Settings → Automation**, or open Mousecape. |
| **Clicks land in the wrong place** | Select the cursor and click the right spot on its preview. Many downloaded cursors have it in the top left corner. |
| **An animation looks choppy** | Set **Animation Frames** to **Up to 512**. If you imported it with an older version, import the original file again. |
| **The menu bar button is missing** | Your menu bar is probably full. Click the **«** arrows in it to see the hidden items. |
| **One app shows a different cursor** | Some apps draw their own cursors, which Mousecape can't change. |
| **The pointer keeps changing back** | Quit other cursor managers, then try **Put my cape back if the pointer resets**. |

---

## Building from Source

You need **Xcode 26 or later**. Open `Mousecape/Mousecape.xcodeproj` and run the **Mousecape** scheme, or build from Terminal:

```sh
xcodebuild -project Mousecape/Mousecape.xcodeproj -scheme Mousecape \
  -configuration Debug -derivedDataPath build build
```

The `mousecloak` command line tool is included in the app:

```sh
build/Build/Products/Debug/mousecloak --help
```

[CLAUDE.md](CLAUDE.md) describes how the project is put together.

---

## Publishing Updates

```sh
./scripts/release.sh 2.1 "What changed"
```

This builds a universal app, packs it in a DMG, signs the update and publishes it with its `appcast.xml`, which installed copies check. Add `--dry-run` to only build it. The private signing key stays in the maintainer's Keychain under the account `mousecape-modern`; never commit it.

---

## Credits and License

| Project | |
| --- | --- |
| **Original Mousecape** | [Alex Zielenski](https://github.com/alexzielenski/Mousecape), who worked out how to change macOS cursors in the first place |
| **This version** | [SkillzNoLogic](https://github.com/SkillzNoLogic) |
| **Sample cape** | Svanslös by [Max Rudberg](http://maxrudberg.com/) |
| **Set in the screenshots** | [Black Bow tooth](https://www.cursors-4u.com/cursor/black-bow-tooth-set) by Morbidkisz and bunnibandages, CC0 |
| **Updates** | [Sparkle](https://github.com/sparkle-project/Sparkle) |

Cursors from Cursors-4U belong to their creators; check each one's license before sharing it. Mousecape isn't affiliated with the site.

Mousecape may be used, changed and shared for **personal, non-commercial purposes only**. See [LICENSE](LICENSE).

<p align="center">
  <sub><a href="https://github.com/SkillzNoLogic/Mousecape-modern/releases">All releases</a> · <a href="https://github.com/SkillzNoLogic/Mousecape-modern/issues">Issues</a> · <a href="https://github.com/alexzielenski/Mousecape/wiki">Original wiki</a></sub>
</p>
