# 5. AMD settings

Open **AMD Software: Adrenalin Edition** > Gaming > Games > VRChat (add `VRChat.exe` if it isn't
listed) so these apply to VRChat only.

## Per-game settings

| Setting | Value | Why |
|---|---|---|
| Radeon Anti-Aliasing | **Use Application Settings** | Use VRChat's own MSAA |
| Morphological AA (MLAA) | **Off** | Post-process blur on menus and text |
| Anisotropic Filtering | **On, 16x** | Sharper textures at angles, very cheap |
| Texture Filtering Quality | **High** | Less shimmer |
| Radeon Chill | Off | Lowers frame rate on purpose; causes judder in VR |
| Radeon Boost | Off | Drops resolution when moving; bad in VR |
| Enhanced Sync | Off | Can cause stutter; use VRChat's FPS cap |
| Radeon Anti-Lag | Off | Not useful in VR. VRChat uses Easy Anti-Cheat, so stay away from injection-based latency features |
| Shader Cache | AMD Optimized | |
| Radeon Image Sharpening | Off (or ≤ 30%) | Too much makes MSAA edges crawl |

## Desktop: Virtual Super Resolution (VSR)

VSR is AMD's supersampling, the equivalent of NVIDIA DSR.

1. Adrenalin > Gaming > Graphics > Advanced (or Display tab): turn on **Virtual Super Resolution**.
2. In VRChat, Settings > Graphics > Screen Resolution: pick a resolution above your monitor's
   native one (e.g. 3200×1800 or 3840×2160 on a 1440p monitor).
3. Lower MSAA a step if FPS drops too much.

## AMD stutter workaround

VRChat has a launch option `--enable-amd-stutter-workaround`. VRChat's own docs say they don't
recommend it because it may *cause* stutter. Only try it if you have AMD-specific stutter
that nothing else fixes, and remove it if it doesn't help.

## VR on AMD

- Raise resolution in SteamVR or your streaming app instead of going above MSAA x4.
- VSR has no effect inside the headset.
