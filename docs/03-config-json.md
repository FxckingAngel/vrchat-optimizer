# 3. config.json

VRChat reads an optional `config.json` from:

```
%USERPROFILE%\AppData\LocalLow\VRChat\VRChat\config.json
```

It doesn't exist by default. The script in this repo creates or updates it for you, with a
backup. Official reference: [docs.vrchat.com/docs/configuration-file](https://docs.vrchat.com/docs/configuration-file).

## Options

| Key | Range | Default | Notes |
|---|---|---|---|
| `cache_size` | 30+ (GB) | 30 | Bigger cache = fewer re-downloads of worlds and avatars |
| `cache_expiry_delay` | 30+ (days) | 30 | Files not used for this long are deleted |
| `cache_directory` | any path | LocalLow folder | Put it on a fast SSD. Use `/` or `\\` in paths |
| `camera_res_width` | 1280–7680 | | Used when the camera is set to "Config File" |
| `camera_res_height` | 720–4320 | | |
| `screenshot_res_width` | 1280–3840 | | F12 screenshots |
| `screenshot_res_height` | 720–2160 | | |
| `camera_spout_res_width` / `_height` | 720p–4K | | Stream camera Spout2 output |
| `picture_output_folder` | any path | Pictures\VRChat | Where photos are saved |
| `picture_output_split_by_date` | true/false | true | `YYYY-MM` subfolders |
| `fpv_steadycam_fov` | 30–110 | | Steadycam vertical FOV; 65–70 for viewers |
| `disableRichPresence` | true/false | | Hide your world from Steam/Discord |

The cache can't be set below 30 GB, and lowering the number doesn't shrink an existing
cache straight away.

## Why the cache matters for performance

Every world and avatar is downloaded, then decompressed. When the cache is full, VRChat
throws things away and has to download them again next time, which shows up as hitches
when people load in. If you have the disk space, 100–200 GB on an SSD is a cheap win.

## What the optimizer sets

`Optimize-VRChat.cmd` picks these for your PC:

| Key | Value |
|---|---|
| `cache_size` | 200 GB with 400+ GB free on the cache drive, 100 GB with 200+, 50 GB with 100+, else 30. Never lowers a size you already set |
| `cache_expiry_delay` | 60 days |
| camera / screenshot resolution | 3840×2160 (1920×1080 on entry-level GPUs or 4 GB VRAM) |

8K camera photos (7680×4320) are possible if you set them yourself, but take a moment to
capture and are large files.

Add `-CacheDirectory "D:/VRChatCache"` to move the cache to a faster drive (the folder must exist).
