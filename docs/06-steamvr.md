# 6. SteamVR

## Render resolution (supersampling): the best VR anti-aliasing

1. SteamVR > Settings > **Graphics** (called Video in older versions).
2. Set global Render Resolution to **Custom** and leave it at 100%.
3. Open **Per-application video settings**, choose **VRChat**, and raise its resolution.

| GPU headroom | VRChat per-app resolution |
|---|---|
| Struggling to hold frame rate | 80–100% |
| Holds frame rate with some spare | 120–150% |
| Lots of spare (RTX 4080+ class) | 150–200% |

The percentage is total pixel count, so 150% is about 22% more pixels per axis, not 50%.
Combine this with **MSAA x4** in VRChat.

Make sure **Advanced Supersample Filtering** is on (default); it reduces shimmer when
supersampling.

## Refresh rate

A steady lower refresh rate feels better than an unstable higher one. If you can't hold
120 Hz in busy instances, pick 90 Hz and spend the headroom on resolution.

## Motion Smoothing

When the PC can't keep up, Motion Smoothing makes up frames, which can wobble or warp around
hands and avatars. If you hold frame rate most of the time, it rarely kicks in and can stay
on. If you see warping, turn it off for VRChat in the per-application settings and lower
resolution instead.

## Measuring

- SteamVR > Developer > **Frame Timing** (or Display Performance Graph) shows GPU and CPU frame
  times. GPU above the budget (11.1 ms at 90 Hz) means lower resolution or MSAA. CPU above the
  budget usually means too many avatars: tighten [avatar settings](01-in-game-settings.md#avatar-settings-the-biggest-fps-lever-in-busy-instances).
- [fpsVR](https://store.steampowered.com/app/908520/fpsVR/) (paid) shows the same in your headset.

## Background apps

Close SteamVR Home (Settings > General > SteamVR Home: off) and any overlays you don't use.
Each one takes GPU time from VRChat.
