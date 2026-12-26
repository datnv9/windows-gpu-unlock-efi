# Porting guide — make it work on your own machine

This is a **per-machine port**. The repository ships the complete guarded UEFI unlock
application and a worked configuration for one reference PC; nothing in it can magically know
your board, GPU, VBIOS, iGPU or partition GUIDs. Porting means: collect your machine's values
with the read-only diagnostic build, put them in one header, rebuild, and validate stage by
stage — **not** removing checks or forcing a different card through someone else's profile.

Read [HOW-IT-WORKS.md](HOW-IT-WORKS.md) and [SAFETY-AND-RECOVERY.md](SAFETY-AND-RECOVERY.md)
first. Do only one change at a time and keep the recovery path (F8 → Windows Boot Manager) in
mind.

---

## 0. Workflow checklist

- [ ] Prerequisites: UEFI only, CSM off, Secure Boot off, Fast Startup off, monitor on AMD iGPU
      only (no monitor on RTX), dedicated FAT32 ESP created. ([ASSETS-AND-PREREQUISITES.md](ASSETS-AND-PREREQUISITES.md))
- [ ] Build **DIAG.EFI** (read-only).
- [ ] Stage DIAG one-shot (`-OneShotTest`), full **Shut down → power on**, read `REPORT.TXT`.
- [ ] Copy `unlock/port-machine.h` → `unlock/port-machine.local.h`, fill your values from the log.
- [ ] Prepare the five firmware assets in `.\assets\`.
- [ ] Rebuild DIAG with your values, re-run the diagnostic until it is clean.
      (`DIAG` is always read-only; it never writes the GPU.)
- [ ] Build **UNLOCK.EFI** (manual U) and **UNLOCK-AUTO.EFI** (auto).
- [ ] One-shot test with `UNLOCK.EFI`: first **Esc** (dry run, nothing written), read `REPORT.TXT`.
- [ ] One-shot test with `UNLOCK.EFI`: press **U** (real unlock), verify in Windows by benchmark.
- [ ] Stage `UNLOCK-AUTO.EFI` with `-EnableAuto`; full **Shut down → power on**; benchmark again.
- [ ] If something changes later (BIOS update, GPU/VBIOS, Windows reinstall → new ESP GUID,
      driver asset set) redo the diagnostic and rebuild.

Every *Shut down → power-on* then unlocks automatically; warm restarts may skip it safely.

---

## 1. Prerequisites (short form)

1. **Tools**: LLVM 20.1.8 (`clang` + `lld-link`), Python 3.10+, this repo. Optional: benchmark
   Python env (CuPy + CUDA 12 wheel libs).
2. **Firmware assets**: the five `*.bin` files in `.\assets\` (hashes in section 6 and
   `unlock/assets.json`). Generate them from your own NVIDIA inputs with `Zagitta/gpu-unlock`
   pinned at `0ebdb1c` — see [ASSETS-AND-PREREQUISITES.md](ASSETS-AND-PREREQUISITES.md#3-the-five-nvidia-firmware-assets-not-included-in-this-repo).
3. **Dedicated ESP**: a separate FAT32 partition (≥ 1 GiB, GPT type
   `c12a7328-f81f-11d2-ba4b-00a0c93ec93b`, not the Windows ESP). Record its GUID and the
   Windows ESP GUID.
4. **BIOS/Windows**: UEFI only (CSM off), Secure Boot off, iGPU is primary display, monitor(s)
   only on the iGPU, RTX 3090 has no monitor; Fast Startup off; BitLocker decrypted or key
   available.

## 2. Build and run the read-only diagnostic

Build:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Diag -Name DIAG.EFI `
  -Clang 'C:\Program Files\LLVM\bin\clang.exe' -LldLink 'C:\Program Files\LLVM\bin\lld-link.exe'
```

`-Diag` compiles with `GU_PORT_DIAG`: the app performs every check, logs much more, dumps
`PROM.BIN` into its run folder and pauses so you can read the screen; it **never arms** and never
writes the GPU. The committed `port-machine.h` defaults will not match your machine — that is
expected: the diagnostic collects what you need even when checks report `valid=0` / route=0.

Stage it for **one shot** and boot (elevated PowerShell):

```powershell
.\tools\stage-unlockesp.ps1 -EspGuid <YOUR-DEDICATED-ESP-GUID> -Efi .\out\DIAG.EFI -SkipAssets -OneShotTest
```

Then: **Start → Shut down** (fully off), power on, press nothing. The firmware runs the entry
once, the app logs to `<ESP>:\RTX3090-UNLOCK\RUN00\REPORT.TXT` (and later `RUN01`, …), then
Windows Boot Manager starts. Read the log:

```powershell
.\tools\read-report.ps1 -EspGuid <YOUR-DEDICATED-ESP-GUID>      # elevated
```

> If the dedicated ESP is already mounted with a letter, you can simply open
> `<letter>:\RTX3090-UNLOCK\RUN00\REPORT.TXT` in any editor/`Get-Content`.
> Always take the diagnostic after a **full shutdown**, never after a restart — the checks
> verify the power-on (cold) GPU state and the log values would differ.

## 3. Read the log → fill `unlock/port-machine.local.h`

Copy `unlock/port-machine.h` to `unlock/port-machine.local.h` (git-ignored; when present it is
included **instead** of the defaults). Keep `unlock/port-machine.h` untouched for git.

### 3.1 Mapping table

| `port-machine.h` macro | Where it comes from in `REPORT.TXT` | Reference example |
|---|---|---|
| `GU_BOARD_ID` | `config[00]` of the NVIDIA function (also `PCI target matches=1`): vendor:device dword | `220410de` → `0x220410deU` |
| `GU_BOARD_SUBSYSTEM` | config dword at offset `0x2c` = 11th dword (`config[20]` row's 4th value in the log) | `39873842` |
| `GU_BAR0_BASE` | `bar0 descriptor: ... min=0x...` (also `config[10]`, first dword, low nibble cleared) | `0xde000000ULL` |
| `GU_DEVICE_MEMORY_SIZE` | `... memory=0x6000` (MMIO `0x1183a4`, MiB) | `0x6000U` |
| `GU_PROM_SHA256` | `live PROM sha256=...` | `d5c22baa…1335` |
| `GU_AMD_ID` | `AMD GOP PCI parent: ... id=0x...` | `0x164e1002U` |
| `GU_AMD_SUBSYSTEM` | same line `subsystem=0x...` | `0x88771043U` |
| `GU_AMD_BUS` | `AMD GOP parent location: ... bus=...` | `13U` |
| `GU_AMD_DISPLAY_ADR` | `GOP[0] rawpath[...]` decode the `_ADR` node (see 3.2) | `0x80010301U` |
| `GU_UNLOCKESP_SIGNATURE` | GPT GUID of your dedicated ESP, converted to bytes (section 4 of prerequisites) | *(not published; placeholders in repo)* |
| `GU_WINDOWS_ESP_SIGNATURE` | GPT GUID of your Windows ESP, converted to bytes | *(not published)* |

### 3.2 Decoding the GOP path / `_ADR`

The diagnostic prints the raw GOP device path as hex, e.g. on the reference machine:

```
GOP[0] rawpath[36]=02010c00d041030a00000000 010106000108 010106000000 0203080001030180 7fff0400
```

Read it as UEFI device-path nodes (each node: type, sub-type, length little-endian, payload):

| Node hex | Meaning |
|---|---|
| `02 01 0c 00 d0 41 03 0a 00 00 00 00` | ACPI root `PNP0A03` (HID `0x0a0341d0`), UID 0 |
| `01 01 06 00 01 08` | PCI: device `0x08` (byte 5), function `0x01` (byte 4) — root port `08.1` |
| `01 01 06 00 00 00` | PCI: device 0, function 0 — the iGPU itself |
| `02 03 08 00 01 03 01 80` | ACPI `_ADR` node (`ACPI_ADR_DP`); dword at node+4 = **`0x80010301`** |
| `7f ff 04 00` | End of entire device path |

Notes:

- `GuDisplayPath()` accepts two path shapes: `[Pci(8,1), Pci(0,0), ADR==GU_AMD_DISPLAY_ADR, END]`
  (route 1) or `[Pci(1,1), Pci(0,0), ADR…]` (route 2, any ADR). The reference machine is route 1;
  only the ADR value is pinned by `GU_AMD_DISPLAY_ADR`.
- `GU_AMD_BUS` must equal `AMD GOP parent location: bus=N` and also the PCI bus where the iGPU's
  PCI function is found (`Get-PnpDeviceProperty ... DEVPKEY_Device_LocationInfo` in Windows).
- If the diagnostic reported `GOP result: valid=1 amd_physical=1` and `DIAG DisplayCheck=1` with
  the reference constants, your topology matches. If `valid=0`, check first that no monitor is
  attached to the RTX and the iGPU is the only GOP (`gops` count / `GOP enumeration ... handles=1`).

### 3.3 Config / target checks in the log

A clean target on the reference machine looks like:

```
PCI enumeration: status=0 handles=47
PCI target matches=1 status=0
target location: status=0
config[00]=220410de 00100002 030000a1 00800010
...
config[c0]=00000000 00000000 00050011 00b90000
...
target BDF=0:1:0.0 checks=1 pm=0x60 pcie=0x78 msi=0x68 msix=0
```

`checks=1` means `GuCheckConfig` accepted the device: class `0x030000` revision a1, command has
memory decode (`0x0002`) and no bus master, ROM BAR disabled, capability chain consistent.
If `checks=0`, the log shows which values differ (subsystem, BAR0, config dword `0xc8`, PCIe
capability...). The legacy app's `ConfigCheck` also requires `config[2]==0x030000a1`,
`config[0xc8/4]==0x00050011` and a PCIe Link control bit clear. Those are ASIC/driver-state
properties, not machine constants: if your card reports different values, stop and review —
do not edit checks to silence them.

### 3.4 Cold-state expectations (GA102)

At the diagnostic boot the log should show (reference):

```
cold state: chip=0xb72000a1 plm=0xffffff8f gfw=0x8b8f/0x3ff/0x10 WPR2_HI=0 SS0=0x12050056 SS1=0x6
DIAGNOSTIC PREFLIGHT ONLY: ... memory=0x6000 expected=0x6000
```

- `chip=0xb72000a1` is hard-coded in `ColdCheck` (GA102). Other chips are outside this app.
- `gfw=0x8b8f/0x3ff/0x10` = `GFW_PLM(0x118128) / GFW_BOOT(0x118234) / GFW_CPUCTL(0x110100)`,
  `plm=0xffffff8f` at `0x823804`, `WPR2_HI=0` means the card has not been initialised since
  power-on. If this differs, you did not do a true cold boot (use Shut down → power-on) or
  another driver initialised the card.
- `entryLatchedSs1Full` latches `SS0`/`SS1` at the first validated preflight and requires
  `SS1 ≤ 0xf`, `SS0 ≠ 0x88888888`, `SS0 ≠ 0xffffffff`, `(SS0 & 0xffff0000) ≠ 0xbadf0000`.
  Boot-time selectors vary per power-on (e.g. `0x12050056/6` here); no fixed SS0 is needed.
- `DIAG ColdCheck status=0x8000000000000006` (`EFI_NOT_READY`) in the **Diag** build is normal:
  the diagnostic flow is read-only and its cold check is informational. In the manual
  `UNLOCK.EFI` build, a clean boot reports `CHECK stage=diagnostic-cold-state status=0`.

### 3.5 Example `port-machine.local.h` (reference machine values)

```c
#pragma once
#define GU_PORT_MACHINE_NAME "my PC"
#define GU_BOARD_ID           0x220410deU
#define GU_BOARD_SUBSYSTEM    0x39873842U
#define GU_BAR0_BASE          0xde000000ULL
#define GU_DEVICE_MEMORY_SIZE 0x6000U
#define GU_PROM_SHA256        "d5c22baa858aca71dc1e425414fef1d8e5061f0f47e0273e2e2c707286331335"
#define GU_AMD_ID             0x164e1002U
#define GU_AMD_SUBSYSTEM      0x88771043U
#define GU_AMD_BUS            13U
#define GU_AMD_DISPLAY_ADR    0x80010301U
/* replace with YOUR dedicated ESP GUID bytes (Get-GuidBytes ...) */
#define GU_UNLOCKESP_SIGNATURE  { 0x.., ... 16 bytes ... }
/* replace with YOUR Windows ESP GUID bytes */
#define GU_WINDOWS_ESP_SIGNATURE { 0x.., ... 16 bytes ... }
```

## 4. Rebuild the diagnostic with your values

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Diag -Name DIAG.EFI `
  -Clang ... -LldLink ...
```

Stage one-shot again (omit `-SkipAssets` only if you already staged assets; the DIAG build does
not need them) and boot from a full shutdown. The new run (`RUN01`) should improve to:

```
DIAG FindTarget status=0
... checks=1 ...
AMD GOP parent location: status=0 seg=0 bus=<GU_AMD_BUS> dev=0 fn=0
AMD GOP PCI parent: status=0 id=<GU_AMD_ID> subsystem=<GU_AMD_SUBSYSTEM>
GOP result: valid=1 amd_physical=1
DIAG DisplayCheck=1
DIAG BarCheck status=0 bar_base=<GU_BAR0_BASE> bar_size=0x1000000
live PROM hash matched=1
DIAG PromCheck status=0
cold observed: ... memory=<GU_DEVICE_MEMORY_SIZE> ...
```

If a check is still refused, use the table in [DIAGNOSTIC-REFERENCE.md](DIAGNOSTIC-REFERENCE.md)
and the troubleshooting section below. Remember: every refusal happens **before** any GPU write.

## 5. Prepare the five firmware assets

Put the five `*.bin` files in `.\assets\` next to `port-build.ps1`. `tools/stage-unlockesp.ps1`
verifies size and SHA-256 against `unlock/assets.json`; `GuLoadAssets` verifies them again at
boot. If your driver/firmware family differs, you need matching assets and pins — this port
uses the GA102 610.43.03 family (the same one the upstream project used).

## 6. Build the real unlocks

```powershell
# manual-U build (first validation; asks "Press U to attempt once; Esc or 30-second timeout cancels.")
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Experimental -StockProfile entryLatchedSs1Full -Name UNLOCK.EFI -Clang ... -LldLink ...

# automatic build (no prompt; arms after the same preflight and chain-loads Windows)
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Experimental -Auto -StockProfile entryLatchedSs1Full -Name UNLOCK-AUTO.EFI -Clang ... -LldLink ...
```

Both must pass `verify_pe.py` (the build prints the SHA-256 and bytes). Keep `out\UNLOCK.EFI`,
`out\UNLOCK-AUTO.EFI`.

## 7. First manual test — dry run, then real unlock

**7a. Dry run with Esc (no GPU writes).**

```powershell
.\tools\stage-unlockesp.ps1 -EspGuid <GUID> -Efi .\out\UNLOCK.EFI -Assets .\assets -OneShotTest
```

Full shutdown → power on → wait. The screen shows the preflight messages and ends with:

```
EXPERIMENTAL MANUAL UNLOCK: profile=entryLatchedSs1Full exact RTX3090 24GB / AMD display / verified PROM and assets.
Press U to attempt once; Esc or 30-second timeout cancels.
```

Press **Esc** (or wait 30 s). It exits without writing. In `REPORT.TXT` the last lines should
show all stages up to `arming` with `status=0` and then `CHECK stage=arming
status=0x8000000000000015` (`EFI_ABORTED`), `FINAL ... attempted=0 driver_release=0 clean=1`.
(If instead it stops earlier, read the failing stage — see troubleshooting.)

**7b. Real unlock with U.**

Run the same one-shot command again (or reuse the same entry; one-shot was consumed), full
shutdown → power on → when the prompt appears press **U**. Expected log:

```
ARMED: one transaction is starting. Do not reset or remove the USB.
...
selector intent: SS0target=0x88888888 SS1entry=0x6 SS1target=0x8 (one SS1 write)
...
post-FLR GFW result: ... 
post-FLR SEC2 reset released, GSP halted, BME=0 pending=0 WPR2=1ffffe00:00000000 SS0=88888888 SS1=00000008
transaction result=0 containment=0 started=1 quiesced=1 fault=0 retained=0 maps=0 FLR=1
FINAL status=0 stage=transaction attempted=1 driver_release=1 clean=1
```

Then the app returns, the firmware continues to Windows (or choose Windows Boot Manager from
the boot menu). In Windows run the benchmark (section 9). **Do not reset/remove the ESP while
`ARMED`.**

**If anything goes wrong after arming**: the app prints `UNLOCK FAILED ... POWER OFF` (or halts)
— hold the power button until off; do not continue to Windows in that boot; report the log.
Recovery details: [SAFETY-AND-RECOVERY.md](SAFETY-AND-RECOVERY.md).

## 8. Enable automatic mode

After 7b succeeded and the benchmark confirms the gain:

```powershell
.\tools\stage-unlockesp.ps1 -EspGuid <GUID> -Efi .\out\UNLOCK-AUTO.EFI -Assets .\assets -EnableAuto
```

This makes the entry **first** in the firmware boot order and Windows Boot Manager second. Every
**Shut down → power-on** now: app runs → preflight → auto-arm → transaction → clean log →
chain-loads `\EFI\Microsoft\Boot\bootmgfw.efi` from the Windows ESP (identified by
`GU_WINDOWS_ESP_SIGNATURE`) → Windows. `RUNxx\REPORT.TXT` should show `AUTO ARM: all preflight
checks passed` and `FINAL status=0 stage=transaction ... clean=1`.

- Warm **Restart**: the app will usually skip the unlock (not a cold GPU state) and still
  chain-load Windows; the card may be locked afterwards. Full shutdown → power-on to unlock.
- **Sleep/hibernate** loses the unlock (GPU powered off); the app is not involved. Avoid sleep
  during training runs or do a full Shut down → power-on afterwards.
- If the transaction fails **after arming** in auto mode, the app halts with `UNLOCK FAILED after
  arming. POWER OFF` — hold power; the next cold boot retries.
- If chain-loading Windows Boot Manager fails, the app returns `EFI_ABORTED` so the firmware
  tries the next boot option (normally Windows Boot Manager). If you see this repeatedly, check
  `GU_WINDOWS_ESP_SIGNATURE`.

## 9. Verify performance

Install the benchmark env (see prerequisites) and run:

```powershell
python .\tools\bench_gemm.py --n 4096 --runs 5
# if CuPy + CUDA wheel libs live in a separate folder:
python .\tools\bench_gemm.py --n 4096 --runs 5 --env-dir E:\bench-env
# sustained check with power/clock/throttle sampling (30 s):
python .\tools\bench_gemm.py --n 8192 --runs 1 --sustained 30 --monitor --env-dir E:\bench-env
```

Expected on an RTX 3090 (FP32 accumulate): locked FP16 ≈ 65 TFLOPS, unlocked ≈ 124–129 TFLOPS
(≈1.9–2.0×), FP32 ≈ 26 TFLOPS unchanged. The sustained test shows whether you are power-limited
(`clocks_throttle_reasons.active = 0x4`, SW power cap, at the VBIOS power limit; on the reference
EVGA card default 420 W, max 450 W). See [BENCHMARKS.md](BENCHMARKS.md).

## 10. Removing / restoring

- Keep Windows Boot Manager first / remove the auto order:
  `.\tools\restore-windows-first.ps1` (elevated) — moves Windows Boot Manager back to the front
  and clears the one-shot bootsequence. Add `-RemoveEntry` to delete the unlock entry saved in
  `out\stage-state.json`.
- Delete files from the dedicated ESP (`\EFI\BOOT\BOOTX64.EFI`, `\RTX3090-UNLOCK\`) or revert the
  partition to a data partition if you no longer want it.
- BCD backups exported by the staging script: `out\bcd-backup-*.bcd`
  (`bcdedit /import <file>` restores the whole store if ever needed).
- Nothing is written to the VBIOS; once Windows boots normally the card is stock again after a
  power cycle.

## 11. What needs code work beyond these constants

This app intentionally refuses anything outside its reviewed shape. If your machine differs in
these ways you need source changes and your own validation (not just a constant edit):

- non-GA102 GPU (chip check hard-coded to `0xb72000a1`; firmware assets are GA102 610.43.03);
- NVIDIA display function not at `0000:01:00.0` (segment 0 / bus 1 / device 0 / function 0 is
  pinned in `checks.c` and `app.c`);
- Intel iGPU / no iGPU / monitors on the RTX / multi-GPU / hybrid laptops (the display check
  accepts only the AMD iGPU GOP and exactly one GOP);
- a different `config[0xc8]` or PCIe-link state than the config checks expect;
- different firmware asset hashes (e.g. another driver family): `unlock/assets.json`,
  `unlock/app_io.c` asset specs and the FWSEC/layout code must be reviewed.

## 12. Troubleshooting quick table

| Symptom / log line | Meaning | What to do |
|---|---|---|
| No new `RUNxx` folder / screen error before any text | app did not start: wrong ESP GUID/partition, path not `\EFI\BOOT\BOOTX64.EFI`, or entry invalid | re-run staging; check `out\stage-state.json`, `bcdedit /enum {guid}`, partition is FAT32 ESP and files exist |
| `DIAG FindTarget status=...` / `checks=0` | PCI identity/command/caps/BAR mismatch | check config log; machine constants wrong or card differs (see 3.3) |
| `GOP result: valid=0 amd_physical=0` / `route=0` | display topology mismatch | monitor on RTX? >1 GOP? wrong `GU_AMD_BUS`/`GU_AMD_DISPLAY_ADR`; decode raw path |
| `AMD GOP PCI parent` id/subsystem mismatch | wrong `GU_AMD_ID` / `GU_AMD_SUBSYSTEM` or bus | fill from the log |
| `bar0 descriptor ... status!=0` | BAR base/size differs | set `GU_BAR0_BASE`; CSM must be off; re-run diagnostic after any BIOS/ReBAR change |
| `live PROM hash matched=0` | wrong `GU_PROM_SHA256` or different VBIOS | set from `live PROM sha256=...`; different VBIOS → redo port |
| `cold state` check fails, `status=...` at `diagnostic-cold-state` | not a true cold boot / card already initialised / selectors already `0x88888888` | full Shut down → power-on; do not use Restart; power off if needed |
| `CHECK stage=ownership ... status!=0` | RTX PCI controller owner not found/foreign | read `ownership:` lines; another driver owns the GPU — stop and report |
| `asset ...` errors | missing/corrupt firmware blobs | verify `\RTX3090-UNLOCK\ASSETS\*` hashes; re-stage `-Assets` |
| `UNLOCK FAILED after arming. POWER OFF` | transaction failed after `ARMED` | hold power, power off; do not continue to Windows; keep the log for analysis |
| Boot halts with message / black after unlock attempt | `Halt()` (cleanup not proven) | hold power; power cycle; the next boot starts stock |
| Windows starts but benchmark shows locked values | boot was warm (Restart) or preflight skipped | full Shut down → power-on; verify `RUNxx\REPORT.TXT` shows `AUTO ARM` + `FINAL status=0` |
| `Windows Boot Manager chain-load failed; returning to firmware next boot option` | `GU_WINDOWS_ESP_SIGNATURE` wrong or bootmgfw missing | check GPU Windows ESP GUID; firmware should still start Windows next; fix and rebuild |
| Need emergency recovery | — | power off; at power-on F8 → **Windows Boot Manager**; from elevated PowerShell `.\tools\restore-windows-first.ps1` |

For every refusal **before** `ARMED` no GPU write happened: fixing the log cause and retrying
from a new full shutdown is safe. After `ARMED`, treat any failure as a power-off-required state.
