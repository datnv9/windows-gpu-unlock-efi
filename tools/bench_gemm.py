#!/usr/bin/env python3
"""FP16/FP32 GEMM benchmark for checking the tensor unlock on Windows.

Requires CuPy (tested with cupy-cuda12x 14.x) and cuBLAS from the pip wheels:

    python -m pip install cupy-cuda12x nvidia-cublas-cu12 nvidia-cuda-nvrtc-cu12 nvidia-cuda-runtime-cu12

If those wheels are installed into a separate target directory (e.g. E:\\bench-env),
pass --env-dir E:\\bench-env so their DLL folders are added to PATH/DLL search before import.

What to expect on a GA102 RTX 3090 (FP32 accumulate, 420 W):
    locked:    FP16 ~65 TFLOPS, FP32 ~26 TFLOPS
    unlocked:  FP16 ~124-129 TFLOPS, FP32 ~26 TFLOPS (unchanged)

The unlock doubles FP16/BF16/TF32 tensor rate only; FP32/gaming stay the same.
"""
import argparse
import os
import statistics
import sys
import threading
import time


def prepare_cuda(env_dir):
    if not env_dir:
        return
    env_dir = os.path.abspath(env_dir)
    rels = ("nvidia/cublas/bin", "nvidia/cuda_nvrtc/bin", "nvidia/cuda_runtime/bin")
    dirs = [os.path.join(env_dir, *r.split("/")) for r in rels]
    for d in dirs:
        if os.path.isdir(d) and hasattr(os, "add_dll_directory"):
            os.add_dll_directory(d)
    os.environ["PATH"] = os.pathsep.join([d for d in dirs if os.path.isdir(d)]) + os.pathsep + os.environ.get("PATH", "")
    if env_dir not in sys.path:
        sys.path.insert(0, env_dir)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--env-dir", default=os.environ.get("GPU_UNLOCK_BENCH_ENV"), help="directory containing cupy + nvidia/* wheel folders")
    ap.add_argument("--n", type=int, default=4096, help="matrix size (default 4096)")
    ap.add_argument("--runs", type=int, default=5, help="timed runs for the short benchmark (default 5)")
    ap.add_argument("--iters", type=int, default=30, help="GEMMs per timed run (default 30)")
    ap.add_argument("--sustained", type=int, default=0, help="also measure for this many seconds continuously (e.g. 30)")
    ap.add_argument("--monitor", action="store_true", help="poll nvidia-smi during the sustained measurement")
    ap.add_argument("--no-fp32", action="store_true", help="skip the FP32 control measurement")
    args = ap.parse_args()

    prepare_cuda(args.env_dir)
    import numpy as np
    import cupy as cp

    name = cp.cuda.runtime.getDeviceProperties(0)["name"].decode()
    print(f"cupy {cp.__version__} | GPU: {name} | CUDA runtime {cp.cuda.runtime.runtimeGetVersion()}")

    def make(dtype, n):
        gen = np.random.default_rng(1)
        a_np = gen.standard_normal((n, n), dtype=np.float32).astype(np.float16 if dtype == cp.float16 else np.float32)
        gen = np.random.default_rng(2)
        b_np = gen.standard_normal((n, n), dtype=np.float32).astype(np.float16 if dtype == cp.float16 else np.float32)
        return cp.asarray(a_np).astype(dtype), cp.asarray(b_np).astype(dtype), cp.empty((n, n), dtype=dtype)

    def bench(a, b, c, n, warmup, iters):
        for _ in range(warmup):
            cp.matmul(a, b, out=c)
        cp.cuda.Device(0).synchronize()
        t0 = time.perf_counter()
        for _ in range(iters):
            cp.matmul(a, b, out=c)
        cp.cuda.Device(0).synchronize()
        return 2 * n**3 * iters / (time.perf_counter() - t0) / 1e12

    for label, dtype in (("FP16", cp.float16), ("FP32", cp.float32)):
        if label == "FP32" and args.no_fp32:
            continue
        a, b, c = make(dtype, args.n)
        bench(a, b, c, args.n, 5, 10)  # warm-up / clock ramp
        rates = [bench(a, b, c, args.n, 0, args.iters) for _ in range(args.runs)]
        print(f"{label} {args.n}^3 TFLOPS x{len(rates)}: " + ", ".join(f"{r:.1f}" for r in rates) + f" | median {statistics.median(rates):.1f}")
        del a, b, c
        cp.get_default_memory_pool().free_all_blocks()

    if args.sustained > 0:
        a, b, c = make(cp.float16, args.n)
        for _ in range(5):
            cp.matmul(a, b, out=c)
        cp.cuda.Device(0).synchronize()
        samples, stop = [], threading.Event()
        if args.monitor:
            import subprocess
            proc = subprocess.Popen(
                ["nvidia-smi", "--query-gpu=clocks.current.sm,power.draw,power.limit,temperature.gpu,clocks_throttle_reasons.active", "--format=csv,noheader", "-l", "1"],
                stdout=subprocess.PIPE, text=True, encoding="utf-8", errors="replace")

            def poll():
                for line in proc.stdout:
                    samples.append(line.strip())
                    if stop.is_set():
                        break
                proc.kill()
            th = threading.Thread(target=poll, daemon=True)
            th.start()
        t0 = time.perf_counter()
        iters = 0
        while time.perf_counter() - t0 < args.sustained:
            for _ in range(10):
                cp.matmul(a, b, out=c)
            cp.cuda.Device(0).synchronize()
            iters += 10
        dt = time.perf_counter() - t0
        print(f"FP16 sustained {args.n}^3 for {args.sustained}s: {2*args.n**3*iters/dt/1e12:.1f} TFLOPS ({iters} GEMMs)")
        if args.monitor:
            stop.set()
            time.sleep(1.5)
            vals = []
            for s in samples:
                p = [x.strip() for x in s.split(",")]
                try:
                    w = float(p[1].split()[0])
                except (IndexError, ValueError):
                    continue
                if w > 100:
                    vals.append((float(p[0].split()[0]), w, float(p[2].split()[0]), float(p[3].split()[0]), p[4]))
            if vals:
                print("nvidia-smi under load: SM MHz avg %.0f (min %.0f max %.0f) | power W avg %.1f (max %.1f) | limit %s W | temp max %.0f C | throttle reasons: %s" % (
                    sum(v[0] for v in vals) / len(vals), min(v[0] for v in vals), max(v[0] for v in vals),
                    sum(v[1] for v in vals) / len(vals), max(v[1] for v in vals),
                    vals[-1][2], max(v[3] for v in vals), sorted(set(v[4] for v in vals))))


if __name__ == "__main__":
    main()
