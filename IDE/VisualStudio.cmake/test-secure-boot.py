#!/usr/bin/env python3
"""Run the native Windows secure-boot tests with maintained VS key tools."""

import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


CONFIGURATIONS = ("Debug", "Release", "MinSizeRel", "RelWithDebInfo")
PASS_MARKERS = (
    "PASS: direct application version, update trigger and confirmation",
    "PASS: authenticated boot, update, rollback and tampered update rejection",
    "PASS: rejected payload",
    "PASS: rejected signature",
    "PASS: rejected truncated payload",
    "PASS: rejected oversized manifest",
    "PASS: rejected wrong signing key",
    "PASS: authenticated argument forwarding and child exit status",
    "PASS: interrupted update resumes and persists confirmed version",
    "PASS: exact PE length, invalid PE rejection and temporary cleanup",
)


def require_file(path):
    if not path.is_file() or path.stat().st_size == 0:
        raise RuntimeError(f"Required nonempty file missing: {path}")
    return path


def digest(path):
    if not path.exists():
        return None
    return hashlib.sha256(path.read_bytes()).hexdigest()


def maintained_snapshot(project):
    paths = list(project.glob("*.vcxproj"))
    paths.extend((project / "lib").glob("*.vcxproj"))
    paths.extend(project / name for name in (
        "wolfBoot.slnx", "target.h", "keystore.c",
        "wolfboot_signing_private_key.der",
    ))
    return {path: digest(path) for path in paths}


def run(command, cwd, log, *, show_output=False, timeout=None):
    command = [str(arg) for arg in command]
    print(f"Command: {subprocess.list2cmdline(command)}", flush=True)
    print(f"Log: {log}", flush=True)
    try:
        with log.open("wb") as stream:
            result = subprocess.run(
                command, cwd=cwd, stdout=stream, stderr=subprocess.STDOUT,
                timeout=timeout, check=False,
            )
    except subprocess.TimeoutExpired as exc:
        raise RuntimeError(f"Command timed out; see {log}") from exc
    output = log.read_text(encoding="utf-8", errors="replace")
    if show_output or result.returncode != 0:
        print(output if show_output else "\n".join(output.splitlines()[-60:]))
    if result.returncode != 0:
        raise RuntimeError(f"Command failed (exit {result.returncode}): {log}")
    return output


def test_configuration(repo, project, cmake, driver, configuration, scratch, logs):
    print(f"\n== {configuration}: native Windows secure boot ==", flush=True)
    keygen = require_file(project / configuration / "keygen.exe")
    signer = require_file(project / configuration / "sign.exe")
    build = scratch / configuration
    build.mkdir()
    key = build / "wolfboot_signing_private_key.der"
    keystore = build / "keystore.c"

    # Generate a new key with the maintained executable, not a repository key.
    run([keygen, "--ed25519", "--no-overwrite", "-g", key,
         "-keystoreDir", build], build, logs / f"{configuration}-keygen.log",
        show_output=True, timeout=120)
    require_file(key)
    require_file(keystore)
    fresh_key = digest(key)
    fresh_keystore = digest(keystore)

    # BUILD_IMAGE enables the PE application and bootloader targets. Never use
    # the maintained IDE directory as a CMake binary directory.
    run([cmake, "--preset", "vs2026", "-B", build, "-DBUILD_IMAGE=ON",
         "-DSIGN=ED25519", "-DHASH=SHA256",
         f"-DCMAKE_INSTALL_PREFIX={build / 'sbom-install'}"], repo,
        logs / f"{configuration}-configure.log")
    run([cmake, "--build", build, "--config", configuration], repo,
        logs / f"{configuration}-build.log")
    if digest(key) != fresh_key or digest(keystore) != fresh_keystore:
        raise RuntimeError("Scratch build replaced the generated key or keystore")

    image = require_file(build / "test-app" / configuration / "image.exe")
    bootloader = require_file(build / "test-app" / configuration / "wolfboot_sim.exe")
    # The existing driver creates disposable flash images, signs the application,
    # and checks actual authenticated execution and negative cases.
    output = run([sys.executable, driver, image, signer, key,
                  "--bootloader", bootloader, "--keygen", keygen],
                 build, logs / f"{configuration}-secure-boot.log",
                 show_output=True, timeout=300)
    lines = {line.strip() for line in output.splitlines()}
    missing = [marker for marker in PASS_MARKERS if marker not in lines]
    if missing:
        raise RuntimeError("Missing secure-boot test results:\n" + "\n".join(missing))
    if digest(key) != fresh_key or digest(keystore) != fresh_keystore:
        raise RuntimeError("Test driver modified the scratch signing key or keystore")
    print(f"PASS: {configuration} end-to-end secure boot", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--configuration", nargs="+", choices=CONFIGURATIONS,
                        default=list(CONFIGURATIONS))
    args = parser.parse_args()
    if sys.platform != "win32":
        parser.error("Run with native Windows Python from Developer PowerShell, not WSL")
    project = Path(__file__).resolve().parent
    repo = project.parent.parent
    logs = None
    try:
        driver = require_file(repo / "tools" / "unit-tests" / "test-sim-app.py")
        require_file(repo / "CMakePresets.json")
        cmake = shutil.which("cmake")
        if cmake is None:
            raise RuntimeError("CMake not found on PATH; use Developer PowerShell")
        configurations = list(dict.fromkeys(args.configuration))
        for configuration in configurations:
            require_file(project / configuration / "keygen.exe")
            require_file(project / configuration / "sign.exe")
        temp = Path(tempfile.gettempdir()).resolve()
        if temp == repo or repo in temp.parents:
            raise RuntimeError("Windows TEMP must be outside the repository")
        logs = Path(tempfile.mkdtemp(prefix="wolfboot-secure-boot-logs-", dir=temp))
        print(f"Logs: {logs}", flush=True)
        before = maintained_snapshot(project)
        try:
            with tempfile.TemporaryDirectory(prefix="wolfboot-e2e-", dir=temp) as directory:
                scratch = Path(directory)
                for configuration in configurations:
                    test_configuration(repo, project, cmake, driver,
                                       configuration, scratch, logs)
        finally:
            after = maintained_snapshot(project)
            if before != after:
                changed = sorted(str(path) for path in before.keys() | after.keys()
                                 if before.get(path) != after.get(path))
                raise RuntimeError("Maintained inputs changed:\n" + "\n".join(changed))
        print("PASS: maintained projects and signing inputs unchanged")
        print("PASS: native Windows end-to-end secure-boot regression")
        return 0
    except (OSError, RuntimeError) as exc:
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1
    finally:
        if logs is not None:
            print(f"Logs: {logs}", flush=True)


if __name__ == "__main__":
    sys.exit(main())
