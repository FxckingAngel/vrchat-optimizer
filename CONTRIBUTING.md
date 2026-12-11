# Contributing

Thanks for helping keep this accurate.

## Ground rules

- **Official settings only.** Nothing that modifies, injects into or patches VRChat, or touches
  Easy Anti-Cheat. See [SAFETY.md](SAFETY.md). Such PRs will be closed.
- **Cite a source** for new settings or changed values: VRChat docs, release notes, vendor docs,
  or a reproducible benchmark (GPU, CPU, headset, world, before/after frame times).
- Keep advice reversible and say how to undo it.

## Script changes

- Keep it compatible with Windows PowerShell 5.1.
- Only write keys documented at https://docs.vrchat.com/docs/configuration-file, and update the
  validation table at the top of the script if VRChat changes a range.
- Test with `-WhatIf` and against a throwaway folder: `-ConfigDir C:\temp\vrc-test`.
