# 4. NVIDIA settings

All of this is done in the **NVIDIA App** (Graphics > Program Settings) or the classic
**NVIDIA Control Panel** (Manage 3D Settings > Program Settings). Add `VRChat.exe` as the
program so these settings don't affect other games. These change the driver profile only;
they don't touch VRChat.

## Per-program settings for VRChat.exe

| Setting | Value | Why |
|---|---|---|
| Antialiasing - Mode | **Application-controlled** | Forcing driver MSAA doesn't work in DX11 Unity games and can break rendering. Use VRChat's own MSAA |
| Antialiasing - FXAA | **Off** | Blurs menus, nameplates and text |
| Anisotropic filtering | **16x** | Sharper floors and textures at angles, almost free on modern GPUs |
| Texture filtering - Quality | **High quality** | Removes driver filtering shortcuts that cause shimmer |
| Texture filtering - Negative LOD bias | Clamp | Reduces texture sparkle where it applies |
| Power management mode | **Prefer maximum performance** | Stops the GPU downclocking mid-session, which causes stutters in VR |
| Shader Cache Size | 10 GB or Unlimited | Fewer shader compile hitches in new worlds |
| Low Latency Mode | On (desktop) | VR runtimes manage their own frame pacing and ignore it |
| Vertical sync | Use the 3D application setting | |
| Image Scaling / sharpening | Off | Not needed; sharpening makes MSAA'd edges crawl |

## Desktop: DLDSR for much cleaner edges (RTX GPUs)

DLDSR renders the game at a higher resolution, then downsamples it with an AI filter. It's
the best desktop anti-aliasing available for VRChat, and it stacks with MSAA.

1. Manage 3D Settings > **Global** Settings > **DSR - Factors**: tick **1.78x DL** and **2.25x DL**.
2. **DSR - Smoothness**: start at the default (33%). Lower is sharper, higher is softer.
3. In VRChat, Settings > Graphics > Screen Resolution: pick the new higher resolution
   (for a 1440p monitor, 2.25x DL is 3840×2160).
4. Lower MSAA one step if your FPS drops too far (x8 → x4). DLDSR already smooths a lot.

On older GTX GPUs, use the legacy DSR factors (2.00x or 4.00x) instead; they cost more.

## Optional: NVIDIA Profile Inspector

[NVIDIA Profile Inspector](https://github.com/Orbmu2k/nvidiaProfileInspector) is a third-party
editor for the same driver profiles. Everything above can be done without it. If you use it:
edit the existing **VRChat** profile, set the same values as the table, and avoid forcing
AA modes or negative LOD bias values. It only changes driver settings, not the game.

## VR on NVIDIA

- Keep VRChat's MSAA at x4 and raise render resolution in SteamVR or your streaming app
  instead (see [SteamVR](06-steamvr.md)).
- DSR/DLDSR has no effect inside the headset.
