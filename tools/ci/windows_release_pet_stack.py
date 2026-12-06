"""Sample instruction pointers from the owned Windows Release xi_test child."""

from contextlib import closing
import ctypes
from functools import partial
import ntpath
import os
from pathlib import Path
import re
import subprocess
import time

LOG_NAME = "xi-test-windows-release-stack.log"
TARGET_MARKER = b"[XI_TEST_PET_MAP] INSERT_BEGIN key=1811 size=1 buckets=4"
GARUDA_LIST = re.compile(
    rb"^\[XI_TEST_PET_INSERT\] [0-9]{13} ZONE_LIST_BEGIN avatar=GARUDA$"
)
PROBE_SECONDS = 7
FULL_TRACE_SECONDS = 45 * 60
MAX_THREADS = 64
MAX_SYSTEM_THREAD_ROWS = 65_536

BOOL = ctypes.c_int32
DWORD = ctypes.c_uint32
HANDLE = ctypes.c_void_p
USHORT = ctypes.c_uint16
FAILED_DWORD = 0xFFFFFFFF
ERROR_INSUFFICIENT_BUFFER = 122
INVALID_HANDLE = HANDLE(-1).value
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
THREAD_SAMPLE_ACCESS = (
    0x0800 | 0x0008 | 0x0002
)  # Query ownership, get context, suspend.
SNAP_MODULE = 0x00000008
SNAP_THREAD = 0x00000004
IMAGE_FILE_MACHINE_AMD64 = 0x8664
CONTEXT_CONTROL_AMD64 = 0x00100001
# AMD64 CONTEXT in Windows SDK winnt.h. InitializeContext handles storage/alignment.
CONTEXT_RIP_OFFSET = 0xF8


class ThreadEntry(ctypes.Structure):
    _fields_ = (
        ("size", DWORD),
        ("usage", DWORD),
        ("tid", DWORD),
        ("pid", DWORD),
        ("base_priority", ctypes.c_int32),
        ("delta_priority", ctypes.c_int32),
        ("flags", DWORD),
    )


class ModuleEntry(ctypes.Structure):
    _fields_ = (
        ("size", DWORD),
        ("module_id", DWORD),
        ("pid", DWORD),
        ("global_usage", DWORD),
        ("process_usage", DWORD),
        ("base", HANDLE),
        ("image_size", DWORD),
        ("module", HANDLE),
        ("name", USHORT * 256),
        ("image", USHORT * 260),
    )


class SnapshotFailed(Exception):
    pass


class SnapshotLimit(Exception):
    pass


class Win32:
    def __init__(self):
        kernel = ctypes.WinDLL("kernel32.dll", use_last_error=True)
        self.last_error = ctypes.get_last_error
        void_pointer = ctypes.c_void_p
        dword_ptr = ctypes.POINTER(DWORD)
        ushort_ptr = ctypes.POINTER(USHORT)

        def bind(name, result, *args):
            function = getattr(kernel, name)
            function.restype = result
            function.argtypes = args
            setattr(self, name, function)

        bind("OpenProcess", HANDLE, DWORD, BOOL, DWORD)
        bind("CloseHandle", BOOL, HANDLE)
        bind(
            "QueryFullProcessImageNameW",
            BOOL,
            HANDLE,
            DWORD,
            ctypes.c_wchar_p,
            dword_ptr,
        )
        bind("IsWow64Process2", BOOL, HANDLE, ushort_ptr, ushort_ptr)
        bind("CreateToolhelp32Snapshot", HANDLE, DWORD, DWORD)
        bind("Thread32First", BOOL, HANDLE, ctypes.POINTER(ThreadEntry))
        bind("Thread32Next", BOOL, HANDLE, ctypes.POINTER(ThreadEntry))
        bind("Module32FirstW", BOOL, HANDLE, ctypes.POINTER(ModuleEntry))
        bind("Module32NextW", BOOL, HANDLE, ctypes.POINTER(ModuleEntry))
        bind("OpenThread", HANDLE, DWORD, BOOL, DWORD)
        bind("GetProcessIdOfThread", DWORD, HANDLE)
        bind("GetThreadId", DWORD, HANDLE)
        bind("SuspendThread", DWORD, HANDLE)
        bind("ResumeThread", DWORD, HANDLE)
        bind(
            "InitializeContext",
            BOOL,
            void_pointer,
            DWORD,
            ctypes.POINTER(void_pointer),
            dword_ptr,
        )
        bind("GetThreadContext", BOOL, HANDLE, void_pointer)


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


def progress_stall(log_path, watched_labels=()):
    with log_path.open("rb") as log:
        size = os.fstat(log.fileno()).st_size
        log.seek(max(0, size - 16_384))
        tail = log.read(16_384)
    for line in reversed(tail.splitlines()):
        if line.startswith(b"[XI_TEST_PROGRESS] "):
            fields = line.split(b" ", 3)
            if not watched_labels or (len(fields) == 4 and fields[3] in watched_labels):
                return size
            break
    return None


def available_sampler():
    if os.name != "nt" or ctypes.sizeof(HANDLE) != 8:
        return None
    try:
        return Win32()
    except (OSError, AttributeError):
        return None


def snapshot_records(
    kernel, flags, pid, record, first, advance, limit, minimum_size, deadline
):
    handle = kernel.CreateToolhelp32Snapshot(flags, pid)
    if not handle or handle == INVALID_HANDLE:
        raise SnapshotFailed()
    try:
        full_size = ctypes.sizeof(record)
        for i in range(limit):
            if time.monotonic() >= deadline:
                return
            record.size = full_size
            call = first if i == 0 else advance
            if not call(handle, ctypes.byref(record)):
                return
            if minimum_size <= record.size <= full_size:
                yield record
        raise SnapshotLimit()
    finally:
        kernel.CloseHandle(handle)


def image_range(kernel, pid, expected_image, deadline):
    images = snapshot_records(
        kernel,
        SNAP_MODULE,
        pid,
        ModuleEntry(),
        kernel.Module32FirstW,
        kernel.Module32NextW,
        256,
        ctypes.sizeof(ModuleEntry),
        deadline,
    )
    with closing(images):
        for module in images:
            image = (
                bytes(module.image)
                .decode("utf-16-le", errors="replace")
                .split("\0", 1)[0]
            )
            if (
                module.pid == pid
                and ntpath.normcase(image) == expected_image
                and module.base
                and 0 < module.image_size < 0x40000000
            ):
                return module.base, module.base + module.image_size
    return None


def make_context(kernel):
    length = DWORD()
    context = HANDLE()
    queried = kernel.InitializeContext(
        None, CONTEXT_CONTROL_AMD64, ctypes.byref(context), ctypes.byref(length)
    )
    if queried or kernel.last_error() != ERROR_INSUFFICIENT_BUFFER:
        return None
    if not CONTEXT_RIP_OFFSET + 8 <= length.value <= 65_536:
        return None
    buffer = ctypes.create_string_buffer(length.value)
    if not kernel.InitializeContext(
        buffer, CONTEXT_CONTROL_AMD64, ctypes.byref(context), ctypes.byref(length)
    ):
        return None
    if not context.value:
        return None
    address = ctypes.addressof(buffer)
    rip = context.value + CONTEXT_RIP_OFFSET
    if (
        context.value % 16
        or not address <= context.value <= rip <= address + len(buffer) - 8
    ):
        return None
    return buffer, context, rip


def sample_thread(kernel, child, tid, context, deadline):
    if child.poll() is not None or time.monotonic() >= deadline:
        return None, True
    thread = kernel.OpenThread(THREAD_SAMPLE_ACCESS, False, tid)
    if not thread:
        return None, True
    try:
        if (
            kernel.GetProcessIdOfThread(thread) != child.pid
            or kernel.GetThreadId(thread) != tid
            or child.poll() is not None
            or time.monotonic() >= deadline
        ):
            return None, True
        _, context_pointer, rip_address = context
        previous = kernel.SuspendThread(thread)
        if previous == FAILED_DWORD:
            return None, True
        try:
            captured = kernel.GetThreadContext(thread, context_pointer)
            rip = ctypes.c_uint64.from_address(rip_address).value if captured else None
        finally:
            resumed = kernel.ResumeThread(thread)
        return rip or None, resumed == previous + 1
    finally:
        kernel.CloseHandle(thread)


def child_rips(kernel, child, executable, deadline):
    expected = ntpath.normcase(str(executable))
    if (
        ntpath.basename(expected) != "xi_test.exe"
        or not ntpath.isabs(expected)
        or child.poll() is not None
    ):
        return {}, 0, "CHILD_NOT_OWNED"
    if time.monotonic() >= deadline:
        return {}, 0, "SAMPLE_BUDGET"

    process = kernel.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, child.pid)
    if not process:
        return {}, 0, "PROCESS_OPEN_FAILED"
    try:
        image = ctypes.create_unicode_buffer(32_768)
        image_length = DWORD(len(image))
        if (
            not kernel.QueryFullProcessImageNameW(
                process, 0, image, ctypes.byref(image_length)
            )
            or ntpath.normcase(image.value) != expected
        ):
            return {}, 0, "CHILD_IMAGE_MISMATCH"

        machine, native = USHORT(), USHORT()
        if (
            not kernel.IsWow64Process2(
                process, ctypes.byref(machine), ctypes.byref(native)
            )
            or machine.value != 0
            or native.value != IMAGE_FILE_MACHINE_AMD64
        ):
            return {}, 0, "CHILD_NOT_NATIVE_AMD64"
        if time.monotonic() >= deadline:
            return {}, 0, "SAMPLE_BUDGET"
        try:
            bounds = image_range(kernel, child.pid, expected, deadline)
        except SnapshotFailed:
            return {}, 0, "IMAGE_SNAPSHOT_FAILED"
        except SnapshotLimit:
            return {}, 0, "IMAGE_SCAN_LIMIT"
        if not bounds:
            status = (
                "SAMPLE_BUDGET"
                if time.monotonic() >= deadline
                else "MISSING_IMAGE_RANGE"
            )
            return {}, 0, status

        context = make_context(kernel)
        if context is None:
            return {}, 0, "CONTEXT_SETUP_FAILED"

        threads = snapshot_records(
            kernel,
            SNAP_THREAD,
            0,
            ThreadEntry(),
            kernel.Thread32First,
            kernel.Thread32Next,
            MAX_SYSTEM_THREAD_ROWS,
            ThreadEntry.pid.offset + ctypes.sizeof(DWORD),
            deadline,
        )
        start, end = bounds
        owned = set()
        offsets = {}
        contexts = 0
        scan_limited = False
        try:
            with closing(threads):
                for thread in threads:
                    tid = thread.tid
                    if thread.pid != child.pid or not tid or tid in owned:
                        continue
                    if child.poll() is not None or time.monotonic() >= deadline:
                        break
                    if len(owned) == MAX_THREADS:
                        break
                    owned.add(tid)
                    pc, resumed = sample_thread(kernel, child, tid, context, deadline)
                    if not resumed:
                        return {}, contexts, "RESUME_FAILED"
                    if pc is not None:
                        contexts += 1
                        if start <= pc < end:
                            offsets[tid] = pc - start
        except SnapshotFailed:
            return {}, 0, "THREAD_SNAPSHOT_FAILED"
        except SnapshotLimit:
            scan_limited = True
        if offsets:
            return offsets, contexts, "RIP_CAPTURED"
        if time.monotonic() >= deadline:
            return {}, contexts, "SAMPLE_BUDGET"
        if scan_limited:
            return {}, contexts, "THREAD_SCAN_LIMIT"
        if not owned:
            return {}, 0, "NO_OWNED_THREADS"
        return {}, contexts, "NO_XI_TEST_RIP" if contexts else "NO_CHILD_CONTEXT"
    finally:
        kernel.CloseHandle(process)


def sample_stack(kernel, child, executable, sample, elapsed, evidence, remaining):
    print(
        f"[XI_TEST_STACK] SAMPLE sample={sample} pid={child.pid} elapsed_ms={elapsed}",
        file=evidence,
    )
    deadline = time.monotonic() + min(PROBE_SECONDS, remaining - 1)
    try:
        ips, contexts, reason = child_rips(kernel, child, executable, deadline)
    except (OSError, ValueError):
        ips, contexts, reason = {}, 0, "PROBE_FAILED"
    for thread, offset in sorted(ips.items()):
        print(
            f"[XI_TEST_STACK] RIP sample={sample} thread={thread:x} location=xi_test+0x{offset:x}",
            file=evidence,
        )
    print(
        f"[XI_TEST_STACK] RESULT sample={sample} status={reason} ips={len(ips)} contexts={contexts}",
        file=evidence,
    )
    return reason in {"RIP_CAPTURED", "NO_XI_TEST_RIP"}


def run_diagnostic(
    executable,
    arguments,
    output,
    *,
    progress_only=False,
    watched_labels=(),
    timeout_seconds=120,
):
    sampler = available_sampler()
    seek_stall = (
        partial(progress_stall, watched_labels=watched_labels)
        if progress_only
        else exact_stall
    )
    stall_seconds = 60 if watched_labels else (12 if progress_only else 2)
    with Path(LOG_NAME).open("x", encoding="ascii", buffering=1) as evidence:
        if sampler is None:
            print("[XI_TEST_STACK] SAMPLER_UNAVAILABLE", file=evidence)
        child = subprocess.Popen(
            [executable, *arguments], stdout=output, stderr=subprocess.STDOUT
        )
        started = time.monotonic()
        deadline = started + timeout_seconds
        previous = None
        marked_at = started
        sample_at = started
        samples = 0
        try:
            while (code := child.poll()) is None:
                now = time.monotonic()
                remaining = deadline - now
                if remaining <= 0:
                    raise subprocess.TimeoutExpired(child.args, timeout_seconds)
                if (
                    sampler is not None
                    and samples < 2
                    and now >= sample_at
                    and remaining >= PROBE_SECONDS + 2
                ):
                    try:
                        position = seek_stall(Path(output.name))
                    except OSError:
                        print("[XI_TEST_STACK] PROBE_FAILED", file=evidence)
                        sampler = None
                        position = None
                    if position != previous:
                        previous = position
                        marked_at = now
                    if (
                        position is not None
                        and now - marked_at >= stall_seconds
                        and child.poll() is None
                    ):
                        samples += 1
                        captured = sample_stack(
                            sampler,
                            child,
                            executable,
                            samples,
                            int((now - started) * 1000),
                            evidence,
                            remaining,
                        )
                        sample_at = time.monotonic() + 1
                        if not captured:
                            sampler = None
                time.sleep(min(0.2, max(0, deadline - time.monotonic())))
            return code
        finally:
            if child.poll() is None:
                child.kill()
                child.wait(timeout=5)
            if not samples and sampler is not None:
                print("[XI_TEST_STACK] MARKER_NOT_SAMPLED", file=evidence)
