# 9. Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| Jagged edges | Low MSAA / low resolution | MSAA x4–x8, then supersampling (DLDSR/VSR or SteamVR per-app resolution) |
| Shimmer on fences, grass, sparkly shaders | Texture/shader aliasing (MSAA can't fix it) | Higher render resolution, 16x AF, High quality texture filtering |
| Blurry menus and text | FXAA or MLAA forced in the driver | Turn off driver FXAA/MLAA |
| Crawling, over-sharp edges | Driver or streaming-app sharpening too high | Lower or turn off sharpening |
| Low FPS only in crowded instances | Other avatars (CPU) | Block Very Poor avatars, Maximum Shown Avatars, Hide Avatars Beyond, Shield Level Normal |
| Low FPS in an empty world | World or settings (GPU) | Lower mirror resolution, shadows, MSAA or render resolution |
| Hitch whenever someone loads in | Avatar download/decompress, small cache | Bigger `cache_size` on an SSD, Maximum Download Size |
| Stutter after a while in VR | GPU downclocking, thermal limits | "Prefer maximum performance", check temperatures |
| Video players black or stuttering | Video decoding | Try `--disable-hw-video-decoding` (CPU heavy), then remove it again |
| Crackling audio | Process priority set to High | Use `--process-priority=1` or remove it |
| Worse performance after `--affinity` | Wrong mask for your CPU | Remove `--affinity` |
| Something broke after using this repo | | Double-click `Restore-VRChat.cmd`, clear your launch options, reset the driver profile for VRChat.exe |

## Reading where the bottleneck is

- **VR:** SteamVR > Developer > Frame Timing. If CPU frame time is over budget, it's avatars or
  the world's scripts; GPU settings won't help. If GPU frame time is over budget, lower
  resolution or MSAA.
- **Desktop:** NVIDIA App / Adrenalin performance overlay. GPU usage under ~90% with low FPS
  means you're CPU-limited.

## When VRChat itself is the limit

The optimizer reads VRChat's own performance log. If it says **CPU-limited**, each frame waits on
one CPU thread that runs every visible avatar's bones, physics and animators. That's how VRChat
works today, and no setting outside the game removes it. In that situation:

- Lowering graphics or resolution doesn't raise FPS, so keep detail high.
- Turn on **Use Impostor as Fallback** (Settings > Avatars) so blocked avatars look like
  themselves at low cost.
- Use the launch options it suggests (above-normal priority; on Intel 12th-14th gen, `--affinity`
  to keep VRChat on the Performance cores).
- Free RAM before playing, and restart VRChat after a few hours of world hopping.
- Hardware that helps most: dual-channel memory, then a CPU with more cache (AMD X3D chips are the
  strongest for VRChat).
