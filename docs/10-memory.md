# 10. Memory (RAM)

On most PCs VRChat runs out of **RAM** before it runs out of GPU. Every avatar in an instance
is loaded into memory, along with its textures, and VRChat commonly uses 6-10 GB on its own in
busy places. When RAM runs out, Windows moves parts of programs to the page file on disk, and
you feel it as hitches when you turn your head or someone loads in.

These fixes keep every graphics setting where it is.

## 1. Free RAM before you play

Check the "Memory right now" part of the report (the optimizer only lists apps; it never closes
them). The usual big
users are browsers (often 2-4 GB), desktop AI and chat apps, a second Discord client, Steam's
built-in browser window, wallpaper apps and RGB software. Closing them can free 5-10 GB,
which is more than any setting can give back.

- **Chrome / Edge:** turn on Memory Saver / Sleeping tabs, or close them.
- **Discord:** run one client only (not stable + PTB + Canary).
- **Steam:** close the Steam window; Steam keeps running in the tray.
- **SteamVR Home:** SteamVR > Settings > General > SteamVR Home: Off (about 1 GB).
- **Wallpaper Engine:** exit it, or set it to Stop when another app is in focus.

## 2. Dual-channel memory

One RAM stick runs in single-channel mode at half the bandwidth. VRChat is very sensitive to
memory bandwidth, so a matching second stick (same size and speed) is one of the biggest
upgrades for busy instances. 2x16 GB (32 GB) is the sweet spot for VRChat.

## 3. XMP / EXPO

If your RAM runs at its default speed (DDR4-2133/2400/2666, DDR5-4800), enable XMP or EXPO in the
BIOS. It's a one-time, safe change that the RAM is rated for.

## 4. Page file

Keep a page file on your **SSD**, set to **System managed size**. With no page file, or a small
fixed one, VRChat can crash when memory runs out. (System > About > Advanced system settings >
Performance > Settings > Advanced > Virtual memory.)

## 5. Video memory spill

When your GPU's own memory is full, textures move into system RAM ("shared GPU memory") and add
to memory pressure. The report shows how much has spilled. Freeing system RAM gives that spill
room without lowering texture quality.

## What doesn't help

"RAM cleaner" and "standby list cleaner" tools mostly move the problem around: Windows already
reuses standby memory instantly. Closing the apps that actually hold memory is what works.

## If you still need more

`Optimize-VRChat.cmd -Mode Memory` recommends stricter avatar limits (fewer shown avatars,
smaller maximum avatar size). This does lower what you see, so it's opt-in.
