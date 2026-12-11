# VRChat Optimizer

Better anti-aliasing, smoother frame rates and sharper visuals in VRChat, for desktop and
PC VR, using **only official settings**. No mods, nothing that touches the game or Easy
Anti-Cheat, so nothing here can get your account banned. See [SAFETY.md](SAFETY.md).

## Quick start (5 minutes)

1. **In VRChat** (Settings > Graphics): Anti-Aliasing **x4** (x8 on desktop with a strong GPU),
   Mirror Resolution **Half**, Particle Limiter **On**.
2. **In VRChat** (Settings > Avatars): Block Poorly Optimized Avatars **Very Poor**,
   Maximum Shown Avatars **20–30**.
3. **Run the script** to set up a bigger download cache and 4K photos:
   download this repo, then double-click **`apply.cmd`**. It backs up your old config first.
4. **Sharper image:**
   - Desktop: turn on **DLDSR** ([NVIDIA](docs/04-nvidia.md)) or **VSR** ([AMD](docs/05-amd.md))
     and pick the higher resolution in VRChat.
   - VR: raise VRChat's resolution in [SteamVR per-app settings](docs/06-steamvr.md) to
     120–150%, or in [Virtual Desktop / Quest Link](docs/07-quest-pcvr.md).
5. **Driver:** set VRChat.exe to Anisotropic filtering 16x, Texture filtering High quality,
   Power management Prefer maximum performance, FXAA/MLAA off.

## Anti-aliasing cheat sheet

| Where you play | Best combination |
|---|---|
| Desktop, RTX GPU | MSAA x4–x8 + **DLDSR 2.25x** |
| Desktop, AMD GPU | MSAA x4–x8 + **VSR** |
| SteamVR headset | MSAA x4 + **SteamVR per-app resolution 120–150%** |
| Quest over Virtual Desktop / Link | MSAA x4 + higher render resolution **and** higher bitrate |

MSAA smooths geometry edges; only higher resolution fixes texture and shader shimmer. Never
add driver FXAA/MLAA: it blurs text.

## Guides

1. [In-game settings](docs/01-in-game-settings.md): anti-aliasing, mirrors, avatar limits
2. [Launch options](docs/02-launch-options.md): FPS cap, priority, X3D CPU affinity
3. [config.json](docs/03-config-json.md): cache, camera and screenshot resolution
4. [NVIDIA](docs/04-nvidia.md): driver profile, DLDSR
5. [AMD](docs/05-amd.md): Adrenalin profile, VSR
6. [SteamVR](docs/06-steamvr.md): supersampling, refresh rate, motion smoothing
7. [Quest and streamed PCVR](docs/07-quest-pcvr.md): Virtual Desktop, Quest Link, Steam Link
8. [Windows](docs/08-windows.md): Game Mode, GPU preference, HAGS, hardware
9. [Troubleshooting](docs/09-troubleshooting.md): symptom → fix

## The script

`scripts/Apply-VRChatConfig.ps1` writes VRChat's documented `config.json` options safely.

```powershell
# Preview without changing anything
.\scripts\Apply-VRChatConfig.ps1 -WhatIf

# Apply a preset: recommended (default), max-quality, low-disk, or a path to your own JSON
.\scripts\Apply-VRChatConfig.ps1 -Preset max-quality

# Move the cache to a faster drive (the folder must exist)
.\scripts\Apply-VRChatConfig.ps1 -CacheDirectory "D:/VRChatCache"

# Also make Windows run VRChat on the high-performance GPU (laptops)
.\scripts\Apply-VRChatConfig.ps1 -SetGpuPreference

# Undo
.\scripts\Apply-VRChatConfig.ps1 -Restore
.\scripts\Apply-VRChatConfig.ps1 -RemoveGpuPreference
```

If PowerShell blocks the script, use `apply.cmd` (same arguments), or run
`powershell -ExecutionPolicy Bypass -File .\scripts\Apply-VRChatConfig.ps1`.

What it does:
- Keeps every key already in your `config.json` and only adds or updates the preset's keys.
- Validates every value against [VRChat's documented ranges](https://docs.vrchat.com/docs/configuration-file).
- Backs up your current file as `config.json.bak-<date>` before writing.
- Needs no admin rights and makes no network connections.

Works with Windows PowerShell 5.1 (built into Windows) and PowerShell 7.

## Contributing

Settings and menus change with VRChat, driver and SteamVR updates. Corrections with a source
are very welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Disclaimer

Not affiliated with or endorsed by VRChat Inc., NVIDIA, AMD, Valve or Meta. Provided as is,
under the [MIT License](LICENSE).
