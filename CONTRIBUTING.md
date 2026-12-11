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
- Only write keys documented at https://docs.vrchat.com/docs/configuration-file.
- Every change must be recorded in the backup manifest before it's made, and undone by `-Restore`.
- Run `tests\Run-Tests.ps1` (apply and restore against throwaway folders) and try `-ReportOnly`
  on your own PC.
- GPU tiers live in `Get-GpuTier`. When adding a GPU, include where it sits relative to cards
  already listed.
