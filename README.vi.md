# Windows GPU Unlock — ứng dụng UEFI trên ESP riêng

Mở khoá tốc độ tensor core cho **NVIDIA GeForce RTX 30-series (GA102)** trên **Windows 11** bằng
một ứng dụng UEFI nhỏ nằm trên một phân vùng EFI System Partition (ESP) riêng, chạy **trước khi
Windows khởi động**.

- **Không cần test signing**, không cài driver/service kernel, không patch driver NVIDIA, **không
  cần USB**.
- **Không flash VBIOS** — chỉ ghi thanh ghi tạm thời; tắt nguồn hẳn là card trở về mặc định.
- **Màn hình giữ nguyên trên iGPU**: RTX 3090 không cắm màn hình lúc boot, rảnh hoàn toàn cho
  huấn luyện AI.
- Chế độ tự động: mỗi lần **Shut down hẳn → bật nguồn** sẽ tự unlock rồi tự chain-load Windows
  Boot Manager.
- Kết quả tham chiếu (EVGA RTX 3090 24 GiB, 420 W): **FP16 65.8 → 128 TFLOPS (≈1.95×)**, FP32
  không đổi.

> **Đây là can thiệp phần cứng thử nghiệm** (ghi thanh ghi GPU không tài liệu). Tự chịu rủi ro,
> chỉ dùng trên máy của bạn và đọc kỹ [docs/SAFETY-AND-RECOVERY.md](docs/SAFETY-AND-RECOVERY.md)
> trước khi chạy. Repo này là **bản port cho một cấu hình cụ thể + mẫu để bạn tự port** — không
> phải binary chạy được cho mọi máy. Mọi giá trị trong `unlock/port-machine.h` phải đúng với
> **máy của bạn**.

English: [README.md](README.md) · Tài liệu đầy đủ (tiếng Anh): [docs/](docs/)

---

## Đây là gì / không phải là gì

Repo này là bản port độc lập của ứng dụng UEFI `unlock/` (legacy) từ
[impacifist/Windows-GPU-UNLOCK](https://github.com/impacifist/Windows-GPU-UNLOCK) (commit gốc
`482596e`, GPL-2.0-only), vốn kế thừa từ [Zagitta/gpu-unlock](https://github.com/Zagitta/gpu-unlock)
và [rough2515-hub/rtx3080-unlock-public](https://github.com/rough2515-hub/rtx3080-unlock-public).

Luồng LOCAL chính thức của upstream chỉ chạy từ USB, bắt buộc RTX 3090 phải sở hữu màn hình boot,
và từ chối cấu hình máy tham chiếu vì (1) firmware báo `pci-attributes = 0x300` trong khi PCI
command chỉ bật memory decode (`0x0002`), (2) console nằm trên GOP của iGPU AMD chứ không phải
RTX. Bản port này giữ nguyên giao dịch/kiểm tra an toàn của upstream, chỉ thay đổi chỗ chạy và
cách cấu hình theo máy:

| Tính năng | LOCAL USB headless (upstream) | Bản port này |
|---|---|---|
| Nơi chạy | USB FAT32 | **ESP FAT32 riêng** có sẵn |
| Màn hình lúc boot | RTX 3090 phải giữ GOP console | **iGPU AMD** giữ màn hình; RTX không cắm màn |
| Test signing | không cần | không cần |
| Xác nhận tay | bấm U mỗi lần | bản `-Auto`: tự arm khi máy khởi động nguội |
| Bàn giao Windows | wrapper chain-load bootmgr | bản auto tự chain-load `bootmgfw.efi` |
| Dữ liệu theo máy | sinh `profile-local.h` | `unlock/port-machine.h` (hoặc `port-machine.local.h`) |
| Flash VBIOS | không | không |

## Máy tham chiếu (đã kiểm chứng)

| | |
|---|---|
| Main / BIOS | ASUS ROG STRIX B650E-E GAMING WIFI / 4005 |
| CPU / iGPU | AMD Ryzen 9 7950X (iGPU `1002:164e`/`1043:8877`, PCI bus 13) |
| GPU | EVGA GeForce RTX 3090 24 GiB, `10de:2204`/`3842:3987`, VBIOS `94.02.42.80.27` |
| PCI / BAR0 | `0000:01:00.0` / `0xde000000` (16 MiB) |
| PROM SHA-256 | `d5c22baa858aca71dc1e425414fef1d8e5061f0f47e0273e2e2c707286331335` |
| Màn hình | 1 màn 2560×1440 cắm iGPU mainboard; **không cắm gì vào RTX 3090** |
| Windows / driver | Windows 11 Pro for Workstations 26300 / NVIDIA 610.88 |
| Firmware | UEFI only (CSM off), Secure Boot off, test signing off, Fast Startup off |
| `_ADR` màn iGPU | `0x80010301` (profile B650M gốc là `0x80010300`) |

Bằng chứng đầy đủ: [docs/EXAMPLE-B650EE-EVGA3090.md](docs/EXAMPLE-B650EE-EVGA3090.md).

## Cấu trúc repo

```
unlock/                  mã nguồn app UEFI (sửa từ legacy app của impacifist, GPL-2.0-only)
  port-machine.h         HẰNG SỐ THEO MÁY — sửa file này cho máy bạn
  winboot.c              chain-load Windows Boot Manager (chế độ auto)
  app.c app_io.c checks.c port.h ...  các file đã sửa
deps/edk2/MdePkg/Include header EDK2 đã lược gọn (BSD-2-Clause-Patent)
port-build.ps1           build DIAG.EFI / UNLOCK.EFI / UNLOCK-AUTO.EFI
tools/
  stage-unlockesp.ps1    (admin) chép EFI + firmware assets vào ESP riêng, tạo boot entry,
                         hỗ trợ -OneShotTest (chạy 1 lần) hoặc -EnableAuto (ưu tiên số 1)
  read-report.ps1        đọc REPORT.TXT mới nhất trên ESP
  restore-windows-first.ps1  cứu hộ: đưa Windows Boot Manager lên đầu, xoá bootsequence/entry
  bench_gemm.py          đo FP16/FP32 GEMM (CuPy + cuBLAS)
docs/                    tài liệu chi tiết (tiếng Anh, xem bảng dưới)
```

**Không có trong repo:** 5 file firmware NVIDIA (`*.bin`), file dump VBIOS/PROM, driver NVIDIA,
script tạo phân vùng.

## Hướng dẫn nhanh (cho máy tham chiếu, hoặc sau khi bạn đã sửa `port-machine.local.h`)

Cần trước: LLVM 20.1.8 (`clang`, `lld-link`), Python 3.10+, 5 firmware asset trong `.\assets\`,
một **ESP FAT32 riêng** (GPT type `c12a7328-f81f-11d2-ba4b-00a0c93ec93b`, ≥ 1 GiB, không phải
Windows ESP), Secure Boot off, CSM off, Fast Startup off, **không cắm màn hình vào RTX 3090**.

```powershell
# 1) Build (thêm -Clang/-LldLink nếu LLVM không có trong PATH)
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Diag -Name DIAG.EFI
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Experimental -StockProfile entryLatchedSs1Full -Name UNLOCK.EFI
powershell -NoProfile -ExecutionPolicy Bypass -File .\port-build.ps1 -Experimental -Auto -StockProfile entryLatchedSs1Full -Name UNLOCK-AUTO.EFI

# 2) Chạy chẩn đoán read-only 1 lần (PowerShell Admin), rồi Shut down hẳn → bật nguồn → đọc log
.\tools\stage-unlockesp.ps1 -EspGuid <GUID-ESP-RIÊNG-CỦA-BẠN> -Efi .\out\DIAG.EFI -SkipAssets -OneShotTest
.\tools\read-report.ps1 -EspGuid <GUID-ESP-RIÊNG-CỦA-BẠN>

# 3) Test bản unlock thủ công (lần đầu bấm Esc tại dòng "Press U ..." = không ghi gì)
.\tools\stage-unlockesp.ps1 -EspGuid <GUID> -Efi .\out\UNLOCK.EFI -Assets .\assets -OneShotTest

# 4) Bật tự động (entry đầu tiên trong boot order firmware, Windows Boot Manager thứ hai)
.\tools\stage-unlockesp.ps1 -EspGuid <GUID> -Efi .\out\UNLOCK-AUTO.EFI -Assets .\assets -EnableAuto

# 5) Đo hiệu năng trong Windows
python .\tools\bench_gemm.py --n 4096 --runs 5
```

**Với máy khác, làm đúng theo [docs/PORTING-GUIDE.md](docs/PORTING-GUIDE.md)** — bạn phải tự lấy
log chẩn đoán rồi điền `unlock/port-machine.h` (hoặc `unlock/port-machine.local.h` được git bỏ qua).
Sửa hằng số cho qua bước kiểm tra không phải là port.

## Quy trình port cho máy của bạn (tóm tắt)

1. **Cài đủ điều kiện**: UEFI only, CSM off, Secure Boot off, Fast Startup off, màn hình chỉ cắm
   iGPU, tạo ESP FAT32 riêng. (Chi tiết: [docs/ASSETS-AND-PREREQUISITES.md](docs/ASSETS-AND-PREREQUISITES.md))
2. **Build `DIAG.EFI`** → stage `-OneShotTest` → Shut down hẳn → bật nguồn → đọc
   `REPORT.TXT`.
3. Điền `unlock/port-machine.local.h` từ log (bảng mapping đầy đủ ở
   [docs/PORTING-GUIDE.md §3](docs/PORTING-GUIDE.md)):

   | Hằng số | Lấy từ log |
   |---|---|
   | `GU_BOARD_ID` | `config[00]` (vendor:device) |
   | `GU_BOARD_SUBSYSTEM` | `config[20]` dword thứ 4 (offset 0x2c) |
   | `GU_BAR0_BASE` | `bar0 descriptor ... min=...` |
   | `GU_DEVICE_MEMORY_SIZE` | `... memory=0x...` (MiB) |
   | `GU_PROM_SHA256` | `live PROM sha256=...` |
   | `GU_AMD_ID`, `GU_AMD_SUBSYSTEM` | `AMD GOP PCI parent: ... id=..., subsystem=...` |
   | `GU_AMD_BUS` | `AMD GOP parent location: ... bus=...` |
   | `GU_AMD_DISPLAY_ADR` | node `_ADR` trong `GOP[0] rawpath[...]` (dword tại node+4) |
   | `GU_UNLOCKESP_SIGNATURE` | GUID ESP riêng của bạn → bytes (`$guid.ToByteArray()`) |
   | `GU_WINDOWS_ESP_SIGNATURE` | GUID Windows ESP → bytes (`(Get-Partition \| ? IsSystem).Guid`) |

4. Chuẩn bị 5 firmware asset (`unlock/assets.json`) — xem
   [docs/ASSETS-AND-PREREQUISITES.md §3](docs/ASSETS-AND-PREREQUISITES.md) (sinh từ nguồn NVIDIA
   hợp lệ của bạn theo `Zagitta/gpu-unlock@0ebdb1c`).
5. Build lại `DIAG.EFI` với giá trị của bạn → chạy lại tới khi log đạt `DisplayCheck=1`, `checks=1`,
   `BarCheck status=0`, `PROM matched=1`, cold state đúng (`chip=0xb72000a1`, `gfw=0x8b8f/0x3ff/0x10`,
   `WPR2_HI=0`).
6. Build `UNLOCK.EFI` (bấm U) và `UNLOCK-AUTO.EFI` (tự động). Test `UNLOCK.EFI` 1 lần: bấm **Esc**
   (không ghi gì, log `arming ... 0x800...15 EFI_ABORTED`), rồi 1 lần bấm **U** (unlock thật, log
   `FINAL status=0 stage=transaction attempted=1 driver_release=1 clean=1`).
7. Đo benchmark, rồi `-EnableAuto` với `UNLOCK-AUTO.EFI`; Shut down hẳn → bật nguồn → kiểm tra
   benchmark lần nữa.

**Chỉ đúng cho cấu hình này:** app legacy kiểm tra cứng chip `0xb72000a1` (GA102), GPU ở
`0000:01:00.0`, GOP duy nhất là iGPU AMD (không hỗ trợ Intel iGPU/laptop/multi-GPU/màn trên RTX/
CSM), và các asset 610.43.03 GA102. Các trường hợp khác cần sửa code và tự kiểm chứng — xem
[docs/PORTING-GUIDE.md §11](docs/PORTING-GUIDE.md).

## An toàn (đọc kỹ trang đầy đủ trước khi chạy)

- App **từ chối trước khi ghi GPU** nếu bất kỳ kiểm tra nào sai (PCI config, màn hình, BAR0, PROM,
  trạng thái nguội, ownership, asset).
- Nếu giao dịch lỗi **sau khi đã armed**, app dừng với `UNLOCK FAILED after arming. POWER OFF` —
  giữ nút nguồn tắt hẳn, **không** để máy vào Windows.
- Unlock là **tạm thời**: mất khi tắt nguồn, Sleep (S3), Hibernate và thường cả Restart. Cần
  unlock thì **Shut down → bật nguồn**.
- Không flash VBIOS. Cứu hộ: tắt nguồn, bật lên bấm **F8 → Windows Boot Manager**, hoặc chạy
  (PowerShell Admin) `.\tools\restore-windows-first.ps1`.
- Chỉ ảnh hưởng FP16/BF16/TF32 tensor (train/inference AI). Game, FP32, FP8/INT8 không đổi.
- Secure Boot phải **tắt** vì app EFI chưa ký.

## Tài liệu chi tiết (tiếng Anh)

| Tài liệu | Nội dung |
|---|---|
| [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) | Cơ chế giao dịch, các lớp kiểm tra, auto mode, chain-load, thay đổi mã nguồn |
| [docs/PORTING-GUIDE.md](docs/PORTING-GUIDE.md) | **Hướng dẫn từng bước port cho máy của bạn** |
| [docs/ASSETS-AND-PREREQUISITES.md](docs/ASSETS-AND-PREREQUISITES.md) | Công cụ, 5 firmware asset, ESP riêng, thiết lập BIOS/Windows |
| [docs/DIAGNOSTIC-REFERENCE.md](docs/DIAGNOSTIC-REFERENCE.md) | Giải thích từng dòng log chẩn đoán và hằng số tương ứng |
| [docs/SAFETY-AND-RECOVERY.md](docs/SAFETY-AND-RECOVERY.md) | Rủi ro, điều kiện dừng, cứu hộ F8/BCD/ESP, khôi phục |
| [docs/BENCHMARKS.md](docs/BENCHMARKS.md) | Cách đo, số kỳ vọng, giới hạn công suất, so sánh Linux |
| [docs/EXAMPLE-B650EE-EVGA3090.md](docs/EXAMPLE-B650EE-EVGA3090.md) | Máy tham chiếu: giá trị, log, kết quả |

## Giấy phép

GPL-2.0-only (`LICENSE`). Ghi công và giấy phép bên thứ ba: `THIRD_PARTY_NOTICES.md`,
`CREDITS.md`, `LICENSES/`. Không liên kết hay được NVIDIA, EVGA, ASUS, Zagitta, impacifist hay
TianoCore bảo trợ.
