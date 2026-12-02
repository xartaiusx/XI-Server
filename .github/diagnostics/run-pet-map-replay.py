"""Run a bounded Windows compiler comparison of the accepted pet-map trace."""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request

EXPECTED_BRANCH = "refs/heads/mochi/windows-release-pet-map-replay-4a67e7a8"
EXPECTED_COMPILER = "19.52.37029"
HEADER_COMMIT = "3234af2c03549bc85656bfd3a86993bf1cd8aef1"  # unordered_dense v4.8.1
RAW_BASE = f"https://raw.githubusercontent.com/martinus/unordered_dense/{HEADER_COMMIT}/include/ankerl"
HEADERS = {
    "unordered_dense.h": "bc1174255ec5052ec6b82d69fb8e58b4d29615306996241df33f2c4cc47465a1",
    "stl.h": "954c0d08b6e14cc328dd1fdd359333f91a26546e6062c8b03c0b04056296e786",
}
SOURCE = ".github/diagnostics/pet-map-replay.cpp"
STREAM = ".github/diagnostics/pet-map-operations.txt"
SOURCE_HASH = "919c9c465674d8ff712a4302ceaf690029575804f66802e3e5b3f1f5289de5cc"
STREAM_HASH = "1ee9570ed562a8190430da498373bb2209be634fd680a703ea12e00127713d26"
TRACE_ARTIFACT = 15556352213
RESULT = Path("pet-map-replay-result.json")
CASE_LIMIT = 15
OPERATION_COUNT = 38


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def command(*args, limit, **kwargs):
    start = time.monotonic()
    try:
        result = subprocess.run(args, capture_output=True, timeout=limit, check=False, **kwargs)
        return result.returncode, result.stdout, result.stderr, round(time.monotonic() - start, 3)
    except subprocess.TimeoutExpired as exc:
        return 124, exc.stdout or b"", exc.stderr or b"", round(time.monotonic() - start, 3)


def checkout_blob(name, digest):
    exit_code, data, _, _ = command("git", "show", f"HEAD:{name}", limit=10)
    if exit_code or len(data) > 8192 or sha256(data) != digest:
        raise ValueError("input_digest_mismatch")
    return data


def copy_headers(include):
    folder = include / "ankerl"
    folder.mkdir(parents=True)
    for name, digest in HEADERS.items():
        url = f"{RAW_BASE}/{name}"
        with urllib.request.urlopen(url, timeout=12) as response:
            data = response.read(131073)
            if response.status != 200 or response.geturl() != url or not 0 < len(data) <= 131072:
                raise ValueError("header_download_rejected")
        if sha256(data) != digest:
            raise ValueError("header_digest_mismatch")
        (folder / name).write_bytes(data)


def native_environment():
    # Avoid environment-level compiler/linker switches changing the comparison.
    switches = {"CL", "_CL_", "LINK", "_LINK_"}
    return {name: value for name, value in os.environ.items() if name.upper() not in switches}


def compiler_version(compiler):
    _, stdout, stderr, _ = command(compiler, limit=10, env=native_environment())
    versions = re.findall(rb"Compiler Version ([0-9]{2}\.[0-9]{2}\.[0-9]{5}(?:\.[0-9]+)?) for x64\b", stdout + stderr)
    return versions[0].decode("ascii") if len(set(versions)) == 1 else None


def build(compiler, optimization, work):
    name = "o2" if optimization == "/O2" else "od"
    exit_code, stdout, stderr, elapsed = command(
        compiler, "/nologo", "/std:c++latest", "/EHsc", "/MD", "/DNDEBUG",
        optimization, "/Iinclude", f"/Fo{name}.obj", f"/Fe{name}.exe", "replay.cpp",
        cwd=work, env=native_environment(), limit=90,
    )
    exe = work / f"{name}.exe"
    if exit_code == 124:
        return None, {"status": "compile_timeout", "seconds": elapsed}
    if exit_code or not exe.is_file():
        codes = re.findall(rb"\b(?:C[0-9]{4}|LNK[0-9]{4})\b", stdout + stderr)
        return None, {
            "status": "compile_failed", "exit_code": exit_code, "seconds": elapsed,
            "diagnostic_codes": sorted({code.decode("ascii") for code in codes})[:16],
        }
    if not 0 < exe.stat().st_size <= 8 * 1024 * 1024:
        return None, {"status": "invalid_binary", "seconds": elapsed}
    data = exe.read_bytes()
    if not data.startswith(b"MZ"):
        return None, {"status": "invalid_binary", "seconds": elapsed}
    return exe, {"status": "compiled", "binary_sha256": sha256(data), "seconds": elapsed}


def expected_output(trace):
    lines = []
    operations = trace.decode("ascii").splitlines()
    if len(operations) != OPERATION_COUNT:
        raise ValueError("operation_count_mismatch")
    for offset, line in enumerate(operations, 1):
        op, key, _, _, completed, _, _ = line.split()
        if (op not in ("I", "E") or not key.isdecimal() or completed not in ("0", "1")
                or (completed == "0") != (offset == OPERATION_COUNT)):
            raise ValueError("invalid_operation")
        lines.extend((f"{offset} begin {op} {key}", f"{offset} end {op} {key}"))
    lines.extend((
        "Last observed incomplete operation returned in replay",
        f"Completed {OPERATION_COUNT} ordinary map operations",
    ))
    return [line.encode("ascii") for line in lines]


def replay(name, exe, optimization, trace, expected, *arguments):
    if exe is None:
        return {"case": name, "optimization": optimization, "status": "compile_unavailable"}
    exit_code, stdout, stderr, elapsed = command(str(exe), *arguments, limit=CASE_LIMIT, input=trace)
    lines = stdout.splitlines()
    verified = 0
    for observed, wanted in zip(lines, expected):
        if observed != wanted:
            break
        verified += 1
    terminal = "timeout" if exit_code == 124 else "failed"
    if exit_code == 0 and not stderr and lines == expected:
        terminal = "completed"
    last = None
    if verified:
        last = expected[min(verified, OPERATION_COUNT * 2) - 1].decode("ascii")
    return {
        "case": name, "optimization": optimization, "status": terminal,
        "exit_code": exit_code, "seconds": elapsed,
        "verified_operations": min(verified // 2, OPERATION_COUNT), "last_verified_operation": last,
        "complete_output": not stderr and lines == expected,
    }


def compare(result):
    env = os.environ
    revision = env.get("GITHUB_SHA", "")
    if env.get("GITHUB_REF") != EXPECTED_BRANCH or not re.fullmatch(r"[a-f0-9]{40}", revision):
        return "unexpected_ref"
    exit_code, observed_head, _, _ = command("git", "rev-parse", "HEAD", limit=10)
    if exit_code or observed_head.strip() != revision.encode("ascii"):
        return "checkout_mismatch"
    result["head"] = revision
    compiler = shutil.which("cl.exe")
    if compiler is None:
        return "compiler_unavailable"
    version = compiler_version(compiler)
    result["compiler"] = version
    if version is None or version.split(".")[:3] != EXPECTED_COMPILER.split("."):
        return "compiler_mismatch"

    source = checkout_blob(SOURCE, SOURCE_HASH)
    trace = checkout_blob(STREAM, STREAM_HASH)
    expected = expected_output(trace)
    with tempfile.TemporaryDirectory(prefix="pet-map-compare-") as workspace:
        work = Path(workspace)
        copy_headers(work / "include")
        (work / "replay.cpp").write_bytes(source)
        optimized, optimized_build = build(compiler, "/O2", work)
        baseline, baseline_build = build(compiler, "/Od", work)
        result["builds"] = {"O2": optimized_build, "Od": baseline_build}
        result["cases"] = [
            replay("dense_release", optimized, "/O2", trace, expected),
            replay("dense_unoptimized", baseline, "/Od", trace, expected),
            replay("std_map_control", optimized, "/O2", trace, expected, "--std-map"),
        ]
    if all(case["status"] == "completed" for case in result["cases"]):
        return "all_controls_completed"
    return "replay_incomplete"


def main():
    result = {
        "expected_compiler": EXPECTED_COMPILER,
        "header_commit": HEADER_COMMIT,
        "header_sha256": HEADERS,
        "source_sha256": SOURCE_HASH,
        "stream_sha256": STREAM_HASH,
        "trace_artifact": TRACE_ARTIFACT,
        "case_timeout_seconds": CASE_LIMIT,
    }
    try:
        result["outcome"] = compare(result)
    except ValueError as exc:
        allowed = {
            "input_digest_mismatch", "header_download_rejected", "header_digest_mismatch",
            "operation_count_mismatch", "invalid_operation",
        }
        status = str(exc)
        result["outcome"] = status if status in allowed else "validation_error"
    except OSError:
        result["outcome"] = "io_error"
    with RESULT.open("x", encoding="utf-8", newline="\n") as output:
        json.dump(result, output, indent=2)
        output.write("\n")
    print("Standalone comparator outcome", result["outcome"])
    for case in result.get("cases", []):
        print(case["case"], case["status"], case["verified_operations"])
    return 0 if result["outcome"] == "all_controls_completed" else 1


if __name__ == "__main__":
    sys.exit(main())
