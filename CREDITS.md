# Credits

- **impacifist / Windows-GPU-UNLOCK** — the legacy UEFI unlock application (`unlock/`),
  its exact-card guard model, firmware-asset handling, and the docs that made this port
  possible. Upstream base: `482596e329eea9a197279c32cb215a9530a13cf3`.
- **Zagitta / gpu-unlock** — the CMP unlocker V67/PLM technique and the original Linux
  kernel module, plus the pinned firmware asset generator (`0ebdb1c6…`).
- **rough2515-hub / rtx3080-unlock-public** — the original UEFI unlock application work
  that the impacifist `unlock/` application is derived from.
- **TianoCore EDK2** — the BSD-2-Clause-Patent headers used to compile the EFI application.
- **The local-port author** (this repository) — per-machine UEFI port for the reference
  ASUS ROG STRIX B650E-E + EVGA RTX 3090 machine: internal-ESP media support, auto-arm,
  Windows Boot Manager chain-loading, per-machine constants header, tools and docs.

License: GPL-2.0-only for this repository. Third-party components keep their own licenses
(see `LICENSE`, `LICENSES/`, `THIRD_PARTY_NOTICES.md`).
