"""Sample the specific Windows Release Summoner test stall."""

import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory, TemporaryFile
import time

LOG_NAME = "xi-test-windows-release-stack.log"
TARGET_MARKER = b"[XI_TEST_PET_MAP] INSERT_BEGIN key=1811 size=1 buckets=4"
GARUDA_LIST = re.compile(
    rb"^\[XI_TEST_PET_INSERT\] [0-9]{13} ZONE_LIST_BEGIN avatar=GARUDA$"
)
BEGIN = "XI_TEST_STACK_BEGIN"
END = "XI_TEST_STACK_END"
# CDB's ~e consumes the remainder of its line, including semicolons.
# Keep the per-thread command separate from the end marker and detach.
DEBUG_COMMANDS = "\n".join(
    (
        f".echo {BEGIN}",
        "lmo m xi_test",
        r'~*e .printf "XI_TEST_CDB_RIP pid=%I64x tid=%I64x pc=%I64x\n", @$tpid, @$tid, @rip; kn 0n12',
        f".echo {END}",
        "qd",
        "",
    )
)
PROBE_SECONDS = 7
MAX_CAPTURE = 131072
ADDRESS = r"[a-fA-F0-9]{1,8}(?:" + chr(96) + r"[a-fA-F0-9]{8})?|[a-fA-F0-9]{9,16}"
PROMPT = re.compile(r"^\d{1,3}:\d{1,3}>[ \t]*")
RIP = re.compile(
    r"XI_TEST_CDB_RIP pid=([a-fA-F0-9]{1,8}) tid=([a-fA-F0-9]{1,8}) "
    r"pc=([a-fA-F0-9]{1,16})"
)
IMAGE_RANGE = re.compile(
    rf"({ADDRESS})[ \t]+({ADDRESS})[ \t]+xi_test(?:\.exe)?(?:[ \t]+.*)?",
    re.IGNORECASE,
)
STACK_FRAME = re.compile(
    rf"([a-fA-F0-9]{{2}})[ \t]+(?:{ADDRESS})[ \t]+({ADDRESS})(?:[ \t]+.*)?"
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


def stack_records(raw_text, child_pid):
    lines = [PROMPT.sub("", raw.strip(), count=1) for raw in raw_text.splitlines()]
    if lines.count(BEGIN) != 1 or lines.count(END) != 1:
        return {}, [], "MISSING_DELIMITERS"
    begin, end = lines.index(BEGIN), lines.index(END)
    if begin >= end:
        return {}, [], "MISSING_DELIMITERS"
    captured = lines[begin + 1 : end]

    ranges = set()
    for line in captured:
        if match := IMAGE_RANGE.fullmatch(line):
            start, stop = address(match[1]), address(match[2])
            if 0 < start < stop and stop - start < 0x40000000:
                ranges.add((start, stop))
    if not ranges:
        return {}, [], "MISSING_IMAGE_RANGE"
    if len(ranges) != 1:
        return {}, [], "AMBIGUOUS_IMAGE_RANGE"
    image_start, image_end = ranges.pop()

    threads = {}
    frames = []
    thread = None
    for line in captured:
        if line.startswith("XI_TEST_CDB_RIP"):
            match = RIP.fullmatch(line)
            if not match:
                return {}, [], "INVALID_RIP_TAGS"
            pid, tid, pc = (address(field) for field in match.groups())
            if pid != child_pid:
                return {}, [], "PID_MISMATCH"
            if tid == 0 or pc == 0 or (tid in threads and threads[tid] != pc):
                return {}, [], "INVALID_RIP_TAGS"
            if len(threads) >= 64 and tid not in threads:
                return {}, [], "INVALID_RIP_TAGS"
            threads[tid] = pc
            thread = tid
        elif thread is not None and (match := STACK_FRAME.fullmatch(line)):
            index, ret = int(match[1], 16), address(match[2])
            if index < 12 and image_start <= ret < image_end and len(frames) < 128:
                frames.append((thread, index, ret - image_start))

    if not threads:
        return {}, [], "MISSING_RIP_TAGS"
    ips = {
        tid: pc - image_start
        for tid, pc in threads.items()
        if image_start <= pc < image_end
    }

    if not ips:
        return ips, frames, "NO_XI_TEST_RIP"
    if not frames:
        return ips, frames, "NO_VALIDATED_FRAMES"
    return ips, frames, "RIP_AND_FRAMES"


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
        "-y",
        str(executable.parent),
    ]
    with TemporaryDirectory(
        prefix="xi-test-cdb-"
    ) as directory, TemporaryFile() as transcript:
        commands = Path(directory) / "capture.txt"
        try:
            commands.write_text(DEBUG_COMMANDS, encoding="ascii", newline="\r\n")
            result = subprocess.run(
                [*argv, "-cf", str(commands), "-p", str(child.pid)],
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

    encoding = "utf-16" if raw.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8-sig"
    ips, frames, reason = stack_records(
        raw.decode(encoding, errors="replace"), child.pid
    )
    for thread, offset in sorted(ips.items()):
        print(
            f"[XI_TEST_STACK] RIP sample={sample} thread={thread:x} location=xi_test+0x{offset:x}",
            file=evidence,
        )
    for thread, frame, offset in frames:
        print(
            f"[XI_TEST_STACK] FRAME sample={sample} thread={thread:x} index={frame:02x} return=xi_test+0x{offset:x}",
            file=evidence,
        )
    print(
        f"[XI_TEST_STACK] RESULT sample={sample} status={reason} ips={len(ips)} frames={len(frames)}",
        file=evidence,
    )
    return bool(ips)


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
