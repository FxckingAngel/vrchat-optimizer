# 2. Launch options

Launch options are official command-line flags documented by VRChat:
[docs.vrchat.com/docs/launch-options](https://docs.vrchat.com/docs/launch-options).

**Where to put them**

- **Steam:** right-click VRChat > Properties > General > Launch Options.
- **Meta / Oculus PC app:** make a shortcut to `VRChat.exe` and add the options after the
  path in the shortcut's Target field.
- Quest standalone does not support launch options.

## Recommended sets

Most people need **none** of these. Start with nothing, then add one at a time.

**Desktop, high refresh monitor**
```
--fps=144
```
Replace 144 with your monitor's refresh rate. `--fps=0` removes the cap (useful for testing,
wasteful for normal play).

**Busy PC (Discord, OBS, browser open while playing)**
```
--process-priority=1 --main-thread-priority=1
```
Above Normal. Avoid `2` (High): it can starve audio, Steam and your headset's own
compositor, causing crackling or tracking hitches.

**AMD Ryzen with two CCDs and 3D V-Cache (7900X3D, 7950X3D, 9900X3D, 9950X3D)**
```
--affinity=FFFF
```
Keeps VRChat on the first 16 threads (the V-Cache CCD on the 16-core parts). On a 12-core
X3D the V-Cache CCD has 12 threads, so use `--affinity=FFF`. Only do this if AMD's chipset
driver and Game Mode aren't already parking cores correctly, and **remove it if performance
gets worse**. Never use affinity on a single-CCD CPU (7800X3D, 9800X3D, Intel): it can only
make things slower.

## Full reference (performance-related)

| Option | What it does |
|---|---|
| `--fps=X` | FPS cap. Default 90 on desktop, headset maximum in VR |
| `--no-vr` | Force desktop mode |
| `--process-priority=N` | -2 Idle … 0 Normal … 2 High |
| `--main-thread-priority=N` | Same scale, for Unity's main thread |
| `--affinity=HEX` | Bitmask of CPU threads VRChat may use (`FFFF` = first 16) |
| `--enable-hw-video-decoding` | Hardware video decoding (already the default on Windows) |
| `--disable-hw-video-decoding` | Software decoding. Uses CPU; only for broken video players |
| `--enable-amd-stutter-workaround` | AMD GPU stutter workaround. VRChat's docs **don't recommend** it; test only if you have AMD-specific stutter |
| `-screen-width N -screen-height N` | Start at this resolution (must be one your display supports) |
| `-screen-fullscreen 0/1` | Windowed / fullscreen |
| `-monitor N` | Which monitor (1-based) |

Debug flags such as `--enable-sdk-log-levels` and `--enable-udon-debug-logging` make the
log file huge and **lower** performance. Leave them off unless you're debugging.

VRChat warns that Unity's `-force-*` options can stop the game from working. Don't use them.
