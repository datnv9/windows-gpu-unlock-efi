# Prerequisites: tools, firmware assets, dedicated ESP, BIOS/Windows settings

Everything on this page is done once per machine (and again after a BIOS update, GPU/VBIOS
change, Windows reinstall, or ESP re-creation). Nothing here modifies a partition or BIOS setting
automatically — you do those steps yourself.

## 1. Hardware / firmware requirements of this port

- Windows 10/11 x64 installed in **UEFI** mode (GPT, no CSM/Legacy).
- **Secure Boot disabled** (the app is an unsigned UEFI application). Test signing is **not**
  needed — this port is not a kernel driver.
- One NVIDIA **GA102** card of the reference class (RTX 3090 / 3090 Ti 24 GiB; the app's
  cold-state check pins chip `0xb72000a1`, class/revision `0x030000a1`, firmware assets
  610.43.03). Other architectures/chips would need code changes and are out of scope.
- An **AMD integrated GPU** that owns the firmware console, with the monitor(s) connected to the
  motherboard iGPU outputs. The RTX 3090 must **not** have a monitor attached at boot.
  (This app's display check accepts exactly one GOP: AMD `1002:164e` with `_ADR 0x80010301` on
  the reference machine — edit `GU_AMD_*` for your board in `port-machine.h`.)
- The NVIDIA display function must be **0000:01:00.0** (segment 0, bus 1, device 0, function 0)
  and BAR0 a 32-bit non-prefetchable 16 MiB window. `unlock/checks.c` pins bus 1; another bus
  needs source changes.
- An AMI-style UEFI firmware is what upstream tested; the reference is ASUS ROG STRIX B650E-E
  BIOS 4005. Other boards/BIOS versions are unverified — use the diagnostic build first and
  expect to adapt pins or stop if a guard refuses.

If any of these do not match your PC, read [HOW-IT-WORKS.md](HOW-IT-WORKS.md) and
[PORTING-GUIDE.md](PORTING-GUIDE.md) before going further.

## 2. Build tools

| Tool | Purpose | Notes |
|---|---|---|
| **LLVM/clang 20.1.8** (`clang`, `lld-link`, x64 Windows build) | compile/link the EFI app | installed with the LLVM installer; pass `-Clang`/`-LldLink` if not on PATH. LLVM 23.x also built functionally identical test binaries; 20.1.8 is the pinned upstream version |
| **Python 3.10+** | `unlock/verify_pe.py` during build; `tools/bench_gemm.py` for benchmarking | `python` on PATH (or pass `-Python`) |
| Firmware asset inputs | see section 3 | Python 3.14 is needed **only** for the optional generator script |
| *(optional)* Visual Studio Build Tools + Windows SDK | not needed to build the EFI app | only for upstream host tests |
| *(optional)* CuPy + CUDA 12 wheel libs | benchmark only | `pip install cupy-cuda12x nvidia-cublas-cu12 nvidia-cuda-nvrtc-cu12 nvidia-cuda-runtime-cu12` |

The build is:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 `
  -Clang 'C:\Program Files\LLVM\bin\clang.exe' -LldLink 'C:\Program Files\LLVM\bin\lld-link.exe' `
  -Experimental -Auto -StockProfile entryLatchedSs1Full -Name UNLOCK-AUTO.EFI
```

Variants: `-Diag -Name DIAG.EFI` (read-only diagnostic), `-Experimental -StockProfile
entryLatchedSs1Full -Name UNLOCK.EFI` (manual `U` confirmation). Output goes to `.\out\` with a
`.map` and `.pe.json` PE verification next to it.

## 3. The five NVIDIA firmware assets (not included in this repo)

The unlock transaction loads five blobs from the GA102 610.43.03 firmware package:

| File | Bytes | SHA-256 |
|---|---:|---|
| `booter_load_ga102.bin` | 61256 | `056cbc064a888f80717726c54d7f64fcd68044d123870c95a74f37f4975dcaa4` |
| `v67-ga102-610.43.03.bin` | 64000 | `2a0aa1f86d0b6afff5214d641d87d46dc98ef06ed908ff05d0ddbad5ffb7e197` |
| `gsp_ga10x.bin` | 84277400 | `572373620a37418f24dc16b5031c39338778c3257e48e8408de9a57291b24f3a` |
| `gsp_boot_ga102.bin` | 24576 | `3df651acb174fd5f5561a1996965b192f50c5d763168446ed0d4ead19d895768` |
| `gsp_boot_desc_ga102.bin` | 84 | `cc5a3fc1f4c47f2fe107b1b68f0176d8a448e6dec84b575e5560ccef5262bf15` |

The same sizes/hashes are in `unlock/assets.json`; every file is checked at build time by
`tools/stage-unlockesp.ps1` and again at boot by `GuLoadAssets`.

These are NVIDIA proprietary firmware. They are **not** in this repository. Generate them
yourself from legally obtained NVIDIA inputs, following the pinned upstream procedure at
`Zagitta/gpu-unlock` commit `0ebdb1c6308b6a2072be5bf04513472942541956`, `firmware/`:

```sh
# WSL/Linux, Python 3.14+, git, make, tar
git clone https://github.com/Zagitta/gpu-unlock.git
cd gpu-unlock
git checkout --detach 0ebdb1c6308b6a2072be5bf04513472942541956
make inputs firmware PYTHON=python3.14 INPUTS="$PWD/inputs" ASSETS="$PWD/assets"
# copy the five *.bin files to your PC, e.g. into this repo's .\assets\ folder
```

On Windows without WSL you can use the helper from `impacifist/Windows-GPU-UNLOCK` at commit
`482596e` (it downloads the pinned NVIDIA inputs, runs the same generator and checks all five
hashes):

```powershell
py -3.14 -I .\tools\usb-stick\prereqs.py firmware --repo . --out C:\path\to\assets
```

Keep the generated NVIDIA license/notice files (see upstream `firmware/NOTICE.md`). Do not
commit the `.bin` files to git (`.gitignore` blocks `assets/`, `PROM.BIN`, `IMG*.BIN`).

## 4. A dedicated FAT32 EFI System Partition ("UNLOCKESP")

This port boots the app from a small **separate** ESP — not the Windows ESP, not a USB stick.
You can create one by shrinking an existing data partition in Disk Management / `diskpart`
(save/backup first; the scripts in this repo never create, shrink or format partitions).
The reference machine used ~2 GB (1.9 GiB); ~1 GiB is enough (assets need ~81 MiB, logs a few
MiB).

1. In Disk Management (or `diskpart`): shrink a data partition by ≥ 1 GiB, create a new simple
   volume, format it **FAT32**, assign a drive letter (e.g. `U:`).
   Do **not** reuse the 100 MB Windows ESP.
2. Change its GPT type to the EFI System Partition type (elevated PowerShell):

   ```powershell
   Get-Partition -DriveLetter U | Format-List DiskNumber,PartitionNumber,DriveLetter,Size,GptType,Guid,IsSystem
   # Only for the NEW dedicated volume; make sure IsSystem is False and it is not your Windows ESP:
   Set-Partition -DriveLetter U -GptType '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
   ```

3. Record two GUIDs — you need them (converted to bytes) in `unlock/port-machine.h`:

   ```powershell
   # dedicated unlock ESP GUID
   (Get-Partition -DriveLetter U).Guid
   # Windows EFI System Partition GUID
   (Get-Partition | Where-Object IsSystem).Guid
   ```

   Convert a GUID to the EFI signature byte list used by `GU_UNLOCKESP_SIGNATURE` /
   `GU_WINDOWS_ESP_SIGNATURE` (PowerShell / .NET returns bytes in EFI order):

   ```powershell
   function Get-GuidBytes([guid]$g) { ($g.ToByteArray() | ForEach-Object { '0x{0:x2}' -f $_ }) -join ',' }
   Get-GuidBytes (Get-Partition -DriveLetter U).Guid
   Get-GuidBytes (Get-Partition | Where-Object IsSystem).Guid
   ```

4. Windows may not keep `U:` mounted after a reboot. That is fine: the app addresses the volume
   by its GPT signature and through the BCD entry; `tools/stage-unlockesp.ps1` and
   `tools/read-report.ps1` re-mount it by GUID when needed (elevated).

## 5. BIOS and Windows settings

**BIOS/UEFI setup (once; re-run diagnostics after any change):**

| Setting | Value |
|---|---|
| Boot mode | UEFI only, **CSM disabled** |
| Secure Boot | **Disabled** (unsigned EFI) |
| Primary display / video | motherboard integrated graphics (iGPU) |
| Monitors | all on the motherboard iGPU outputs; **nothing on the RTX 3090** |
| Above 4G / Resizable BAR | leave as you had it; if BAR0 changes, re-run the diagnostic and rebuild |

**Windows:**

- **Fast Startup off** so "Shut down" is a real power-off:

  ```powershell
  reg add "HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Power" /v HiberbootEnabled /t REG_DWORD /d 0 /f
  ```

- **BitLocker / device encryption**: ideally off on the system drive; if enabled have the
  recovery key at hand before changing Secure Boot/ESP settings.
- **Test signing**: not required for this project (leave it off unless you use other
  experiments).
- Optional benchmark environment (in any Python 3.10+ environment; if installed into a separate
  folder pass `--env-dir`):

  ```powershell
  python -m pip install cupy-cuda12x nvidia-cublas-cu12 nvidia-cuda-nvrtc-cu12 nvidia-cuda-runtime-cu12
  ```

## 6. What to expect first time

1. `DIAG.EFI` run (read-only) → get the constants → edit `unlock/port-machine.local.h`.
2. `UNLOCK.EFI` manual build, one-shot → **press Esc** at the `Press U ...` prompt the first time
   to confirm the full preflight passes without writing anything; read `REPORT.TXT`.
3. Boot again (one-shot) → press **U** → real transaction → benchmark in Windows.
4. `UNLOCK-AUTO.EFI` + `-EnableAuto` → every full **Shut down → power-on** unlocks automatically
   and chain-loads Windows Boot Manager.

The detailed procedure, field mapping and troubleshooting are in [PORTING-GUIDE.md](PORTING-GUIDE.md).
