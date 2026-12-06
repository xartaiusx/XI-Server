"""Sample the specific Windows Release Summoner test stall."""

import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryFile
import time

LOG_NAME = "xi-test-windows-release-stack.log"
TARGET_MARKER = b"[XI_TEST_PET_MAP] INSERT_BEGIN key=1811 size=1 buckets=4"
GARUDA_LIST = re.compile(
    rb"^\[XI_TEST_PET_INSERT\] [0-9]{13} ZONE_LIST_BEGIN avatar=GARUDA$"
)
BEGIN = "XI_TEST_STACK_BEGIN"
END = "XI_TEST_STACK_END"
DEBUG_COMMANDS = f".echo {BEGIN}; lm; ~*e r rip; ~* kn 0n12; .echo {END}; qd"
PROBE_SECONDS = 7
MAX_CAPTURE = 131072
ADDRESS = r"[a-fA-F0-9]{1,8}(?:" + chr(96) + r"[a-fA-F0-9]{8})?|[a-fA-F0-9]{9,16}"
MODULE = r"[A-Za-z0-9_.-]{1,64}"
SYMBOL = MODULE + r"(?:[!+][A-Za-z0-9_+?$@.:-]{1,160})"
RIP = re.compile(rf"rip=({ADDRESS})")
MODULE_RANGE = re.compile(rf"({ADDRESS})[ \t]+({ADDRESS})[ \t]+({MODULE})(?:[ \t]+.*)?")
STACK_FRAME = re.compile(
    rf"([0-9a-fA-F]{{2}})[ \t]+(?:{ADDRESS})[ \t]+(?:{ADDRESS})[ \t]+({SYMBOL})(?:[ \t]+.*)?"
)
STACK_THREAD = re.compile(
    r"[. ]*\s*(\d{1,3})\s+Id:\s*[0-9a-fA-F]+\.[0-9a-fA-F]+(?:\s+.*)?"
)


def exact_stall(log_path):
    with log_path.open("rb") as log:
        size = os.fstat(log.fileno()).st_size
        log.seek(max(0, size - 16_384))
        lines = log.read(16_384).splitlines()
    if (
        lines
        and lines[-1] == TARGET_MARKER
        and any(GARUDA_LIST.fullmatch(line) for line in lines[-8:-1])
    ):
        return size
    return None


def local_debugger():
    program_files = Path(os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)"))
    sdk_root = program_files.resolve() / "Windows Kits" / "10" / "Debuggers" / "x64"
    debugger = (sdk_root / "cdb.exe").resolve()
    if os.name == "nt" and debugger.is_relative_to(sdk_root) and debugger.is_file():
        return debugger
    return None


def address(text):
    return int(text.replace(chr(96), ""), 16)


def stack_records(raw_text):
    lines = raw_text.splitlines()
    try:
        captured = lines[lines.index(BEGIN) + 1 : lines.index(END)]
    except ValueError:
        return [], []

    modules, ips, frames = [], [], []
    thread = 0
    for raw_line in captured:
        line = raw_line.strip()
        if match := STACK_THREAD.fullmatch(line):
            thread = int(match[1])
        elif match := MODULE_RANGE.fullmatch(line):
            start, end = address(match[1]), address(match[2])
            if start < end and len(modules) < 128:
                modules.append((start, end, match[3]))
        elif (match := RIP.fullmatch(line)) and len(ips) < 64:
            ip = address(match[1])
            mapped = next(
                (
                    f"{name}+0x{ip - start:x}"
                    for start, end, name in modules
                    if start <= ip < end
                ),
                "unmapped",
            )
            ips.append(mapped)
        elif (match := STACK_FRAME.fullmatch(line)) and len(frames) < 128:
            frames.append((thread, match[1].lower(), match[2]))
    return ips, frames


def sample_stack(debugger, child, executable, sample, elapsed, evidence, remaining):
    print(
        f"[XI_TEST_STACK] SAMPLE sample={sample} pid={child.pid} elapsed_ms={elapsed}",
        file=evidence,
    )
    debugger_env = {
        key: os.environ[key]
        for key in ("SystemRoot", "WINDIR", "TEMP", "TMP")
        if key in os.environ
    }
    argv = [
        str(debugger),
        "-noshell",
        "-nosqm",
        "-netsyms:no",
        "-pv",
        "-pd",
        "-p",
        str(child.pid),
        "-y",
        str(executable.parent),
        "-c",
        DEBUG_COMMANDS,
    ]
    with TemporaryFile() as transcript:
        try:
            result = subprocess.run(
                argv,
                stdin=subprocess.DEVNULL,
                stdout=transcript,
                stderr=subprocess.STDOUT,
                env=debugger_env,
                cwd=executable.parent,
                timeout=min(PROBE_SECONDS, remaining - 1),
                creationflags=subprocess.CREATE_NO_WINDOW,
                check=False,
            )
        except subprocess.TimeoutExpired:
            print("[XI_TEST_STACK] PROBE_TIMEOUT", file=evidence)
            return False
        except OSError:
            print("[XI_TEST_STACK] PROBE_FAILED", file=evidence)
            return False

        transcript.seek(0)
        raw = transcript.read(MAX_CAPTURE + 1)

    if result.returncode or len(raw) > MAX_CAPTURE:
        print("[XI_TEST_STACK] PROBE_FAILED", file=evidence)
        return False

    ips, frames = stack_records(raw.decode("utf-8", errors="replace"))
    if not ips or all(ip == "unmapped" for ip in ips) or not frames:
        print("[XI_TEST_STACK] NO_USABLE_STACK", file=evidence)
        return False

    for slot, ip in enumerate(ips):
        print(
            f"[XI_TEST_STACK] RIP sample={sample} slot={slot} location={ip}",
            file=evidence,
        )
    for thread, frame, location in frames:
        print(
            f"[XI_TEST_STACK] FRAME sample={sample} thread={thread} index={frame} location={location}",
            file=evidence,
        )
    print("[XI_TEST_STACK] PROBE_CAPTURED", file=evidence)
    return True


def run_diagnostic(executable, arguments, output):
    debugger = local_debugger()
    with Path(LOG_NAME).open("x", encoding="ascii", buffering=1) as evidence:
        if debugger is None:
            print("[XI_TEST_STACK] DEBUGGER_UNAVAILABLE", file=evidence)
        child = subprocess.Popen(
            [executable, *arguments], stdout=output, stderr=subprocess.STDOUT
        )
        started = time.monotonic()
        deadline = started + 120
        previous = None
        marked_at = started
        sample_at = started
        samples = 0
        try:
            while (code := child.poll()) is None:
                now = time.monotonic()
                remaining = deadline - now
                if remaining <= 0:
                    raise subprocess.TimeoutExpired(child.args, 120)
                if (
                    debugger is not None
                    and samples < 2
                    and now >= sample_at
                    and remaining >= PROBE_SECONDS + 2
                ):
                    try:
                        position = exact_stall(Path(output.name))
                    except OSError:
                        print("[XI_TEST_STACK] PROBE_FAILED", file=evidence)
                        debugger = None
                        position = None
                    if position != previous:
                        previous = position
                        marked_at = now
                    if (
                        position is not None
                        and now - marked_at >= 2
                        and child.poll() is None
                    ):
                        samples += 1
                        captured = sample_stack(
                            debugger,
                            child,
                            executable,
                            samples,
                            int((now - started) * 1000),
                            evidence,
                            remaining,
                        )
                        sample_at = time.monotonic() + 1
                        if not captured:
                            debugger = None
                time.sleep(min(0.2, max(0, deadline - time.monotonic())))
            return code
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(timeout=5)
            if not samples and debugger is not None:
                print("[XI_TEST_STACK] MARKER_NOT_SAMPLED", file=evidence)
