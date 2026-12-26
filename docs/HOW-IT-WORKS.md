# How it works

This page explains the guarded UEFI unlock transaction that runs before Windows, what the local
port changed relative to the upstream legacy `unlock/` application, and the exact safety
invariants. It is written from the source in `unlock/`.

## The big picture

```
power-on ─► firmware boot order:
             1. "GPU Unlock Auto (UNLOCKESP)"  = <dedicated ESP>:\EFI\BOOT\BOOTX64.EFI   (this app)
             2. Windows Boot Manager           = <Windows ESP>:\EFI\Microsoft\Boot\bootmgfw.efi
                      │
                      ▼  (1) app runs before Windows, monitor shows the iGPU (AMD GOP) console
   [preflight: all read-only, no GPU writes]
     open \RTX3090-UNLOCK on its own ESP, Secure Boot check
     FindTarget + ConfigCheck   (PCI id, subsystem, class/rev, command MEM on BME off, caps, BAR0)
     DisplayCheck              (exactly one GOP: AMD iGPU at bus GU_AMD_BUS, ADR GU_AMD_DISPLAY_ADR)
     BarCheck                  (exact 16 MiB BAR0 at GU_BAR0_BASE)
     PromCheck                 (1 MiB VBIOS PROM SHA-256 == GU_PROM_SHA256)
     ColdCheck                 (chip, VRAM, GFW/PLM/WPR2 state, entry selectors latched)
     ownership                 (claims the RTX PCI controller; finds the current NVIDIA GOP owner)
     assets                    (five NVIDIA 610.43.03 firmware blobs, hash-checked)
     Arm                       (manual build: wait for "U" / auto build: proceed)
   [transaction: the only code that writes the GPU]
     release NVIDIA GOP driver (after arming)
     revalidate config / BAR0 / PROM / cold state / display
     FWSEC with V67 payload: raise WPR2, start booter, write SS0=0x88888888, SS1=0x8, FLR
     restore PCI command / attributes, verify BME cleared, DMA freed, cleanup proven
   [handoff]
     log FINAL ...; close report; auto build: LoadImage+StartImage Windows bootmgfw.efi
     manual build: return to firmware, choose Windows Boot Manager (or boot order continues)
```

The RTX 3090 has **no monitor attached**. The firmware console is the AMD iGPU GOP, and the
NVIDIA UEFI driver (`nvgop`, version `60009` on the reference machine) may still be loaded as a
driver without exposing a GOP. The app is allowed to run in that topology because the legacy
`unlock/` design validates only the AMD physical GOP and obtains/releases the RTX firmware owner
through the PCI ownership code.

## What the transaction actually changes

Only the GPU's tensor-rate selectors and the reset path are touched:

- FWSEC-FRTS payload from `v67-ga102-610.43.03.bin` programs WPR2; the GSP booter is started.
- Speed selectors are written: `SS0 = 0x88888888` (full FP16/BF16/TF32 tensor issue rate) and
  `SS1 = 0x8` (IMLA4) — the same CMP V67/PLM technique as `Zagitta/gpu-unlock`.
- A PCIe function-level reset (FLR) is issued, the GSP is left halted, and the firmware is
  prepared to be re-initialised by the stock NVIDIA driver that loads afterwards in Windows.
- Afterwards read-back must show `SS0=0x88888888`, `SS1=0x8`, GSP halted, FLR done
  (`post-FLR ... SS0=88888888 SS1=00000008`, `transaction result=0 ... FLR=1`), and cleanup
  (`quiesced=1 fault=0 retained=0 maps=0`, `FINAL ... clean=1`).

Nothing is written to the VBIOS/SPI flash. A full power-off resets the selectors to stock.

The same hardware selectors are written by `Zagitta/gpu-unlock` on Linux, so the unlocked tensor
ceiling is identical; only the OS driver stack and power limits differ.

## Guards and why they exist

| Guard | Where | Refusal effect |
|---|---|---|
| Secure Boot must report 0 | `efi_main` | unsigned EFI cannot run with Secure Boot on |
| Exact PCI identity/subsystem/class-rev/command/caps | `GuCheckConfig`, `ConfigCheck` | wrong machine/card or firmware state → stop before writes |
| Exact iGPU GOP (`GuDisplayPath` route + `GU_AMD_BUS` + `GU_AMD_DISPLAY_ADR` + AMD id/subsystem) and **no other GOP** | `DisplayCheck` | a monitor on the RTX or an active second display adapter is refused |
| Exact 16 MiB BAR0 at `GU_BAR0_BASE` | `BarCheck` | BAR reallocation / CSM enabled / wrong machine is refused |
| 1 MiB PROM SHA-256 = `GU_PROM_SHA256` | `PromCheck` | different VBIOS / reflashed card is refused |
| Chip `0xb72000a1`, VRAM = `GU_DEVICE_MEMORY_SIZE`, GFW cold state (`plm=0x8b8f`, `boot=0x3ff`, `cpuctl=0x10`, WPR2_HI=0), SS1 ≤ 0xf, not already unlocked | `ColdCheck` + `GuLatchEntrySelectors` | only a real cold power-on state is armed |
| Five firmware assets hash-checked (sizes + SHA-256) | `GuLoadAssets` | missing/modified assets abort before arming |
| Own PCI controller claim; NVIDIA GOP owner release only after arming | `GuClaimController`, `GuFindReleaseOwner` | failure → no transaction |
| Bus-master containment, PCI config snapshot/restore, DMA ownership | `port.c`, `compat.c`, `unlock_610.c` | `GuSafeToReturn()` false → `Halt()`, never continue to Windows |

"Refused" always means the app stops before any GPU write (or, if a failure happens after arming,
it halts and asks you to power off). The unlock never runs from a warm/initialised GPU state.

The entry selectors are latched once (`entryLatchedSs1Full` profile) at the preflight cold check
and re-checked after the driver release; the transaction writes `SS0=0x88888888`, `SS1=0x8`
only in that exact order.

## What the local port added (relative to upstream `unlock/`)

Upstream `unlock/` was an exact-machine application for the original ASUS TUF B650M-PLUS WIFI
(BIOS 3057) + RTX 3090 FE, booted from USB, manual `U` confirmation, returning to firmware
after the transaction. This port keeps that transaction/guard engine and changes:

1. **Per-machine constants header** `unlock/port-machine.h` (with optional git-ignored
   `port-machine.local.h` override). Everything machine-specific lives there:
   GPU id/subsystem/BAR0/VRAM/PROM hash, AMD iGPU id/subsystem/bus/display `_ADR`, and the
   GPT signature bytes of the dedicated unlock ESP and of the Windows ESP.
2. **Internal-ESP media** (`GU_PORT_INTERNAL_ESP`, `GU_PORT_ANY_MEDIA` in `app_io.c`): the app
   accepts the volume it was loaded from and opens `\RTX3090-UNLOCK` (assets/logs) there — no
   USB device-path requirement. `GU_UNLOCKESP_SIGNATURE` identifies the dedicated partition.
3. **Auto mode** (`GU_PORT_AUTO`):
   - `Arm()` returns success without a key press when every preflight check passed.
   - After a clean transaction (or a safe preflight skip — e.g. warm restart / not cold state —
     where `attempted` is still false and nothing was written) `efi_main` calls
     `GuBootWindows()` (`unlock/winboot.c`): it finds the Windows ESP by
     `GU_WINDOWS_ESP_SIGNATURE`, reads `\EFI\Microsoft\Boot\bootmgfw.efi`, builds a file device
     path and calls `LoadImage` + `StartImage`.
   - If the transaction fails after arming, the app prints `UNLOCK FAILED after arming. POWER
     OFF` and halts instead of booting Windows.
   - If chain-loading returns an error, the app returns `EFI_ABORTED` so the firmware tries the
     next boot option (Windows Boot Manager, normally second in the order).
4. **Diagnostic build** (`-Diag` → `GU_PORT_DIAG`): read-only flow that performs every check,
   logs raw GOP path bytes, writes `PROM.BIN`, prints console markers and pauses 20/30 s so the
   output can be read. It never arms (`ColdCheck` is diagnostic-only).
5. **Generalised checks** so constants are not hard-coded: PROM hash via `GU_PROM_SHA256`,
   iGPU bus via `GU_AMD_BUS`, display endpoint `_ADR` via `GU_AMD_DISPLAY_ADR`, BAR end accepted
   as `GU_BAR0_BASE + 0xffffff` (or `0x00ffffff`), and media selection via the ESP signature.
6. **Build/tools/docs**: `port-build.ps1`, `tools/stage-unlockesp.ps1` (BCD backup, entry
   create/reuse), `tools/restore-windows-first.ps1`, `tools/read-report.ps1`,
   `tools/bench_gemm.py`.

Not changed: the unlock transaction, FWSEC/V67 payload handling, firmware asset hashing, PCI
configuration save/restore, DMA and FLR logic in `unlock/vendor/*.c`, `port.c`, `checks.c`
checks (apart from the generalised constants above).

## Upstream LOCAL pipeline vs this port

`impacifist/Windows-GPU-UNLOCK`'s LOCAL profile generator is deliberately strict. On the
reference machine it refused captures for two reasons:

- `pci-attributes value=0x300` vs PCI command `0x0002` (generator expects the PciIo attribute
  cache to equal the MEM/IO bits). A full-release `CapturePermit` would stop after the console
  was detached; upstream tracks this as a known issue.
- The console is the AMD iGPU GOP (`gops=1`, iGPU only). Upstream LOCAL requires the RTX to own
  the only physical GOP; the iGPU-display path in upstream (`GUIDE.en.md` / internal-boot) is a
  fixed B650M/3090 FE profile and does not qualify LOCAL or other boards/cards.

Rather than bypassing those guards, this port uses the upstream legacy `unlock/` application —
which is the upstream route intended for "monitor on the iGPU" — and only adapts its
machine pins, boot media and hand-off. The full transaction still refuses anything not on its
exact allow-list.

## Limits and expectations

- **Cold boot only.** The app arms only when the GPU is in its power-on state (`WPR2_HI=0`,
  `gfw=0x8b8f/0x3ff/0x10`, selectors latched). On a warm **Restart** it will usually skip the
  unlock, chain-load Windows and boot normally (possibly still unlocked if the reset kept the
  selectors, otherwise locked). Sleep (S3) and hibernation power the GPU off; the unlock is lost
  and is re-applied at the next full shutdown → power-on.
- **Reference topology**: AMD integrated GPU is the only GOP/console; RTX has no monitor.
  Intel iGPU systems, laptops, multiple NVIDIA GPUs, a monitor on the RTX, or CSM/Legacy boot
  are outside this app's checks and will be refused.
- **Exact firmware/card pins**: a different VBIOS, BIOS/CSM change, GPU re-seat or different
  card means re-running the diagnostic and rebuilding. Do not edit checks to force a pass.
- **Power**: the unlock does not change power limits. On the reference EVGA RTX 3090 the VBIOS
  range is 420 W default / 450 W max; sustained FP16 GEMM hit `clocks_throttle_reasons = 0x4`
  (SW power cap) at 420 W. See [BENCHMARKS.md](BENCHMARKS.md).
- **No VBIOS flash, no software licence bypass.** FP32, games, INT8/FP8 are unchanged. This is
  not an NVIDIA-supported configuration.
