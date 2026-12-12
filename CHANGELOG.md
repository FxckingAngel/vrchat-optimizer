# Changelog

## 3.5.0 (2026-12-12)

- Install and play: double-click `Install.cmd`. It optimizes VRChat with no questions, adds a
  "Play VRChat (Optimized)" shortcut to the desktop and Start menu, and waits for you to close
  VRChat or Steam if they are open (it never closes them). Uninstall puts back every setting from
  every run and removes the app.
- The Play shortcut applies new CPU auto-tune choices by itself when Steam is closed.
- Sets Power management mode to Prefer maximum performance in VRChat's NVIDIA driver profile only
  (backed up, undone by Restore; `-SkipNvidia`).
- Fixed "Specified cast is not valid" when applying: VRChat stores some settings as 8-byte
  numbers that PowerShell's registry commands cannot read. Settings are now read and written
  directly, and a test covers it. The failed run had changed nothing.

## 3.4.1 (2026-12-12)

- `-Mode Performance` also sets VRChat's Mirror Resolution and Shadows for your GPU, and
  `-Mode Performance` / `-Mode Memory` block Poor and below avatars. Only ever lowers, backed up,
  undone by Restore. The default mode still never lowers detail.

## 3.4.0 (2026-12-12)

- Applies VRChat's own settings for you (only while VRChat is closed, backed up, undone by Restore):
  anti-aliasing (never lowered), Use Impostor as Fallback, Particle Limiter. `-SkipVRChatSettings`.
- Turns off the Steam overlay for VRChat only (`-KeepSteamOverlay` keeps it).
- Default mode no longer raises SteamVR resolution for VRChat; it keeps what you have.
- `--fps` cap now also covers the headset's refresh, so a 60-99 Hz monitor never caps VR.
- Advice depends on the PC: "add a second RAM stick" only with one stick; "a faster CPU" only on
  entry-level CPUs.

## 3.3.0 (2026-12-11)

- CPU auto-tune: tests VRChat's official CPU launch options (Standard, P-cores on Intel hybrid,
  High priority) one per session, scores them from VRChat's log, keeps the fastest. `-NoAutoTune`.
- Launcher shows the CPU profile and which headset refresh rate VRChat holds in busy and small
  instances (from your recent sessions).

- VRChat only: the optimizer no longer changes the power plan, Game Mode, background recording or
  windowed-game optimizations, and no longer closes other apps (`Free-Memory.cmd` removed).
  Restore still undoes those changes from older backups.
- Writes VRChat's official launch options straight into Steam for VRChat only (keeps your own
  flags, only while Steam is closed, byte-identical restore). No longer touches the clipboard.
- `Launch-VRChat.cmd`: quick check (launch options, anti-aliasing, free RAM), then starts VRChat
  through Steam. Never touches the VRChat process.
- Anti-aliasing advice is now x2 first in VR. The GPU time in VRChat's log understates real GPU
  load, so the tool no longer says the GPU has room and never raises VR resolution on its own.
- Windows graphics value for VRChat.exe only now also turns on optimizations for windowed games
  (flip-model presentation) for VRChat, replacing the old Windows-wide switch.
- New tip: turn off the Steam overlay for VRChat if you never use it.
- Fixed a crash in the memory check when SteamVR or background apps are closed (PowerShell 5.1).
- Intel hybrid CPUs: `--affinity` is no longer set by default, so VRChat can use every core.

## 3.2.0 (2026-12-11)

- Reads VRChat's own log (read-only): FPS, CPU vs GPU time per frame in busy instances, anti-aliasing
  and graphics settings, avatars behind fallbacks, freezes, world load times and world script errors.
- Says plainly when VRChat is CPU-limited by other players' avatars, and keeps detail high in that case.
- New tips: "Use Impostor as Fallback", restart after long sessions, honest headset refresh advice.
- Launch options: above-normal process and main-thread priority; on Intel 12th-14th gen hybrid CPUs,
  `--affinity` keeps VRChat on the Performance cores.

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
