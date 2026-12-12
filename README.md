<p align="center">
  <img src="Artwork/Frostline.png" width="104" height="104" alt="">
</p>

<h1 align="center">Frostline for macOS</h1>

<p align="center">Snow settles on your windows. Brush it off, shake it loose, or send in the plows.</p>

<p align="center"><a href="https://frostline.catou.se/">Website</a> &nbsp;·&nbsp; <strong>English</strong> &nbsp;·&nbsp; <a href="README.zh-CN.md" lang="zh-Hans">简体中文</a></p>

<p align="center">
  <a href="https://cdn.jsdelivr.net/gh/catouse/frostline-mac@main/docs/media/frostline.mp4">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/preview-still.webp">
      <img src="docs/media/preview.webp" alt="Play the demo. Red snowplows clear two window ledges and the bottom of the desktop.">
    </picture>
  </a>
</p>

<p align="center">
  <a href="https://cdn.jsdelivr.net/gh/catouse/frostline-mac@main/docs/media/frostline.mp4">Watch the 13-second demo</a> &nbsp;·&nbsp;
  <a href="https://raw.githubusercontent.com/catouse/frostline-mac/main/docs/media/frostline.mp4">Download MP4 (1080p)</a>
</p>

Frostline is a native Mac menu bar app. Snow collects on the exposed tops of windows and along the bottom of each display. Drag a window slowly and the snow comes along, even across displays. Give it a quick flick and the snow flies off.

Clicks pass through the snow to your apps. Frostline runs offline and uses [window positions, sizes and stacking order](Frostline/Application/WindowList.swift) to work out where flakes land, without capturing your screen.

## Get started

**[Download Frostline 1.0 for Mac](https://github.com/catouse/frostline-mac/releases/download/v1.0.0/Frostline-1.0.0-macOS-arm64.zip)** · Apple silicon · macOS 14 or later

Unzip the download, move `Frostline.app` to Applications and open it. This build is ad hoc signed and hasn’t been notarized by Apple. See the [release notes](https://github.com/catouse/frostline-mac/releases/tag/v1.0.0) if macOS blocks the first launch.

To start Frostline at login, enable **Open at login** in Settings.

<details>
<summary><strong>Build from source with Xcode 16 or later</strong></summary>

```sh
git clone https://github.com/catouse/frostline-mac.git
cd frostline-mac
./Scripts/build.sh
open build/Frostline.app
```

The script builds a Release app with an ad hoc signature for local use. You can also build [Frostline.xcodeproj](Frostline.xcodeproj) in Xcode.

</details>

## Try a blizzard

Click the **snowflake in the menu bar** to open the controls, or right-click it for quick actions.

1. Choose **Start blizzard** for 22 seconds of heavy snow.
2. Sweep the pointer across a snowy ledge to carve a path through the snow.
3. With scheduled plowing on, the plows roll out six seconds after the storm ends. To keep the snow, set **Plow interval** to **Manual only** and choose **Send the plow** when you're ready.

Use **Clear snow** to melt the drifts and let fresh snow fall. **Snooze** also pauses snowfall for 15 minutes, an hour, or until 8 AM tomorrow.

## Make it your own

Click the gear to open **Settings**. Switch between English, Simplified Chinese and the system language at any time.

| To get this effect | Change these settings |
| --- | --- |
| Slow, drifting flakes | Lower **Fall speed** and **Wind**. Speed ranges from 25% to 200% and affects flakes already in the air. |
| Snow only when you step away | Turn on **Snow only when idle** and set **Idle after** to 1, 2, 5 or 10 minutes. |
| Snow falling between windows | Enable **Snow on lower windows**. Small clumps can break off a higher ledge and land on a lower one. |
| Lower power use | Set **Quality** to **Battery** (30 fps) or **Balanced** (60 fps). By default, Frostline follows each display’s refresh rate. |

<details>
<summary><strong>Fine-tune snow depth, foreground flakes and plowing</strong></summary>

- **Accumulation** controls how fast snow builds up independently of how fast flakes fall. At 10%, an exposed, flat ledge collects about one menu bar’s height of snow per hour of regular snowfall. At 1%, that takes about ten hours. At 0%, fresh snow stops accumulating.
- **Foreground snow** lets flakes drift in front of windows. **Flake density** and **Buildup rate** each range from 0% to 100% of regular snowfall and default to 50%. Both **Foreground snow** and **Snow on lower windows** are off by default and can be enabled separately.
- **Plow interval** defaults to 60 minutes. Switching from **Manual only** back to a timed interval starts a new countdown.

</details>

## Development and credits

Frostline uses Swift, AppKit and SwiftUI. Metal compiles the [shaders](Frostline/Rendering/SnowShaders.metal.txt) at launch. The demo uses the app’s [snow simulation](Frostline/Simulation/SnowEngine.swift) and [Metal renderer](Frostline/Rendering/SnowRenderer.swift) with illustrated sample windows.

Run `swift test` for the core tests. See [verification and performance](docs/verification.md) for desktop checks, dual-display measurements and snow accumulation tests.

This is a native macOS port of [Frostline v0.1.0](https://github.com/Yvsleyen00941/Frostline/tree/v0.1.0) by Yorben Vander Sleyen. The [upstream MIT notice](Frostline/Resources/Upstream-License.txt) ships with the source and the app.
