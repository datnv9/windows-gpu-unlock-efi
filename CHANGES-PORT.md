# Changes in this port (relative to impacifist/Windows-GPU-UNLOCK legacy `unlock/`)

Base: impacifist/Windows-GPU-UNLOCK `482596e329eea9a197279c32cb215a9530a13cf3` (legacy
`unlock/` application). All changes are GPL-2.0-only.

1. `unlock/port-machine.h` (new) — single per-machine constants header: GPU PCI identity,
   BAR0, usable VRAM, PROM SHA-256, AMD iGPU identity/bus/display `_ADR`, and the GPT
   signature bytes of the dedicated unlock ESP and the Windows ESP. `unlock/port-machine.local.h`
   (git-ignored) can override the committed values; the committed values are the worked
   example for the reference machine (placeholder ESP GUIDs).
2. `unlock/port.h` — includes `port-machine.h`; machine constants moved out of the source.
3. `unlock/app.c`
   - `PromCheck` reads the expected PROM hash from `GU_PROM_SHA256`.
   - `GU_AMD_BUS` / `GU_AMD_DISPLAY_ADR` values come from `port-machine.h` (the original
     upstream constants were bus 12 / ADR `0x80010300`; the reference machine is bus 13 /
     `0x80010301`).
   - `BarCheck` accepts the inclusive end `GU_BAR0_BASE + 0xffffff` (upstream only pinned
     the original machine's `0xf5ffffff`/`0x00ffffff`).
   - Optional diagnostic build (`-DGU_PORT_DIAG`): early console markers, step logging,
     raw GOP device-path logging, PROM.BIN dump, 20 s/30 s end pauses and a non-stopping
     read-only diagnostic flow.
   - Optional automatic mode (`-DGU_PORT_AUTO`): `Arm()` proceeds without the manual `U`
     prompt when all preflight checks pass; after a clean successful transaction (or a
     safe skip when preflight refuses before any write) `efi_main` chain-loads Windows Boot
     Manager via `GuBootWindows()`. If the transaction fails after arming, it prints
     `UNLOCK FAILED ... POWER OFF` and halts. If chain-load fails it returns `EFI_ABORTED` so
     the firmware tries the next boot option (Windows Boot Manager).
4. `unlock/app_io.c` / `unlock/app_io.h`
   - `GU_PORT_INTERNAL_ESP`: accept the image's disk/partition as log/asset media instead
     of requiring a USB device path; matches the dedicated ESP by GPT signature
     (`GU_UNLOCKESP_SIGNATURE`). `-DGU_PORT_ANY_MEDIA` used by this port accepts the boot
     volume unconditionally (the BCD boot entry is the gate).
   - `GU_PORT_DIAG` console diagnostics for each early failure.
   - `GuWriteRunFile()` to dump `PROM.BIN` in the diagnostic build (only for the local
     diagnostic; the normal unlock never writes the PROM).
5. `unlock/checks.c` — `GuDisplayPath()` checks the ACPI `_ADR` against
   `GU_AMD_DISPLAY_ADR` instead of the hard-coded `0x80010300`.
6. `unlock/winboot.c` (new, `GU_PORT_AUTO`) — locates the Windows ESP by GPT signature
   (`GU_WINDOWS_ESP_SIGNATURE`), reads `\EFI\Microsoft\Boot\bootmgfw.efi`, builds its
   device path and calls `LoadImage` + `StartImage`.
7. `port-build.ps1` (new) — standalone builder for the port (diag / manual experimental /
   automatic) with `verify_pe.py` checking.
8. `unlock/build.ps1` (upstream machine-pinned builder) removed from this copy; use
   `port-build.ps1`. Upstream tests remain for reference.
9. `tools/` — staging, recovery, report reader and benchmark scripts; `docs/` — full guide.
