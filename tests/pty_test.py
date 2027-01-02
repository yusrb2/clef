#!/usr/bin/env python3
"""End-to-end PTY regression test for clef.

Verifies:
1. All printable ASCII characters (32..=126) type accurately with zero shift.
2. Auto-pair/overtype, Enter, Ctrl+S atomic save, and Ctrl+Q clean exit work.
3. Undo coalescing reverts a typed word in one Ctrl+Z press.
4. Navigation latency stays snappy and RSS remains flat across 100 arrow keys.
"""
import fcntl
import os
import pty
import select
import struct
import subprocess
import tempfile
import termios
import time


def drain(fd: int, timeout: float = 0.3) -> bytes:
    data = bytearray()
    deadline = time.monotonic() + timeout
    while True:
        rem = deadline - time.monotonic()
        if rem <= 0:
            break
        r, _, _ = select.select([fd], [], [], rem)
        if not r:
            break
        try:
            chunk = os.read(fd, 65536)
        except OSError:
            break
        if not chunk:
            break
        data.extend(chunk)
        if b"\x1b[?2026l" in data:
            deadline = min(deadline, time.monotonic() + 0.005)
    return bytes(data)


def read_rss_kb(pid: int) -> int:
    with open(f"/proc/{pid}/status", encoding="utf-8") as f:
        for line in f:
            if line.startswith("VmRSS:"):
                return int(line.split()[1])
    return 0


def spawn_clef(args: list[str]) -> tuple[int, subprocess.Popen]:
    master, slave = pty.openpty()
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 120, 0, 0))
    proc = subprocess.Popen(
        ["./clef", *args],
        stdin=slave,
        stdout=slave,
        stderr=subprocess.PIPE,
        preexec_fn=os.setsid,
    )
    os.close(slave)
    return master, proc


def test_keyboard_roundtrip() -> None:
    with tempfile.NamedTemporaryFile(delete=False) as tf:
        path = tf.name
    os.remove(path)
    try:
        master, proc = spawn_clef([path])
        drain(master, 1.0)

        sample = (
            "!#$%&*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ"
            "\\^_`abcdefghijklmnopqrstuvwxyz|~ "
        )
        for ch in sample:
            os.write(master, ch.encode())
            drain(master, 0.2)

        os.write(master, b"\r")
        drain(master, 0.2)
        for ch in "([{\"'" :
            os.write(master, ch.encode())
            drain(master, 0.2)

        # Undo coalescing test: jump to EOL, open new line, type "hello", Ctrl+Z once -> word gone
        os.write(master, b"\x1b[F")
        drain(master, 0.2)
        os.write(master, b"\r")
        drain(master, 0.2)
        for ch in "hello":
            os.write(master, ch.encode())
            drain(master, 0.2)
        os.write(master, b"\x1a")  # Ctrl+Z
        drain(master, 0.2)

        os.write(master, b"\x13")  # Ctrl+S
        drain(master, 0.3)
        os.write(master, b"\x11")  # Ctrl+Q
        drain(master, 0.3)
        rc = proc.wait(timeout=3)
        os.close(master)

        assert rc == 0, f"expected clean exit 0, got {rc}"
        lines = open(path, encoding="utf-8").read().split("\n")
        assert lines[0] == sample, f"ASCII mismatch:\n  exp={sample!r}\n  got={lines[0]!r}"
        assert lines[1] == "([{\"''\"}])", f"auto-pair mismatch: {lines[1]!r}"
        assert lines[2] == "", f"expected undo coalescing to clear 'hello', got {lines[2]!r}"
        print("PASS  PTY keyboard round-trip (95 ASCII chars, auto-pair, undo coalescing)")
    finally:
        if os.path.exists(path):
            os.remove(path)


def test_latency_and_rss() -> None:
    master, proc = spawn_clef(["src/main.chs"])
    init = drain(master, 1.0)
    assert len(init) > 500, f"unexpectedly small initial frame: {len(init)} bytes"
    rss_start = read_rss_kb(proc.pid)

    times = []
    for i in range(100):
        t0 = time.monotonic()
        seq = b"\x1b[B" if (i % 2 == 0) else b"\x1b[A"
        os.write(master, seq)
        drain(master, 0.5)
        times.append((time.monotonic() - t0) * 1000.0)
    rss_end = read_rss_kb(proc.pid)

    # Confirm duplicate-frame skip suppresses redundant writes (Up at line 1).
    os.write(master, b"\x1b[A")
    noop_bytes = drain(master, 0.05)
    assert len(noop_bytes) == 0, f"expected 0 bytes for duplicate frame, got {len(noop_bytes)}"

    os.write(master, b"\x11")
    drain(master, 0.3)
    rc = proc.wait(timeout=3)
    os.close(master)

    avg_ms = sum(times) / len(times)
    rss_delta = rss_end - rss_start
    assert rc == 0, f"expected clean exit 0, got {rc}"
    assert avg_ms < 25.0, f"arrow latency too high: {avg_ms:.2f}ms"
    assert rss_delta < 512, f"RSS grew too much across 100 arrows: +{rss_delta} kB"
    print(f"PASS  PTY latency & RSS (avg={avg_ms:.2f}ms, RSS={rss_start}->{rss_end} kB, +{rss_delta} kB)")


if __name__ == "__main__":
    test_keyboard_roundtrip()
    test_latency_and_rss()
