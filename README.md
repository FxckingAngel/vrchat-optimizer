# VRChat Optimizer

[![check](https://github.com/FxckingAngel/vrchat-optimizer/actions/workflows/check.yml/badge.svg)](https://github.com/FxckingAngel/vrchat-optimizer/actions/workflows/check.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6)
![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)

**One click to make VRChat look smoother and run better on your PC.** It checks your GPU,
CPU, memory, monitor, disks and VR headset, finds what's holding VRChat back, applies the
best **official** settings for that hardware, and gives you a before/after report with
exactly what to set in the few places it can't change for you.

The game itself stays exactly the same: no mods, nothing that touches `VRChat.exe` or
Easy Anti-Cheat, so using this can't get your account banned. See [SAFETY.md](SAFETY.md).

## Use it (install and play)

1. [Download the latest release](../../releases/latest) and extract the ZIP.
2. Double-click **`Install.cmd`**.

That's it. It optimizes VRChat for your PC, with no questions and nothing else to set, and puts
a **Play VRChat (Optimized)** shortcut on your desktop and in the Start menu. If VRChat or Steam
is open, it asks you to close it (it never closes apps for you) and carries on the moment you do.

**Play:** use the **Play VRChat (Optimized)** shortcut. It checks everything is still in place,
applies any new tuning while Steam is closed, then starts VRChat through Steam. It never touches
the VRChat process, so EAC sees a normal launch.

**Undo everything:** Start menu > VRChat Optimizer > **Uninstall VRChat Optimizer**. It puts back
every setting from every run, then removes the shortcuts and the app.

**After a new GPU, driver or headset:** Start menu > VRChat Optimizer > **Re-optimize VRChat**.

Advanced: `Optimize-VRChat.cmd` shows the full report and asks before changing anything;
`Restore-VRChat.cmd` undoes the last run.

**CPU auto-tune.** In busy instances VRChat is limited by its main CPU thread, and no outside
tool can make it use more cores. What *can* be tuned are VRChat's official CPU launch options:
priority, main-thread priority and (on Intel hybrid CPUs) staying on the Performance cores. The
optimizer tests one of these per play session, scores each from VRChat's own log (CPU time per
frame at the same crowd size), and keeps the fastest. `Launch-VRChat.cmd` shows the scores and
which headset refresh rate VRChat actually holds in busy and small instances. `-NoAutoTune`
keeps the options fixed.

**VRChat only.** The tool changes VRChat's settings and nothing else: no power plan, no
Windows-wide tweaks, and it never closes or changes your other apps. It tells you about them
in the report, and what to do is up to you.

**High detail by default.** The optimizer never lowers render resolution, graphics settings or
avatar limits on its own. It finds performance elsewhere: memory, background apps, cache,
launch options, frame pacing and streaming. If you *want* to trade detail for FPS, it's opt-in:

- `Optimize-VRChat.cmd -Mode Performance`: lower resolution and graphics (also sets VRChat's mirror,
  shadows and avatar blocking for you).
- `Optimize-VRChat.cmd -Mode Memory`: stricter avatar limits to save RAM.
- `Optimize-VRChat.cmd -Mode Quality`: aim higher on the settings it recommends. `-ReportOnly`: just show the report.

## What it changes for you

| Area | Change | Why |
|---|---|---|
| VRChat `config.json` | Bigger download cache (sized to your free disk), 4K photos | Fewer re-downloads and hitches when people load in |
| SteamVR (VRChat only) | Per-app render resolution matched to your GPU and headset, only ever raised in the default mode | Supersampling is the best VR anti-aliasing |
| Steam (VRChat only) | VRChat's launch options: `--fps=<your refresh>` above 90 Hz, `--process-priority=1`, `--main-thread-priority=1`. Your own flags are kept. Only while Steam is closed | Official VRChat flags: VRChat gets CPU time first and isn't capped at 90 FPS |
| VRChat's own settings | Anti-aliasing on (x2 in VR when SteamVR already supersamples, never lowered), Use Impostor as Fallback on, Particle Limiter on. Only while VRChat is closed | Smoother edges; blocked avatars look like themselves; protection from particle-spam avatars |
| Steam overlay (VRChat only) | Off (`-KeepSteamOverlay` keeps it) | One less hook in the game |
| NVIDIA driver (VRChat profile only) | Power management mode: Prefer maximum performance, set through NVIDIA's own driver settings API (`-SkipNvidia` skips it) | Steady GPU clocks in VRChat, fewer frame-time spikes when load jumps |
| Windows graphics setting for VRChat.exe | High-performance GPU, optimizations for windowed games | Avoids the wrong GPU on laptops, smoother desktop frame pacing |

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

- **Mirror resolution, shadows, avatar limits** for your hardware.
- **DLDSR / VSR** for desktop: the exact factor and resolution for your monitor. This is
  the biggest anti-aliasing upgrade available on desktop.
- **NVIDIA / AMD driver profile** settings for VRChat.
- **Headset and streaming** settings: refresh rate, plus codec and bitrate for Steam Link,
  Virtual Desktop or Quest Link based on your GPU (AV1 where both GPU and headset support it).
These stay manual: driver profiles need a third-party tool, headset settings live in the
headset, and the rest are taste calls where the right value depends on you.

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
