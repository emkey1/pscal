#!/usr/bin/env python3
"""PSCAL against Free Pascal on the same programs.

Each program in this folder is an ordinary Free Pascal program (no units, no
OOP). The runner compiles it with `fpc -O3`, runs the binary, then runs the
same source with `pascal --no-cache`, both from a fresh scratch folder with
the same arguments. It checks the two printed the same thing (and wrote the
same files, for the programs that write an image), and reports each
program's time under PSCAL divided by its time under fpc, and the geometric
mean of those ratios.

Times are whole-process wall clock (PSCAL's includes compiling the program,
a few milliseconds). fpc runs one at a time first; PSCAL runs then go in
parallel (--jobs), which is fair on a machine with cores to spare.

Usage:
  python3 Tests/vm_bench/fpc/run_fpc_compare.py
  python3 Tests/vm_bench/fpc/run_fpc_compare.py --only 02_trees,06_fannkuch
  python3 Tests/vm_bench/fpc/run_fpc_compare.py --bin build/bin/pascal --jobs 8
  python3 Tests/vm_bench/fpc/run_fpc_compare.py --json results.json

Exit status 1 when any program's output differs from fpc's or fails.
"""

import argparse
import concurrent.futures
import filecmp
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO_ROOT = HERE.parent.parent.parent
DEFAULT_BIN = REPO_ROOT / "build" / "bin" / "pascal"

# name -> (arguments, files the program writes that must match fpc's).
# The path tracer, the fluid solver and 09-12 run smaller than their
# defaults (sized for fpc), which would take PSCAL many minutes or hours.
PROGRAMS = {
    "01_strings":    ([], []),
    "02_trees":      ([], []),
    "03_recursion":  ([], []),
    "04_sets_case":  ([], []),
    "05_fileio":     ([], []),
    "06_fannkuch":   ([], []),
    "07_pathtracer": (["128", "72", "8", "out.ppm"], ["out.ppm"]),
    "08_fluid":      (["120", "45", "500", "out.ppm"], ["out.ppm"]),
    "09_nbody":      (["200000"], []),
    "10_spectral":   (["400"], []),
    "11_mandelbrot": (["600"], []),
    "12_bigint":     (["3000"], []),
}


def run_timed(cmd, cwd, timeout, env=None):
    start = time.perf_counter()
    try:
        proc = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True,
                              timeout=timeout, env=env)
    except subprocess.TimeoutExpired:
        return None, "", f"timed out after {timeout} s"
    return time.perf_counter() - start, proc.stdout, (proc.stderr if proc.returncode == 0
                                                      else f"exit {proc.returncode}: {proc.stderr[-2000:]}")


def run_fpc(name, workdir, fpc, timeout):
    src = HERE / f"{name}.pas"
    build = workdir / "fpc-build"
    build.mkdir(parents=True, exist_ok=True)
    comp = subprocess.run([fpc, "-O3", f"-FE{build}", str(src)], capture_output=True, text=True)
    binary = build / name
    if comp.returncode != 0 or not binary.exists():
        return {"error": "fpc failed to compile: " + comp.stdout[-1500:]}
    rundir = workdir / "fpc-run"
    rundir.mkdir(exist_ok=True)
    # Once untimed: macOS checks a new executable on its first start, which
    # added 0.25-0.6 s to each fpc time and, against fpc runs of 0.01-2 s,
    # put the geometric mean at 7.4x where it is about 60x (2026-12-14).
    run_timed([str(binary)] + PROGRAMS[name][0], rundir, timeout)
    secs, out, err = run_timed([str(binary)] + PROGRAMS[name][0], rundir, timeout)
    if secs is None or err.startswith(("exit", "timed")):
        return {"error": err}
    return {"secs": secs, "stdout": out, "dir": rundir}


def run_pscal(name, workdir, pascal, timeout):
    rundir = workdir / "pscal-run"
    rundir.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ)
    env.setdefault("PASCAL_LIB_DIR", str(REPO_ROOT / "lib" / "pascal"))
    secs, out, err = run_timed([str(pascal), "--no-cache", str(HERE / f"{name}.pas")] + PROGRAMS[name][0],
                               rundir, timeout, env)
    if secs is None or err.startswith(("exit", "timed")):
        return {"error": err}
    return {"secs": secs, "stdout": out, "dir": rundir}


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--bin", default=str(DEFAULT_BIN), help="the pascal binary (default build/bin/pascal)")
    ap.add_argument("--fpc", default=shutil.which("fpc") or "fpc", help="the fpc compiler")
    ap.add_argument("--only", help="comma-separated program names")
    ap.add_argument("--jobs", type=int, default=4, help="PSCAL runs at once (default 4)")
    ap.add_argument("--timeout", type=int, default=1800, help="seconds per run (default 1800)")
    ap.add_argument("--json", help="also write the results to this file")
    args = ap.parse_args()

    names = list(PROGRAMS)
    if args.only:
        wanted = [n.strip() for n in args.only.split(",") if n.strip()]
        unknown = [n for n in wanted if n not in PROGRAMS]
        if unknown:
            ap.error("unknown program(s): " + ", ".join(unknown))
        names = wanted
    pascal = Path(args.bin).resolve()
    if not pascal.exists():
        ap.error(f"no pascal binary at {pascal}")

    scratch = Path(tempfile.mkdtemp(prefix="vm_bench_fpc_"))
    try:
        fpc_res = {}
        for n in names:
            print(f"fpc   {n} ...", file=sys.stderr, flush=True)
            fpc_res[n] = run_fpc(n, scratch / n, args.fpc, args.timeout)
        ps_res = {}
        with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
            futs = {pool.submit(run_pscal, n, scratch / n, pascal, args.timeout): n for n in names}
            for fut in concurrent.futures.as_completed(futs):
                n = futs[fut]
                ps_res[n] = fut.result()
                print(f"pscal {n} done", file=sys.stderr, flush=True)

        rows, failed, logs = [], False, []
        print(f"{'program':<15} {'fpc s':>9} {'pscal s':>10} {'ratio':>9}  check")
        print("-" * 52)
        for n in names:
            f, p = fpc_res[n], ps_res[n]
            row = {"program": n}
            if "error" in f or "error" in p:
                failed = True
                row["error"] = f.get("error") or p.get("error")
                print(f"{n:<15} {'-':>9} {'-':>10} {'-':>9}  FAILED")
                logs.append(f"{n}: {row['error']}")
                rows.append(row)
                continue
            same = f["stdout"] == p["stdout"]
            for out_file in PROGRAMS[n][1]:
                a, b = f["dir"] / out_file, p["dir"] / out_file
                same = same and a.exists() and b.exists() and filecmp.cmp(a, b, shallow=False)
            ratio = p["secs"] / f["secs"] if f["secs"] > 0 else float("inf")
            row.update(fpc_s=round(f["secs"], 4), pscal_s=round(p["secs"], 4), ratio=round(ratio, 2),
                       output_matches=same)
            if not same:
                failed = True
                logs.append(f"{n}: output differs\n  fpc:   {f['stdout'].strip()}\n  pscal: {p['stdout'].strip()}")
            print(f"{n:<15} {f['secs']:>9.3f} {p['secs']:>10.2f} {ratio:>8.1f}x  {'OK' if same else 'MISMATCH'}")
            rows.append(row)
        ratios = [r["ratio"] for r in rows if "ratio" in r and r["ratio"] > 0]
        geo = math.exp(sum(math.log(r) for r in ratios) / len(ratios)) if ratios else None
        print("-" * 52)
        if geo:
            print(f"{'geometric mean':<15} {'':>9} {'':>10} {geo:>8.1f}x")
        for line in logs:
            print(line, file=sys.stderr)
        if args.json:
            Path(args.json).write_text(json.dumps({"bin": str(pascal), "geomean": geo, "programs": rows},
                                                  indent=2) + "\n")
        return 1 if failed else 0
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
