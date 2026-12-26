# Worked example — ASUS ROG STRIX B650E-E + EVGA RTX 3090

This is the machine the port was built and verified on (2026-12-25). It shows what "done"
looks like; your values will differ (use [PORTING-GUIDE.md](PORTING-GUIDE.md)).

## Machine

| Item | Value |
|---|---|
| Motherboard / BIOS | ASUS ROG STRIX B650E-E GAMING WIFI, BIOS 4005 (AMI), UEFI only, CSM off |
| CPU | AMD Ryzen 9 7950X (16C/32T), iGPU Radeon 1002:164e / 1043:8877, PCI bus 13 |
| GPU | EVGA GeForce RTX 3090 24 GiB, 10de:2204 / 3842:3987, VBIOS 94.02.42.80.27 |
| GPU PCI / BAR0 | 0000:01:00.0, BAR0 0xde000000 (0xde000000–0xdeffffff) |
| PROM SHA-256 | `d5c22baa858aca71dc1e425414fef1d8e5061f0f47e0273e2e2c707286331335` |
| NVIDIA driver | 610.88 (32.0.16.1088), power limit default 420 W / max 450 W |
| Display | one 2560×1440 monitor on the motherboard iGPU; **no monitor on the RTX** |
| Windows | Windows 11 Pro for Workstations, build 26300, UEFI |
| Security | Secure Boot OFF, test signing OFF, BitLocker OFF, Fast Startup OFF |
| Dedicated ESP | ~1.9 GiB FAT32 ("UNLOCKESP"), GPT type ESP, not the Windows ESP (GUIDs not published) |

The Windows-iGPU-only topology was the whole point: the RTX 3090 has no monitor and is free
for AI training; the display stays on the Radeon iGPU.

## Diagnostic values (`DIAG.EFI`, iGPU-only boot)

```
GOP enumeration: status=0 handles=1
GOP[0] path_status=0 route=1 framebuffer=0xf810000000 bytes=14745600 mode=0 max_mode=14 info_bytes=36 console=0
GOP[0] rawpath[36]=02010c00d041030a0000000001010600010801010600000002030800010301807fff0400
GOP[0] format=1 size=2560x1440 stride=2560
GOP result: valid=1 amd_physical=1
bar0 descriptor: type=0 granularity=32 min=0xde000000 max=0xdeffffff length=0x1000000 translation=0
live PROM sha256=d5c22baa858aca71dc1e425414fef1d8e5061f0f47e0273e2e2c707286331335 promo_sig=55aa
cold state: chip=0xb72000a1 plm=0xffffff8f gfw=0x8b8f/0x3ff/0x10 WPR2_HI=0 SS0=0x12050056 SS1=0x6
... memory=0x6000 ...
target BDF=0:1:0.0 checks=1 pm=0x60 pcie=0x78 msi=0x68 msix=0
AMD GOP parent location: status=0 seg=0 bus=13 dev=0 fn=0
AMD GOP PCI parent: status=0 id=0x164e1002 subsystem=0x88771043
```

Why the diagnostics were needed (and why the upstream LOCAL profile did not fit):

- A first capture with the 1080p monitor also connected to the RTX showed **2 GOPs**
  (`gops=2`, an NVIDIA 1920×1080 GOP + AMD 2560×1440): the LOCAL generator and this app both
  refuse that topology. Disconnecting the RTX monitor gives `gops=1` (AMD only).
- The upstream LOCAL profile generator refused the captures with
  `pci-attributes value=0x300` vs PCI command `0x0002` (attribute-cache mismatch, a known
  upstream issue), independently of the display. This port therefore uses the legacy `unlock/`
  app with an internal ESP instead of the LOCAL pipeline (see [HOW-IT-WORKS.md](HOW-IT-WORKS.md)).

## Build outputs (this machine's build)

| File | Bytes | SHA-256 |
|---|---:|---|
| `out\UNLOCK-AUTO.EFI` (deployed) | 69632 | `aab1198cc1c149d2ca6082c57c77c8385175271330343b812a09be189c8e3abe` |
| `out\UNLOCK.EFI` (manual U) | 68608 | `e48d9457239c7466777fb10213eb0b99a0ee79bff7f34efa7c5eaef27679dddd` |

The committed `unlock/port-machine.h` holds the hardware constants above (the two ESP GPT
GUIDs are intentionally placeholders; the private GUID values live in `port-machine.local.h`
on the machine). Rebuilding from the public source with the same local header reproduces the
same binary bytes.

Deployed layout on the dedicated ESP:

```
\EFI\BOOT\BOOTX64.EFI        = UNLOCK-AUTO.EFI
\RTX3090-UNLOCK\ASSETS\      five firmware blobs (hashes in unlock/assets.json)
\RTX3090-UNLOCK\RUN02\REPORT.TXT   manual-U successful unlock
\RTX3090-UNLOCK\RUN03\REPORT.TXT   automatic successful unlock (after cleanup)
```

Firmware boot order: `GPU Unlock Auto (UNLOCKESP)` first; Windows Boot Manager second.

## Boot flow verified

1. **Manual test build** (`UNLOCK.EFI`), one-shot boot from full shutdown. The preflight
   passed every stage (display, BAR0, PROM, cold state, ownership deferred, assets, arming),
   the operator pressed **U**, the NVIDIA GOP owner was disconnected, the transaction ran:
   `FWSEC ... selector intent ... pre-FLR ss0=0x88888888 ss1=0x8 ... post-FLR ... SS0=88888888
   SS1=00000008 ... transaction result=0 containment=0 started=1 quiesced=1 fault=0 retained=0
   maps=0 FLR=1`, `FINAL status=0 stage=transaction attempted=1 driver_release=1 clean=1`.
2. **Automatic build** (`UNLOCK-AUTO.EFI`), default boot entry, full shutdown → power-on,
   nothing pressed: `AUTO ARM: all preflight checks passed; starting one guarded transaction
   without manual U.` → same clean transaction → `Starting Windows Boot Manager...` (chain-load
   from the Windows ESP) → Windows booted without a reset.

## Benchmark results (CuPy 14.3.0 + cuBLAS 12.9 wheels, n=4096)

| State | FP16 (TFLOPS) | FP32 (TFLOPS) |
|---|---|---|
| Locked, before any unlock | 64.8 / 65.8 / 65.8 | 25.9 / 25.9 / 25.8 |
| Unlocked (manual boot) | 128.4 / 128.2 / 128.2 | 26.2 / 26.1 / 26.1 |
| Unlocked (auto boot) | 128.0 / 128.2 / 128.2 | 26.1 / 25.9 / 25.9 |
| Unlocked retest (auto boot) | 127.9 / 127.6 / 127.2 / 126.0 / 126.1 (median 127.2); 8192³: 128.7 | 26.1 / 25.8 / 25.7 (median 25.8) |

Sustained 30 s FP16 8192³: **123.6 TFLOPS**, average 411.3 W / max 419.8 W of 420 W, SM clock
average 1548 MHz, 63 °C, throttle reason `0x4` (SW power cap). Details and Linux comparison in
[BENCHMARKS.md](BENCHMARKS.md).

## Notes and limits observed

- The unlock did not persist across a **Restart** if the GPU stays warm; a full **Shut down →
  power-on** is the reproducible way to get the auto unlock. Sleep is not supported (GPU off).
- On this board the AMD iGPU GOP path ends with `_ADR 0x80010301`; the upstream B650M profile
  had `0x80010300`. Both the ADR and the iGPU bus (13 vs 12) are in `port-machine.h`.
- The NVIDIA GOP driver (`nvgop`) was loaded even without a monitor (`version 0x60009`, no GOP
  handle). The app claims the controller exclusively after arming and disconnects that owner
  before the transaction; `ownership` preflight logs show the release candidate.
- This is one ASUS BIOS (4005) + one EVGA VBIOS. Other BIOSes/VBIOSes/cards are unverified;
  use the diagnostic build and expect pins or topology to differ.
