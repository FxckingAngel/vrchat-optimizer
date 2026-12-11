# Changelog

## 3.1.0 (2026-12-11)

- High detail by default: never lowers render resolution, graphics or avatar limits unless you
  choose `-Mode Performance` or `-Mode Memory`.
- Memory check: free RAM, commit vs physical RAM, page file, VRChat and SteamVR memory, video
  memory spill, and the background apps using the most RAM with a fix for each.
- `Free-Memory.cmd`: asks before closing each RAM-heavy app before a VR session.
- New memory guide (docs/10-memory.md).

## 3.0.0 (2026-12-11)

- Health check: single-channel memory, XMP/EXPO, RAM size, driver age, monitor refresh, power plan,
  battery, GPU scheduling, cache drive type and space, background apps, VR refresh rate.
- Smarter tiers: GPU tier aware of laptop GPUs and VRAM; new CPU tier (memory channels included)
  drives avatar limits and VR refresh advice.
- New reversible changes: High performance power plan (desktops), optimizations for windowed games.
- Headset and streaming advice per GPU and headset (refresh rate, AV1 / H.264+, bitrate).
- Before/after HTML report saved with every run.

## 2.0.0 (2026-12-11)

- One-click optimizer (`Optimize-VRChat.cmd`): detects GPU, VRAM, CPU, RAM, monitor and VR headset
  and applies matching settings to config.json, SteamVR per-app resolution and Windows.
- Full backup of every changed value and one-click restore (`Restore-VRChat.cmd`).
- Tailored recommendations for in-game settings, DLDSR/VSR, driver profile and launch options.
- Replaces the preset-based `Apply-VRChatConfig.ps1`.

## 1.0.0 (2026-12-11)

- Guides for in-game settings, launch options, config.json, NVIDIA, AMD, SteamVR,
  Quest/streamed PCVR, Windows and troubleshooting.
