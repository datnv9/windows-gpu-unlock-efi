# Windows GPU Unlock — UEFI application on a dedicated ESP

Tensor-core unlock for NVIDIA GeForce **RTX 30-series (GA102)** on **Windows 11**, applied by a
small UEFI application on a dedicated internal EFI System Partition *before* Windows boots.

- **No test signing**, no kernel driver, no patched NVIDIA driver, **no USB stick required**.
- **No VBIOS flash** — a volatile register unlock; a full power cycle returns the card to stock.
- **Display stays on the integrated GPU**: the RTX 3090 has no monitor attached at boot and is
  free for AI training.
- Automatic mode: every **full shut down → power-on** unlocks and chain-loads Windows Boot Manager.
- Reference result on this repo's machine (EVGA RTX 3090 24 GiB, 420 W): **FP16 65.8 → 128 TFLOPS
  (≈1.95×)**, FP32 unchanged.

> **Experimental hardware modification.** It writes undocumented GPU registers. Use it at your own
> risk, only on your own hardware, and read [docs/SAFETY-AND-RECOVERY.md](docs/SAFETY-AND-RECOVERY.md)
> before running anything. This repository is a **per-machine port / worked template** — it is not a
> universal binary. Every value in `unlock/port-machine.h` must describe *your* machine.

**English** · [Tiếng Việt](README.vi.md)

---

## What this is (and is not)

This repository is a standalone port of the legacy UEFI unlock application `unlock/` from
[impacifist/Windows-GPU-UNLOCK](https://github.com/impacifist/Windows-GPU-UNLOCK) (base commit
`482596e`, GPL-2.0-only), which itself derives from
[Zagitta/gpu-unlock](https://github.com/Zagitta/gpu-unlock) and
[rough2515-hub/rtx3080-unlock-public](https://github.com/rough2515-hub/rtx3080-unlock-public).

In the upstream project the working LOCAL-profile flow is USB-only and requires the RTX to own the
boot display. This port keeps the same guarded unlock transaction but changes *where and how the
app runs and how it is configured per machine*:

| Feature | Upstream LOCAL USB headless | This port |
|---|---|---|
| Boot medium | FAT32 USB stick | existing dedicated FAT32 **ESP** |
| Display at boot | RTX 3090 must own the boot GOP | **AMD iGPU** owns the display; RTX has no monitor |
| Driver/test signing | not needed | not needed |
| Manual confirmation | U key each boot | optional: auto-arm build does it on cold boots |
| Windows handoff | wrapper chain-loads bootmgr | auto build chain-loads `bootmgfw.efi` itself |
| Machine data | generated `profile-local.h` (LOCAL pipeline) | `unlock/port-machine.h` constants |
| Video BIOS flash | no | no |

Why not the upstream LOCAL pipeline? On this reference machine the firmware reported a PciIo
attribute cache of `0x300` while the PCI command register had only memory decode (`0x0002`), and
the reference topology has its console on the AMD iGPU. Upstream refuses both by design (the
`CapturePermit` safety check and "RTX owns the only GOP"), and the legacy `unlock/` app is the
upstream path explicitly built for the iGPU display. See [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

## Reference machine (what is verified)

| | |
|---|---|
| Motherboard / BIOS | ASUS ROG STRIX B650E-E GAMING WIFI / 4005 |
| CPU / iGPU | AMD Ryzen 9 7950X (iGPU `1002:164e` / `1043:8877`, PCI bus 13) |
| GPU | EVGA GeForce RTX 3090 24 GiB, `10de:2204` / `3842:3987`, VBIOS `94.02.42.80.27` |
| GPU PCI / BAR0 | `0000:01:00.0` / `0xde000000` (16 MiB) |
| PROM SHA-256 | `d5c22baa858aca71dc1e425414fef1d8e5061f0f47e0273e2e2c707286331335` |
| Display | one 2560×1440 monitor on the motherboard iGPU; nothing on the RTX |
| Windows / NVIDIA driver | Windows 11 Pro for Workstations 26300 / 610.88 (32.0.16.1088) |
| Firmware | UEFI only (CSM off), Secure Boot off, test signing off, Fast Startup off |
| iGPU GOP display `_ADR` | `0x80010301` (the original B650M profile used `0x80010300`) |

Full evidence: [docs/EXAMPLE-B650EE-EVGA3090.md](docs/EXAMPLE-B650EE-EVGA3090.md).

## Repository layout

```
unlock/                 UEFI unlock application source (modified impacifist legacy app, GPL-2.0-only)
  port-machine.h        per-machine constants – edit this for your PC
  winboot.c             Windows Boot Manager chain-loader (auto mode)
  app.c app_io.c checks.c port.h ...  modified files
deps/edk2/MdePkg/Include  trimmed EDK2 headers (BSD-2-Clause-Patent)
port-build.ps1          build DIAG.EFI / UNLOCK.EFI / UNLOCK-AUTO.EFI
tools/
  stage-unlockesp.ps1   elevated staging of EFI + assets + boot entry (one-shot or auto)
  read-report.ps1       print the latest RUNxx\REPORT.TXT from an ESP
  restore-windows-first.ps1  recovery: Windows Boot Manager first, optional entry removal
  bench_gemm.py         FP16/FP32 GEMM benchmark (CuPy + cuBLAS)
docs/                   detailed guides (see below)
```

Not included: the five NVIDIA firmware binaries, VBIOS/PROM dumps, NVIDIA drivers, or any
partition-creation script. See [docs/ASSETS-AND-PREREQUISITES.md](docs/ASSETS-AND-PREREQUISITES.md).

## Documentation

| Document | What it covers |
|---|---|
| [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) | The guarded UEFI transaction, checks, auto mode, chain-load, source changes |
| [docs/PORTING-GUIDE.md](docs/PORTING-GUIDE.md) | **Step-by-step: adapt this to your own motherboard/GPU/driver** |
| [docs/ASSETS-AND-PREREQUISITES.md](docs/ASSETS-AND-PREREQUISITES.md) | Tools, five firmware assets, dedicated ESP, BIOS/Windows settings |
| [docs/DIAGNOSTIC-REFERENCE.md](docs/DIAGNOSTIC-REFERENCE.md) | Every field of the read-only diagnostic log and which constant it sets |
| [docs/SAFETY-AND-RECOVERY.md](docs/SAFETY-AND-RECOVERY.md) | Risks, stop conditions, recovery, F8/BCD/ESP fallback |
| [docs/BENCHMARKS.md](docs/BENCHMARKS.md) | How to measure, expected numbers, power limits |
| [docs/EXAMPLE-B650EE-EVGA3090.md](docs/EXAMPLE-B650EE-EVGA3090.md) | The worked reference machine: values, logs, results |
| [README.vi.md](README.vi.md) | Bản tiếng Việt (tóm tắt đầy đủ + hướng dẫn nhanh) |

## Quick start (for the reference machine or after you edited `port-machine.local.h`)

Prerequisites: LLVM 20.1.8 (`clang`, `lld-link`), Python 3.10+, the five firmware assets in
`.\assets\`, an existing **dedicated** FAT32 ESP (GPT type `c12a7328-f81f-11d2-ba4b-00a0c93ec93b`,
at least ~1 GiB, not the Windows ESP), Secure Boot off, CSM off, Fast Startup off, and no monitor
attached to the RTX 3090 at boot.

```powershell
# 1) build (add -Clang/-LldLink full paths if LLVM is not on PATH)
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Diag -Name DIAG.EFI
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Experimental -StockProfile entryLatchedSs1Full -Name UNLOCK.EFI
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Experimental -Auto -StockProfile entryLatchedSs1Full -Name UNLOCK-AUTO.EFI

# 2) from an ADMIN PowerShell: stage a one-shot read-only diagnostic run; then full shut down,
#    power on, and read <ESP>:\RTX3090-UNLOCK\RUN00\REPORT.TXT (or .\tools\read-report.ps1)
.\tools\stage-unlockesp.ps1 -EspGuid <YOUR-DEDICATED-ESP-GUID> -Efi .\out\DIAG.EFI -SkipAssets -OneShotTest

# 3) stage the manual unlock one-shot (first time: press Esc at the prompt = no writes)
.\tools\stage-unlockesp.ps1 -EspGuid <YOUR-DEDICATED-ESP-GUID> -Efi .\out\UNLOCK.EFI -Assets .\assets -OneShotTest

# 4) enable automatic mode (entry first in firmware boot order, Windows Boot Manager second)
.\tools\stage-unlockesp.ps1 -EspGuid <YOUR-DEDICATED-ESP-GUID> -Efi .\out\UNLOCK-AUTO.EFI -Assets .\assets -EnableAuto

# 5) verify performance in Windows
python .\tools\bench_gemm.py --n 4096 --runs 5
```

**For any other machine, follow [docs/PORTING-GUIDE.md](docs/PORTING-GUIDE.md)** — you must
collect your own diagnostic log and set the constants in `unlock/port-machine.h` (or a git-ignored
`unlock/port-machine.local.h`) first. Changing a constant to silence a failed check is not a port.

## Safety summary (read the full page before running)

- The app refuses to write anything until every preflight check passes (PCI config, display,
  BAR0, PROM hash, cold state, ownership, firmware assets).
- If the guarded transaction fails after arming, the app halts with
  `UNLOCK FAILED after arming. POWER OFF` — hold the power button, do not continue to Windows.
- The unlock is **volatile**: lost on power-off, sleep (S3), hibernate and usually restart.
  Use **Shut down → power on** when you need it.
- No VBIOS is flashed. Recovery from a failed boot: power off, F8 → **Windows Boot Manager**, or
  run `tools\restore-windows-first.ps1` from an elevated PowerShell.
- Unlocking is only about FP16/BF16/TF32 tensor math (AI training/inference). Games, FP32, FP8/INT8
  are unaffected. It does not bypass any software licence or protection.

## License

GPL-2.0-only (`LICENSE`). Attribution and third-party licenses: `THIRD_PARTY_NOTICES.md`,
`CREDITS.md`, `LICENSES/`. Not affiliated with or endorsed by NVIDIA, EVGA, ASUS, Zagitta,
impacifist or TianoCore.
