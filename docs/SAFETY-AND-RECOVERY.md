# Safety, failure handling and recovery

Read this before running any build that can arm (`UNLOCK.EFI`, `UNLOCK-AUTO.EFI`).

## What the tool does and does not do

- **Does**: writes undocumented GPU registers (FWSEC/WPR2 setup, speed selectors `SS0`/`SS1`,
  PCIe FLR, bus-master bit while programming, DMA transfers to the GSP), all in UEFI boot
  services before Windows loads the NVIDIA driver. It may remove and re-add the NVIDIA UEFI
  GOP driver's ownership of the GPU after you confirm.
- **Does not**: flash or modify the VBIOS/SPI ROM, patch or replace the NVIDIA Windows driver,
  install a kernel driver or service, enable test signing, change Secure Boot, or persist
  anything across a power cycle. The unlock is **volatile**.
- It is an experimental, undocumented hardware modification. It can hang the GPU, crash the
  boot, or in the worst case require a power cycle (and theoretically damage hardware, like any
  register-level modification). No warranty. Use only on hardware you own and can afford to
  lose.

## Before the first arming run — mandatory checklist

1. Know your **recovery boot path**: power-on + **F8** → choose **Windows Boot Manager**
   (ASUS boot-menu key; other vendors: F11/F12). The unlock entry is NOT first unless you ran
   `stage-unlockesp.ps1 -EnableAuto`.
2. The staging script already **exports a BCD backup** (`out\bcd-backup-*.bcd`). Keep it.
3. Ensure **BitLocker/device encryption is off** on the system drive (or have the recovery key);
   you may change Secure Boot/ESP settings.
4. Ensure monitors are on the **iGPU** and the RTX 3090 has **no monitor** — the app refuses a
   monitor on the RTX (it checks the display graph before any write), and black screens during
   a refused attempt are avoided.
5. Always start from a **full shutdown → power-on** (not Restart, not sleep/hibernate).
6. Keep the machine attended for the first unlock and the first auto-mode boot. Do not reset,
   remove the ESP, or power off while the log says `ARMED`.

## What a failure looks like, and what to do

| Situation | Meaning | Action |
|---|---|---|
| App refuses before `ARMED` (`CHECK stage=... status!=0`, `FINAL ... attempted=0 clean=1`) | A preflight guard said no; **no GPU writes happened** | Nothing to recover. Read the failing stage in `REPORT.TXT`, fix the cause (constants/BIOS/cold boot), full shutdown again |
| Prompt `Press U ...` and you press Esc (or 30 s timeout) | Manual dry run; no writes | `FINAL ... attempted=0`; continue/reboot normally |
| `UNLOCK FAILED after arming. POWER OFF` on screen, or `transaction result!=0` / `FINAL ... attempted=1 ... clean=0` | Transaction failed after arming | **Hold the power button** until the machine is off (do not use Restart, do not let Windows boot). Wait a few seconds, power on from a full off state. Do not repeat the attempt in the same power session |
| App shows `STOP: cleanup cannot be proven. Resources remain reserved. POWER OFF...` and loops (`Halt`) | DMA/config cleanup could not be proven | Hold power off. Keep the log for a report. Power on and boot Windows normally (if the auto entry halts again, use F8 → Windows Boot Manager to skip it for this boot) |
| Black screen, hang, or firmware error after selecting the entry | The app or the firmware boot entry failed | Hold power off. Power on → **F8 → Windows Boot Manager**. If the entry somehow is default (`-EnableAuto`), see below |
| Windows boots but benchmark shows locked performance | Boot was warm (Restart), or the auto app skipped (not cold), or unlock didn't persist to the driver (should not happen) | Full **Shut down → power-on**; read the latest `RUNxx\REPORT.TXT` |
| Chain-load message `Windows Boot Manager chain-load failed; returning to firmware next boot option` | Windows ESP signature in `port-machine.h` does not match, or bootmgfw missing | The firmware should still try the next option (Windows Boot Manager). Fix `GU_WINDOWS_ESP_SIGNATURE` and rebuild |

`Halt()`/`ReleaseHalt()` never restart, reset or retry — they display a message and loop. That is
intentional: **never continue to Windows after a failed transaction**. After a power-off the
card is back to stock.

## Emergency recovery

### A. Get Windows back quickly

1. Power off (hold power if needed).
2. Power on, press **F8** repeatedly, choose **Windows Boot Manager** (the normal Windows
   entry). This bypasses the unlock entry for this boot without changing anything.
3. Once in Windows, open an **elevated PowerShell** in the repo:

   ```powershell
   .\tools\restore-windows-first.ps1              # Windows Boot Manager first, clears bootsequence
   .\tools\restore-windows-first.ps1 -RemoveEntry  # also deletes the unlock boot entry
   ```

   The unlock entry GUID is kept in `out\stage-state.json`.

### B. Firmware boot entry is broken / Windows won't start

- In the firmware **Boot menu (F8)** pick **Windows Boot Manager** directly; or in BIOS setup
  move "Windows Boot Manager" to the first boot option / disable the "UEFI OS (UNLOCKESP)"
  option.
- If the dedicated ESP is physically removable (e.g. on a separate drive), remove it or boot
  with it disconnected — the firmware then falls back to Windows Boot Manager.
- From Windows Recovery Environment (WinRE) command prompt:
  `bcdedit /enum {fwbootmgr}` (paths may differ in WinRE; the firmware Boot Manager NVRAM can
  also be reset by loading Setup Defaults in BIOS, which restores default boot behaviour).
- Full BCD restore (only if you need to undo a BCD change): elevated
  `bcdedit /import out\bcd-backup-<timestamp>.bcd` — restores the exported store as it was
  before staging. Use with care; it replaces the current BCD store.

### C. Disarm / undo completely

1. `.\tools\restore-windows-first.ps1 -RemoveEntry` (elevated).
2. Remove `\EFI\BOOT\BOOTX64.EFI` and `\RTX3090-UNLOCK\` from the dedicated ESP (or convert that
   ESP back to a plain data partition / delete it).
3. Optional: Secure Boot can be re-enabled in BIOS if you don't need unsigned EFI anymore.
4. Nothing persists on the GPU: a full power-off restores stock behaviour.

## Boot-behaviour matrix

| Action | Unlocked afterwards? | Notes |
|---|---|---|
| **Shut down** (Start → Shut down) → power on | **Yes** — auto build unlocks every time | Requires Fast Startup off (`HiberbootEnabled=0`); this is the intended daily flow |
| **Restart** | Usually no; the app skips (not cold state) and Windows boots | Some boards reset the GPU on restart; the app then unlocks again. Either way Windows starts |
| **Sleep (S3)** / hibernate | No (GPU powers off, selectors reset) | The app does not run on resume. Avoid sleep during training, or Shut down → power on to re-unlock |
| Windows Update restart | Usually no | Do a Shut down → power on afterwards |
| Full power loss | No | Power on → auto unlock |
| Run the app a second time in the same boot / warm state | Refused by cold-state checks | never force it |

## Security notes

- **Secure Boot must be disabled** for this unsigned EFI application. That is a real reduction
  of platform integrity protection; decide for yourself. Test signing is **not** used (it can
  stay off; some anti-cheat software objects to test signing).
- The boot entry executes your own `BOOTX64.EFI` from a dedicated ESP at boot; keep that
  partition and this repo's `out\` private and do not let untrusted users modify them.
- The unlock has nothing to do with game anti-cheat or DRM. Do not run it expecting to bypass
  any protection; some anti-cheat systems dislike boot-level modifications regardless.

## Privacy / what not to publish

- `PROM.BIN` (1 MiB VBIOS dump), `IMGnn.BIN` dumps, raw GPU config/PROM content: keep private.
- `REPORT.TXT` contains your device paths and partition/boot handles. Review before sharing.
- This repo deliberately publishes no firmware blobs and no real partition GUIDs.
