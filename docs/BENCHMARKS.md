# Benchmarks — verify the unlock, understand the limits

## What the unlock changes

The CMP/V67 selector unlock removes NVIDIA's artificial cap on **FP16 / BF16 / TF32 tensor
(FMA-into-FP32) issue rate**. On the same silicon sold as professional cards that rate is 2×.

| Workload | Effect |
|---|---|
| FP16 / BF16 GEMM with FP32 accumulate (LLM prefill, LoRA/fine-tuning, SD/ComfyUI, FlashAttention) | up to ~2×; real workloads typically +25–55% |
| TF32 tensor math | ~2× |
| FP32 (non-tensor), INT8, FP8/FP4, memory-bound decode, games | unchanged |

The unlock is a speed change only; results are bit-identical. It does not change power limits.

## Benchmark tool

`tools/bench_gemm.py` (CuPy + cuBLAS) runs dense GEMM and prints TFLOPS. It uses CuPy's
`cp.matmul` with FP16/FP32 (`FP16 → FP32 accumulate` in cuBLAS), the same kind of measurement
used in the upstream reports.

```powershell
python -m pip install cupy-cuda12x nvidia-cublas-cu12 nvidia-cuda-nvrtc-cu12 nvidia-cuda-runtime-cu12
# if wheels are installed to a separate folder (e.g. --target E:\bench-env), point the tool at it:
python .\tools\bench_gemm.py --n 4096 --runs 5 --env-dir E:\bench-env

# sustained 30 s run with nvidia-smi power/clock/throttle sampling:
python .\tools\bench_gemm.py --n 8192 --runs 1 --sustained 30 --monitor --env-dir E:\bench-env
```

On Python 3.13 the CuPy wheel needs the CUDA 12 runtime DLLs from the `nvidia-*` wheels on PATH
(the script adds them when `--env-dir` contains `nvidia\cublas\bin`, `nvidia\cuda_nvrtc\bin`,
`nvidia\cuda_runtime\bin`). Other frameworks (PyTorch/cuBLAS via C++, etc.) work too: what
matters is FP16/BF16 GEMM with FP32 accumulation.

## Reference results (EVGA RTX 3090 24 GiB, driver 610.88, 420 W power limit)

| Measurement (4096³, cuBLAS via CuPy 14.3.0) | Locked (stock) | Unlocked |
|---|---:|---:|
| FP16, 3–5 runs (TFLOPS) | 64.8, 65.8, 65.8 | 127.9, 127.6, 127.2, 126.0, 126.1 → median **127.2** |
| FP16 8192³ (TFLOPS) | — | **128.7** |
| FP32 (TFLOPS) | ~25.9 | 26.1, 25.8, 25.7 → median **25.8** (unchanged) |
| Ratio FP16 | 1.00× | **≈1.94–1.95×** |

Another run in the auto-unlocked session: FP16 128.0 / 128.2 / 128.2, FP32 26.1–25.9.

### Sustained load, power and throttling

30 s continuous FP16 GEMM at 8192³ with `--monitor`:

```
FP16 sustained 8192^3 for 30 s: 123.6 TFLOPS (3380 GEMMs)
nvidia-smi under load:
  SM clock   min 1530 / avg 1548 / max 1590 MHz     (max boost 2100 MHz)
  power      avg 411.3 / max 419.8 W                (limit 420 W)
  temperature max 63 °C
  throttle reasons: 0x4  (SW Power Cap)
```

So short runs boost to ~1.7–1.8 GHz and reach ~127–129 TFLOPS; a long run settles at ~1548 MHz
and ~123–124 TFLOPS because it sits at the **420 W VBIOS default power limit**. Temperature is
not the limit (63 °C).

### Power limits (not changed by the unlock)

`nvidia-smi -q -d POWER` on the reference card:

```
Default Power Limit : 420 W
Current Power Limit : 420 W
Min / Max           : 100 W / 450 W
```

The 450 W maximum is the EVGA board's VBIOS power table (3×8-pin + slot allows more
theoretically, but the VBIOS caps it for VRM/thermal/safety headroom). Linux uses the same
VBIOS and therefore the same 420/450 W range. You may set `nvidia-smi -pl 450` (admin) for +30 W
(~7 %); expect only a few percent on sustained tensor load, nothing on short runs. It is not
persistent across reboots unless you add a startup task. We left it at 420 W.

### Comparison with Linux and upstream numbers

Same selectors are written on Linux (`Zagitta/gpu-unlock`) and Windows (this app), so the
hardware ceiling is identical; differences are driver/toolkit and power limits.

| Source | Card | Locked → unlocked |
|---|---|---|
| `Zagitta/gpu-unlock` README | RTX 3090 BF16 | 75 → **125 TFLOPS** (+65 %) |
| impacifist `tools/usb-stick` README (MSI Z390 / Inno3D 3090) | FP16 / BF16 | 70.0 → **124.2** / 69.9 → **129.0** TFLOPS |
| impacifist B650M reference | RTX 3090 FE FP16 / BF16 | — → **124.97 / 128.93** TFLOPS |
| **This port, reference PC (420 W)** | EVGA RTX 3090 FP16 | **65.8 → 127.2–128.7 TFLOPS** |

The reference PC is at or slightly above the published Linux/Windows figures at the same
420 W limit. The unlock itself does not need to "match Linux": it is the same hardware register
change; what varies is the surrounding software stack.

## Interpreting your result

- Unlocked: FP16/BF16 roughly **doubles** vs the same machine's locked baseline; FP32 unchanged
  → success.
- FP16 still ≈65 TFLOPS on a 3090 → the unlock was **not applied in this boot**: check the latest
  `RUNxx\REPORT.TXT` (warm Restart or sleep loses/skips it; use Shut down → power-on; confirm
  `FINAL status=0 stage=transaction ... clean=1`).
- FP16 between ~95 and ~115 TFLOPS → look at `--sustained --monitor`: probably power/thermal
  throttling or another GPU load; check power limit, temperature, driver version.
- For fair comparisons always measure **both states on your machine** (locked: boot with
  `restore-windows-first.ps1` / F8 → Windows directly, or before staging; unlocked: cold
  power-on through the auto entry) with the same script and settings.

## Other notes

- NVIDIA's published "locked" RTX 3090 dense FP16 tensor (FP32 accum) is ~71 TFLOPS; measured
  stock is ~65–70. Unlocked theoretical ≈142 TFLOPS; the 420 W limit is what keeps sustained
  runs at ~124–129. The reference card's FP32 ≈26 TFLOPS is normal (~35.6 peak).
- Benchmarks depend on driver, cuBLAS, clocks, temperature and background GPU load. Record the
  driver/VBIOS, power limit and run conditions with your numbers (issue reports welcome).
