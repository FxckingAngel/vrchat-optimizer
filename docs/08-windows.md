# 8. Windows

Only well-known, reversible Windows settings. No registry "debloat" packs, no service
disabling, no timer hacks: those often cause more problems than they solve.

| Setting | Where | Recommendation |
|---|---|---|
| Game Mode | Settings > Gaming > Game Mode | **On** |
| Graphics preference for VRChat | Settings > System > Display > Graphics > VRChat.exe | **High performance** (matters on laptops with two GPUs). The script's `-SetGpuPreference` does this for you |
| Background recording | Settings > Gaming > Captures | **Off** ("Record what happened") |
| Optimizations for windowed games | Settings > System > Display > Graphics > Default graphics settings | **On** (Windows 11) |
| Hardware-accelerated GPU scheduling | Same page | Test both. Usually best **on** with recent GPUs and drivers; turn it off if you get VR stutters |
| Power mode | Settings > System > Power | **Best performance** (desktop and laptop on charger) |
| Overlays | Discord, Steam, NVIDIA/AMD overlays | Disable the ones you don't use |

## Hardware and drivers

- Keep your GPU driver current. VR fixes land often.
- Enable **XMP/EXPO** in the BIOS so your RAM runs at its rated speed. VRChat is very
  sensitive to memory speed and CPU cache.
- **32 GB RAM** is recommended for busy instances; 16 GB works but pages in large events.
- Put VRChat and its cache on an **SSD** (see `cache_directory` in [config.json](03-config-json.md)).
- On laptops, play plugged in and select the dGPU / performance mode in the manufacturer's app.
