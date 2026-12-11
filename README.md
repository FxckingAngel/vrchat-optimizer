# VRChat Optimizer

**One click to make VRChat look smoother and run better on your PC.** It checks your GPU,
CPU, memory, monitor, disks and VR headset, finds what's holding VRChat back, applies the
best **official** settings for that hardware, and gives you a before/after report with
exactly what to set in the few places it can't change for you.

The game itself stays exactly the same: no mods, nothing that touches `VRChat.exe` or
Easy Anti-Cheat, so using this can't get your account banned. See [SAFETY.md](SAFETY.md).

## Use it

1. [Download the ZIP](../../archive/refs/heads/main.zip) and extract it.
2. Close VRChat and SteamVR.
3. Double-click **`Optimize-VRChat.cmd`**. It shows what it found and what it will change,
   and asks before doing anything.
4. Do the short list of in-game and driver settings it prints for your PC (also saved to
   `recommendations.txt` in the backup folder).

**Undo everything:** double-click **`Restore-VRChat.cmd`**.

**Before a VR session:** double-click **`Free-Memory.cmd`**. It lists the apps using the most
RAM and asks before closing each one (like clicking X, so nothing loses unsaved work).

**High detail by default.** The optimizer never lowers render resolution, graphics settings or
avatar limits on its own. It finds performance elsewhere: memory, background apps, cache,
frame pacing, power and streaming. If you *want* to trade detail for FPS, it's opt-in:

- `Optimize-VRChat.cmd -Mode Performance`: lower resolution and graphics.
- `Optimize-VRChat.cmd -Mode Memory`: stricter avatar limits to save RAM.
- `Optimize-VRChat.cmd -Mode Quality`: aim higher. `-ReportOnly`: just show the report.

## What it changes for you

| Area | Change | Why |
|---|---|---|
| VRChat `config.json` | Bigger download cache (sized to your free disk), 4K photos | Fewer re-downloads and hitches when people load in |
| SteamVR (VRChat only) | Per-app render resolution matched to your GPU and headset, only ever raised in the default mode | Supersampling is the best VR anti-aliasing |
| Windows (your user only) | VRChat on the high-performance GPU, Game Mode on, background recording off, optimizations for windowed games on | Avoids the wrong GPU on laptops, stops recording overhead, smoother desktop frame pacing |
| Power plan (desktops) | Balanced or Power saver → High performance | Stops CPU downclocking between frames |

## Memory check

VRChat is usually limited by RAM, not the GPU. Every run shows memory right now: how much is
free, how much programs have asked for versus what you have (when that's far above your RAM,
Windows pages to disk and VRChat hitches), how much VRChat and SteamVR use, how much video
memory has spilled into system RAM, and which background apps use the most, with a fix for each.
It also checks the page file. See [Memory guide](docs/10-memory.md).

## Health check

It also tells you about the things that limit VRChat most, which no setting can fix:

- **Single-channel memory** (one RAM stick): VRChat is very memory-bandwidth bound.
- **XMP / EXPO off** (RAM running at its slow default speed).
- Old GPU driver, monitor running below its refresh rate, cache on a hard drive, low disk space.
- Laptop on battery, GPU scheduling off, and background apps such as Wallpaper Engine or RGB software.
- A VR refresh rate your PC can't hold in VRChat.

Every old value is saved first to `%LOCALAPPDATA%\VRChatOptimizer\backups\<date>\`, with a
`report.html` showing before → after, and restore puts back exactly those values. No admin rights, no internet connection.

## What it tells you to do (tailored to your PC)

- **Anti-aliasing level** for desktop and VR, mirror resolution, shadows, avatar limits.
- **DLDSR / VSR** for desktop: the exact factor and resolution for your monitor. This is
  the biggest anti-aliasing upgrade available on desktop.
- **NVIDIA / AMD driver profile** settings for VRChat.
- **Headset and streaming** settings: refresh rate, plus codec and bitrate for Steam Link,
  Virtual Desktop or Quest Link based on your GPU (AV1 where both GPU and headset support it).
- **Launch options**, copied to your clipboard (FPS cap for high refresh monitors, CPU
  affinity for dual-CCD Ryzen X3D chips).

These aren't automated because changing them needs either VRChat's internal settings
storage or a third-party driver tool, and this project only uses official, documented paths.

## Anti-aliasing cheat sheet

| Where you play | Best combination |
|---|---|
| Desktop, RTX GPU | MSAA x4 + **DLDSR** (x2 MSAA if your GPU is mid-range) |
| Desktop, AMD GPU | MSAA x4 + **VSR** |
| PC VR (SteamVR, Quest via Steam Link / Virtual Desktop / Link) | MSAA x4 + the right **render resolution** (the tool sets it) |

MSAA smooths geometry edges; only higher resolution fixes texture and shader shimmer. Never
add driver FXAA/MLAA: it blurs text.

## Guides

1. [In-game settings](docs/01-in-game-settings.md)
2. [Launch options](docs/02-launch-options.md)
3. [config.json](docs/03-config-json.md)
4. [NVIDIA](docs/04-nvidia.md)
5. [AMD](docs/05-amd.md)
6. [SteamVR](docs/06-steamvr.md)
7. [Quest and streamed PCVR](docs/07-quest-pcvr.md)
8. [Windows](docs/08-windows.md)
9. [Troubleshooting](docs/09-troubleshooting.md)
10. [Memory (RAM)](docs/10-memory.md)

## Advanced

```powershell
.\scripts\Optimize-VRChat.ps1 -WhatIf                 # preview, change nothing
.\scripts\Optimize-VRChat.ps1 -Yes -Mode Performance  # no prompt
.\scripts\Optimize-VRChat.ps1 -CacheDirectory "D:/VRChatCache"
.\scripts\Optimize-VRChat.ps1 -SkipSteamVR -SkipWindows
.\scripts\Optimize-VRChat.ps1 -Restore
```

Works with Windows PowerShell 5.1 (built into Windows 10/11) and PowerShell 7.

## Contributing

Settings move with VRChat, driver and SteamVR updates. Corrections with a source and
benchmarks for the GPU tiers are very welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Disclaimer

Not affiliated with or endorsed by VRChat Inc., NVIDIA, AMD, Valve or Meta. Provided as is,
under the [MIT License](LICENSE).
