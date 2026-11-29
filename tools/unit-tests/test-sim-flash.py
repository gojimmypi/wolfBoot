#!/usr/bin/env python3
"""Run the simulator HAL test in an isolated directory with disposable flash."""

import pathlib
import subprocess
import sys
import tempfile


def run_test(executable):
    geometry = subprocess.check_output([str(executable), "geometry"], text=True)
    size, boot, sector, erased = map(int, geometry.split())
    with tempfile.TemporaryDirectory(prefix="wolfboot flash test ") as directory:
        flash = pathlib.Path(directory) / "internal_flash.dd"

        failure_code = 1 if sys.platform == "win32" else 255

        def run(*args, expected=0):
            result = subprocess.run([str(executable), *args], cwd=directory,
                                    timeout=30, check=False)
            if result.returncode != expected:
                raise RuntimeError(f"Unexpected exit code {result.returncode}: {args}")

        run("open", expected=failure_code)
        flash.write_bytes(b"")
        run("open", expected=failure_code)
        if sys.platform == "win32":
            flash.write_bytes(b"\xff")
            run("open", expected=failure_code)
            if flash.read_bytes() != b"\xff":
                raise RuntimeError("Truncated flash was modified")

        # The test touches the boot sector only. Sparse/unwritten areas are
        # irrelevant to this HAL test; they are not a bootable flash image.
        with flash.open("wb") as output:
            output.truncate(size)
            output.seek(boot)
            output.write(bytes([erased]) * sector)

        run("init")
        run("verify")
        print("TEST: Injecting simulated power failure (expected)", flush=True)
        run("powerfail", "0")
        run("verify_powerfail")
        with flash.open("rb") as contents:
            contents.seek(boot)
            if contents.read(sector) != b"\xee" * sector:
                raise RuntimeError("Fault injection was not persisted")
        if flash.stat().st_size != size:
            raise RuntimeError("Flash size changed")
        # Also checks that Windows has released the mapped file and handles.
        flash.unlink()
        print("PASS: simulator flash locking, erase/write, persistence and power failure")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: test-sim-flash.py <sim_flash_test executable>")
    run_test(pathlib.Path(sys.argv[1]).resolve(strict=True))
