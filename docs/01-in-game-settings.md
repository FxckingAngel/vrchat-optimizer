# 1. In-game settings

These are the settings with the biggest effect, and they live inside VRChat itself
(Settings > Graphics and Settings > Avatars). Nothing here needs a file or tool.

## Anti-aliasing (MSAA)

VRChat uses **multisample anti-aliasing (MSAA)**. The options are **Disabled, x2, x4, x8**
(default x4).

| Your GPU (rough guide)            | Desktop | VR    |
|-----------------------------------|---------|-------|
| RTX 4080/4090/5080/5090, RX 7900 XTX / 9070 XT | x8 | x4–x8 |
| RTX 3070–4070 Ti, RX 6800–7900 XT  | x8      | x4    |
| RTX 2060–3060 Ti, RX 6600–6700 XT  | x4      | x2–x4 |
| GTX 10-series / older             | x2–x4   | x2    |

Why not just push x8 everywhere? MSAA cost grows with resolution, and in VR you render
two very large eye images. If you have GPU headroom left, **raising render resolution
(supersampling) usually gives cleaner edges and less shimmer than going from x4 to x8**.
The best result in VR is MSAA x4 **plus** supersampling (see
[SteamVR](06-steamvr.md) and [Quest / PCVR streaming](07-quest-pcvr.md)).
On desktop the same idea is DLDSR or VSR (see [NVIDIA](04-nvidia.md) / [AMD](05-amd.md)).

MSAA smooths geometry edges. It does **not** fix shimmering from textures or shaders
(fences, grass, sparkly avatar shaders); only higher resolution helps there.

Don't stack driver-level post-process AA (FXAA, MLAA) on top: it blurs the menus and text.

## Other graphics settings

| Setting | Recommendation | Why |
|---|---|---|
| Quality preset | Custom (start from High) | Lets you tune each item |
| Mirror Resolution | **Half** (Full if you have headroom) | Mirrors render the whole scene again. Unlimited is very expensive |
| Shadows | Medium (High on strong GPUs) | Big GPU cost in some worlds |
| Level of Detail | High | Low causes visible pop-in, small gain |
| Pixel Light Count | Medium | Each real-time light can redraw objects |
| Particle Physics Quality | Medium | CPU cost with heavy particle avatars |
| Particle Limiter | **On** | Protects you from extreme particle avatars |
| FPS | Capped (desktop) | Set the limit to your monitor's refresh rate. VR ignores this and follows the headset |

## Avatar settings (the biggest FPS lever in busy instances)

In crowded instances your frame rate is usually limited by **other people's avatars**, not
the world. These settings are under Settings > Avatars.

| Setting | Recommendation |
|---|---|
| Block Poorly Optimized Avatars | **Very Poor** (Poor and Below for weak PCs) |
| Maximum Download Size | 100–200 MB |
| Maximum Uncompressed Size | ~300 MB (VRChat's own recommendation) |
| Hide Avatars Beyond | 15–25 m in big events, off otherwise |
| Maximum Shown Avatars | 15–25 on mid-range PCs, 30–40 on high-end |
| Always Show Friend Avatars | Your choice; friends still count toward the cost |

Safety / Shield Level also matters: on **Normal** or **Maximum** strangers' shaders,
audio and particles are limited, which removes most of the worst performance offenders.

## Mirrors and cameras

- A mirror roughly doubles the work for everything it reflects. Turn mirrors off when you
  are not using them, or use the low-quality / player-only mirror toggle many worlds offer.
- Stream camera and photo camera resolution come from `config.json`
  (see [config.json](03-config-json.md)). Choose **"Config File"** in the camera resolution
  option to use them.
