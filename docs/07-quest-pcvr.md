# 7. Quest and other streamed PCVR

When you play PC VRChat on a Quest (or Pico), the picture is compressed and streamed. Image
quality depends on **render resolution** *and* **bitrate / codec**. Low bitrate shows up as
blocky dark areas and smeared edges that no anti-aliasing setting can fix.

Exact menu names change between app versions; check each app's own docs if something moved.

## Virtual Desktop

| Setting | Recommendation |
|---|---|
| Graphics quality | High or Ultra; Godlike only on RTX 4080+ class GPUs |
| Frame rate | 90 Hz (72 Hz on weaker PCs) |
| Codec | **AV1** on Quest 3/3S with RTX 40/50 or RX 7000/9000; otherwise **H.264+** |
| Max bitrate | As high as your Wi-Fi holds without stutter (try 150–200 Mbps on Wi-Fi 6/6E) |
| Synchronous Spacewarp (SSW) | Off if you hold frame rate, Auto otherwise |
| Sharpening | Low (or off) |

Use a dedicated Wi-Fi 6/6E router or access point near the play area, with the PC wired to it.

## Meta Quest Link / Air Link

- Meta Quest Link app > Devices > your headset > Graphics preferences: raise **Render
  Resolution** and pick a refresh rate you can hold.
- On Link cable, a higher encode bitrate improves clarity; on Air Link use the bitrate slider
  in the headset's Air Link settings.
- If VRChat runs through SteamVR on top of Link, leave SteamVR's resolution at 100% and set
  resolution in one place only, so they don't multiply.

## Steam Link (Quest)

Raise resolution and bitrate in the Steam Link settings inside the headset, and use the same
SteamVR per-app resolution advice as [SteamVR](06-steamvr.md).

## General rule

Set resolution in **one** place (streaming app *or* SteamVR) and keep VRChat's MSAA at x4.
Stacking 150% in two places is 225% total and will tank frame rate.
