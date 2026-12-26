# Diagnostic reference (`DIAG.EFI` / `REPORT.TXT`)

`DIAG.EFI` (`port-build.ps1 -Diag`) is a **read-only** build: it performs every preflight check,
logs much more than the unlock build, writes `PROM.BIN` next to the report and pauses so the
screen can be read. It never arms the transaction.

Each boot gets a new folder on the dedicated ESP:

```
<ESP>:\RTX3090-UNLOCK\RUN00\REPORT.TXT
<ESP>:\RTX3090-UNLOCK\RUN00\PROM.BIN      (diagnostic only; 1 MiB VBIOS PROM dump)
<ESP>:\RTX3090-UNLOCK\ASSETS\...          (five firmware assets for unlock builds)
```

`RUN00`, `RUN01`, … are allocated in order. Delete old RUN folders if you want to start from
`RUN00` again. Keep `PROM.BIN` and raw dumps private — they contain your card's VBIOS.

## Sample (trimmed) from the reference machine

```
RTX3090 AMD read-only cold-state preflight
RUN01
Cannot arm: GPU writes, DMA, reset and driver release are blocked.
PORT-DIAG build: read-only card/display/firmware capture for UNLOCKESP port
PCI enumeration: status=0 handles=47
PCI target matches=1 status=0
target location: status=0
config[00]=220410de 00100002 030000a1 00800010
config[10]=de000000 0000000c 000000f0 0000000c
config[20]=000000f8 0000f001 00000000 39873842
config[30]=df000000 00000060 00000000 000001ff
config[40]=39873842 00000000 00000000 00000000
config[50]=00000000 00000001 0023d6ce 00000000
config[60]=48036801 00000008 00807805 00000000
config[70]=00000000 00000000 0012b410 112c8de1
config[80]=00092930 00454d04 11040042 00000000
config[90]=00000000 00000000 00000000 00070813
config[a0]=00001400 0180001e 001f0004 00000000
config[b0]=00000000 01140009 00000000 00000000
config[c0]=00000000 00000000 00050011 00b90000
config[d0]=00ba0000 00000000 00000000 00000000
config[e0]=00000000 00000000 00000000 00000000
config[f0]=00000000 00000000 00000000 00000000
target BDF=0:1:0.0 checks=1 pm=0x60 pcie=0x78 msi=0x68 msix=0
DIAG FindTarget status=0
...
GOP enumeration: status=0 handles=1
GOP[0] path_status=0 route=1 framebuffer=0xf810000000 bytes=14745600 mode=0 max_mode=14 info_bytes=36 console=0
GOP[0] rawpath[36]=02010c00d041030a0000000001010600010801010600000002030800010301807fff0400
GOP[0] format=1 size=2560x1440 stride=2560
GOP result: valid=1 amd_physical=1
CHECK stage=display status=0
bar0 query: status=0
bar0 descriptor: type=0 granularity=32 min=0xde000000 max=0xdeffffff length=0x1000000 translation=0
CHECK stage=bar0 status=0
live PROM sha256=d5c22baa858aca71dc1e425414fef1d8e5061f0f47e0273e2e2c707286331335 promo_sig=55aa
PROM.BIN write status=0
live PROM hash matched=1
CHECK stage=prom status=0
cold state: chip=0xb72000a1 plm=0xffffff8f gfw=0x8b8f/0x3ff/0x10 WPR2_HI=0 SS0=0x12050056 SS1=0x6
DIAGNOSTIC PREFLIGHT ONLY: chip baseline=UNKNOWN SS0 baseline=UNKNOWN memory=0x6000 expected=0x6000; cannot arm; ...
DIAG ColdCheck status=0x8000000000000006
DIAG ReadConfig status=0
FINAL status=0 stage=diag-target attempted=0 driver_release=0 clean=1
```

`DIAG ColdCheck status=0x8000000000000006` (`EFI_NOT_READY`) is **expected in the DIAG build**:
its cold check is informational and it never arms. In the experimental `UNLOCK.EFI` build, a
clean cold boot reports `CHECK stage=diagnostic-cold-state status=0`.

## Field reference

### Target / PCI configuration

| Line | Meaning | Used as |
|---|---|---|
| `PCI enumeration: ... handles=N` | number of PCI handles | informational |
| `PCI target matches=1` | exactly one function matched `GU_BOARD_ID` (vendor:device) | must be 1 |
| `PCI target matches=0` | no / several matches | wrong `GU_BOARD_ID` or card not at segment0/bus1/dev0/fn0? (the scan matches only the id dword; `FindTarget` accepts the first id match, then `ConfigCheck` requires bus1/dev0/fn0) |
| `config[00]=<d0> <d1> <d2> <d3>` | first 16 config dwords starting at offset 0x00; each row has four dwords at offsets `row+0, +4, +8, +c` | `d0` = vendor:device (`GU_BOARD_ID`, little-endian dword) |
| `config[10]` | offset 0x10: BAR0, BAR1, … | BAR0 = first dword with low 4 bits cleared (`GU_BAR0_BASE`); here `de000000` |
| `config[20]` | offset 0x20: … third dword (offset 0x28) is the CardBus CIS pointer; **4th dword (offset 0x2c)** is subsystem | `GU_BOARD_SUBSYSTEM` = `39873842` (device `0x3987`, vendor `0x3842`) |
| `config[30]` | offset 0x30: expansion ROM base (`df000000`); dword at 0x34 holds the capability pointer in its low byte (`0x60`) | cap pointer `0x60` → PM at 0x60, PCIe at 0x78, MSI at 0x68 |
| `target BDF=0:1:0.0 checks=1 pm=0x60 pcie=0x78 msi=0x68 msix=0` | `GuCheckConfig` accepted the device; capability offsets found | `checks=1` required |
| `target BDF=...` if `checks=0` | a config sanity rule failed | review `GuCheckConfig` in `unlock/checks.c` — ASIC/firmware property, not a machine constant |

What `GuCheckConfig` checks (must all hold): class/revision byte `0x030000a1`; header type
device; subsystem == `GU_BOARD_SUBSYSTEM`; command has MEM decode enabled and **bus master
disabled**; expansion-ROM BAR bit 0 = 0; status has a capability list bit; the capability chain
is a valid, non-overlapping chain of PM / MSI / MSI-X / PCIe / vendor capabilities; PM capability
in D0; PCIe capability present (v1/v2) with device-control bit 28 = 1 and no link-control bit
15; MSI enable clear; MSI-X table size etc. Capability pointer chain ends at 0.

### Display (`DisplayCheck`)

| Line | Meaning |
|---|---|
| `GOP enumeration: status=0 handles=1` | one Graphics Output Protocol handle. The reference expects exactly one: the AMD iGPU. A monitor on the RTX adds an NVIDIA GOP → fail |
| `GOP[0] path_status=0 route=1 ... console=0` | `path_status`: device-path protocol read; `route` from `GuDisplayPath` (`1` = route shape root→`Pci(8,1)`→`Pci(0,0)`→ADR→end, `2` = `Pci(1,1)`→`Pci(0,0)`→ADR…); `console` = whether the GOP handle is the UEFI console handle (0 here: the AMI text console is separate) |
| `GOP[0] rawpath[36]=...` | raw device path bytes (diagnostic build only) — decode the ADR node, see [PORTING-GUIDE §3.2](PORTING-GUIDE.md#32-decoding-the-gop-path-_adr) |
| `GOP[0] format=1 size=2560x1440 stride=2560` | GOP mode info (pixel format 1 = BGR, 2560×1440) |
| `AMD GOP parent location: status=0 seg=0 bus=13 dev=0 fn=0` | the AMD iGPU PCI location parsed from the GOP path; `bus` must equal `GU_AMD_BUS` |
| `AMD GOP PCI parent: status=0 id=0x164e1002 subsystem=0x88771043` | LCD id/subsystem read through that PCI handle; must equal `GU_AMD_ID` / `GU_AMD_SUBSYSTEM` |
| `GOP result: valid=1 amd_physical=1` | **the display check passed** (only when `route`, bus, id, subsystem, framebuffer, mode info, pixel format ≤ BGR, sizes all valid) |
| `DIAG DisplayCheck=0/1` | same result in the diagnostic summary |

`DisplayCheck` requires exactly one GOP passing all of the above (`intel==1`). If a second GOP
or a non-AMD GOP exists (monitor on the RTX), it fails. `console=0` is fine.

### BAR0 (`BarCheck`)

```
bar0 query: status=0
bar0 descriptor: type=0 granularity=32 min=0xde000000 max=0xdeffffff length=0x1000000 translation=0
```

| Field | Requirement |
|---|---|
| `type=0` | memory BAR |
| `min` | `GU_BAR0_BASE` |
| `length=0x1000000` | 16 MiB |
| `max` | inclusive end `GU_BAR0_BASE + 0xffffff` **or** alignment `0x00ffffff` (EDK2 PciBusDxe quirk) |
| `translation=0`, `granularity=32`, descriptor end tag | required |

### PROM (`PromCheck`)

```
live PROM sha256=<64 hex> promo_sig=55aa
PROM.BIN write status=0
live PROM hash matched=1
```

- The app reads 1 MiB at `BAR0 + 0x300000` (the VBIOS ROM image) and compares SHA-256 with
  `GU_PROM_SHA256`. `promo_sig=55aa` is just the first two ROM bytes (`0x55 0xaa`) shown for
  sanity.
- `matched=1` is required. In the DIAG build the hash is always printed so you can set
  `GU_PROM_SHA256`; `PROM.BIN` is written to the run folder only in the DIAG build. The unlock
  builds never write the PROM.

### Cold state (`ColdCheck`)

```
cold state: chip=0xb72000a1 plm=0xffffff8f gfw=0x8b8f/0x3ff/0x10 WPR2_HI=0 SS0=0x12050056 SS1=0x6
... memory=0x6000 ...
cold expected: profile=entryLatchedSs1Full chip=0xb72000a1 memory=0x6000 ...
cold observed: ... 
entry selectors: latched_once=1 SS0=0x12050056 SS1=0x6 SS0target=0x88888888 SS1policy=full SS1target=0x8
```

| Value | Register/source | Required |
|---|---|---|
| `chip` | MMIO `0x0` (PMC_BOOT_0) | `0xb72000a1` (GA102; hard-coded in the legacy app) |
| `memory` | MMIO `0x1183a4` (MiB) | `GU_DEVICE_MEMORY_SIZE` (reference `0x6000`) |
| `plm` | MMIO `0x823804` (GFW_PLM) | `0xffffff8f` |
| `gfw` | `0x118128` (`0x8b8f`) / `0x118234` (`0x3ff`) / `0x110100` (`0x10`) | exact trio |
| `WPR2_HI` | MMIO `0x1fa828` | `0` (WPR2 down: GPU not initialised since power-on) |
| `SS0`, `SS1` | MMIO `0x82381c` / `0x823820` | latched once: `SS0 != 0xffffffff`, `SS0 != 0x88888888`, upper 16 bits `!= 0xbadf`, `SS1 <= 0xf` |
| `latched_once=1` | second check reuses the first latched values | must not change between preflight/after-release |

`entryLatchedSs1Full` is the selector policy: latch whatever entry SS0/SS1 the power-on left,
then target `SS0=0x88888888`, `SS1=0x8` (one guarded write for SS1).

### Later stages (experimental builds — manual `UNLOCK.EFI` / auto `UNLOCK-AUTO.EFI`)

| Line / stage | Meaning |
|---|---|
| `ownership: records=N exclusive=0 status=0x800000000000000f` and `release candidate: agent=... image=... base=... bytes=... version=0x60009 code_type=3 children=0` | the RTX PCI controller is already opened by the NVIDIA GOP (`nvgop`) driver; `GuFindReleaseOwner` identified the single agent to disconnect after arming (`0xf` = `EFI_ACCESS_DENIED` from an exclusive claim). This is expected and is resolved after `U`/auto-arm |
| `Exclusive ownership deferred until manual U and explicit driver release.` + `CHECK stage=ownership status=0` | fine |
| `asset verified: ... bytes=... sha256=...` (five) + `CHECK stage=assets status=0` | firmware blobs match `unlock/assets.json` |
| `AUTO ARM: all preflight checks passed; starting one guarded transaction without manual U.` + `CHECK stage=arming status=0` | auto build armed; manual build prints `Press U ...` and `CHECK stage=arming status=0` only after `U`; **Esc** gives `status=0x8000000000000015` (`EFI_ABORTED`) and no writes; **timeout** gives `0x8000000000000016` (`EFI_TIMEOUT`) and no writes |
| `arm` / `armed-config` / `armed-display` / `armed-cold-state` stages | re-validation immediately before arming |
| `Manual U confirmed: release RTX firmware driver once, then revalidate.` `driver release: status=0 refresh=0 same_pci=1` + `CHECK stage=driver-release status=0` | `DisconnectController` of the NVIDIA GOP owner (only after arming) |
| `decode restore intent ...` `decode readback matched=1` + `CHECK stage=decode-after-release status=0` | restores PCI command IO/MEM bits cleared by the disconnect, verifies full 256-byte config equality |
| `selector intent: ...` `pre-FLR selectors: ss0=0x88888888 ... ss1=0x8 ...` | selectors programmed |
| `post-FLR ... SS0=88888888 SS1=00000008` | readback after the FLR |
| `transaction result=0 containment=0 started=1 quiesced=1 fault=0 retained=0 maps=0 FLR=1` | transaction success and resource cleanup |
| `FINAL status=0 stage=transaction attempted=1 driver_release=1 clean=1` | overall success (manual/auto real unlock) |
| `FINAL status=0x... stage=<earlier stage> ... attempted=0 ... clean=1` | refused safely before any write (see stage) |
| `FINAL status=0x... stage=transaction attempted=1 ... clean=0` | failure during transaction; the app calls `Halt()`/`ReleaseHalt` — **power off** |
| `AUTO ARM ...` absent; log ends at an earlier `CHECK stage=... status!=0` in auto mode | preflight refused → auto build chain-loads Windows without writing (e.g. warm restart) |

## What the DIAG build writes to the ESP

- `<ESP>:\RTX3090-UNLOCK\RUNxx\REPORT.TXT` — the log above.
- `<ESP>:\RTX3090-UNLOCK\RUNxx\PROM.BIN` — 1 MiB VBIOS PROM image (diagnostic only).
- The app's own location: `<ESP>:\EFI\BOOT\BOOTX64.EFI`.

The unlock builds (`UNLOCK.EFI`, `UNLOCK-AUTO.EFI`) write only `REPORT.TXT` (no PROM dump) and
read `<ESP>:\RTX3090-UNLOCK\ASSETS\*.bin`.
