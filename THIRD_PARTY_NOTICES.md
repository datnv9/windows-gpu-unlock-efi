# Third-party notices and provenance

This repository contains a modified copy of the legacy UEFI unlock application
`unlock/` from [impacifist/Windows-GPU-UNLOCK](https://github.com/impacifist/Windows-GPU-UNLOCK)
at commit `482596e329eea9a197279c32cb215a9530a13cf3` (2026-12-15), licensed
**GPL-2.0-only** (see `LICENSE`).

That upstream application in turn credits and derives from:

- [rough2515-hub/rtx3080-unlock-public](https://github.com/rough2515-hub/rtx3080-unlock-public/tree/a08254d269af30ace9e57237abd3d8e6c261e8f5)
  — the original UEFI unlock application lineage.
- [Zagitta/gpu-unlock](https://github.com/Zagitta/gpu-unlock/tree/0ebdb1c6308b6a2072be5bf04513472942541956)
  at `0ebdb1c6308b6a2072be5bf04513472942541956`, **GPL-2.0-only** — the unlock engine
  (`unlock/vendor/unlock_610.*`, `prep_610.*`, `layout_610.*`, `vbios_610.*`, `gfw_eval.*`,
  `diagnostic.h`) and the firmware-asset generation procedure.
- [TianoCore EDK2](https://github.com/tianocore/edk2/tree/c1415771ac592ad8509351c46cd3cda4f38d7d52)
  at `c1415771ac592ad8509351c46cd3cda4f38d7d52` — trimmed headers under
  `deps/edk2/MdePkg/Include/`, licensed **BSD-2-Clause-Patent**; license text in
  `LICENSES/EDK2-BSD-2-Clause-Patent.txt`.
- License texts kept in `LICENSES/`: EDK2 BSD-2-Clause-Patent, NVIDIA Driver License
  Agreement, NVIDIA MIT, CMP40HX MIT (exactly as shipped by the upstream project).

The additions and modifications in this repository (per-machine constants header,
internal-ESP media support, automatic arming, Windows Boot Manager chain-loading,
diagnostic build options, build/staging/benchmark tools and documentation) are released
under **GPL-2.0-only** as well. A summary is in `CHANGES-PORT.md`.

## Not included

NVIDIA firmware blobs (the five `*.bin` assets), VBIOS/PROM dumps, NVIDIA drivers or any
other proprietary NVIDIA binary are **not** distributed here. To use this project you must
generate the five firmware assets on your own machine from your own legally obtained NVIDIA
inputs following the pinned instructions of `Zagitta/gpu-unlock` (commit
`0ebdb1c6308b6a2072be5bf04513472942541956`, `firmware/`). Expected sizes and SHA-256 hashes
are in `unlock/assets.json`. NVIDIA firmware remains subject to NVIDIA's own terms.

This is an independent community experiment. It is not affiliated with, sponsored by or
endorsed by NVIDIA, EVGA, ASUS, Zagitta, impacifist, or TianoCore.
