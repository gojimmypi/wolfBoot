#!/usr/bin/env python3
"""Exercise the standard internal-flash ED25519/SHA256 simulator application.

Uses the geometry from config/examples/sim.config and the vs2026 preset.
Direct application tests do not authenticate or execute the flash payload.
An optional bootloader executable enables end-to-end authentication tests.
"""

import argparse
import os
import pathlib
import shutil
import subprocess
import tempfile


BOOT_OFFSET = 0x80000
UPDATE_OFFSET = 0x100000
SWAP_OFFSET = 0x180000
PARTITION_SIZE = 0x40000
SECTOR_SIZE = 0x1000
HEADER_SIZE = 256
FLASH_SIZE = SWAP_OFFSET + SECTOR_SIZE


def run(executable, directory, *args, expected="", expected_code=0,
        stderr_contains=None, env=None):
    result = subprocess.run([str(executable), *args], cwd=directory, env=env,
                            capture_output=True, text=True, timeout=60)
    if (result.returncode != expected_code or result.stdout.strip() != expected or
            (stderr_contains is not None and stderr_contains not in result.stderr)):
        raise RuntimeError(f"Failed: {executable.name} {args}\n"
                           f"exit={result.returncode}\n"
                           f"stdout={result.stdout}\nstderr={result.stderr}")


def sign_image(signer, key, image, version):
    env = os.environ.copy()
    env["IMAGE_HEADER_SIZE"] = str(HEADER_SIZE)
    subprocess.run([str(signer), "--ed25519", "--sha256", str(image),
                    str(key), str(version)], cwd=image.parent, env=env,
                   check=True, timeout=60)
    signed = image.with_name(f"{image.stem}_v{version}_signed.bin")
    data = signed.read_bytes()
    # Keep the last two sectors free for write-once partition trailers.
    if len(data) > PARTITION_SIZE - 2 * SECTOR_SIZE:
        raise RuntimeError("Signed application is too large for test geometry")
    if data[HEADER_SIZE:] != image.read_bytes():
        raise RuntimeError("Signed application payload differs from input")
    return data


def init_flash(path, boot, update=b""):
    data = bytearray(b"\xff" * FLASH_SIZE)
    data[BOOT_OFFSET:BOOT_OFFSET + len(boot)] = boot
    data[UPDATE_OFFSET:UPDATE_OFFSET + len(update)] = update
    path.write_bytes(data)


def check_state(flash, partition, state):
    end = partition + PARTITION_SIZE
    for offset in (end, end - SECTOR_SIZE):
        if flash[offset - 5:offset] == bytes([state]) + b"BOOT":
            return
    raise RuntimeError(f"Partition state {state:02x} not persisted")


def test_app(app, flash, v1, v2):
    init_flash(flash, v1, v2)
    run(app, flash.parent, "get_version", expected="1")
    run(app, flash.parent, "update_trigger", "get_state", expected="70")
    run(app, flash.parent, "get_state", expected="70")
    run(app, flash.parent, "success")
    run(app, flash.parent, "get_version", expected="1")
    data = flash.read_bytes()
    check_state(data, BOOT_OFFSET, 0x00)
    check_state(data, UPDATE_OFFSET, 0x70)
    if data[BOOT_OFFSET:BOOT_OFFSET + len(v1)] != v1:
        raise RuntimeError("Boot payload modified by application")
    if data[UPDATE_OFFSET:UPDATE_OFFSET + len(v2)] != v2:
        raise RuntimeError("Update payload modified by application")
    print("PASS: direct application version, update trigger and confirmation",
          flush=True)


def corrupt_signature(image):
    # The manifest uses little-endian TLVs starting at byte 8; 0xff is padding.
    offset = 8
    while offset < HEADER_SIZE:
        if image[offset] == 0xff:
            offset += 1
            continue
        if offset + 4 > HEADER_SIZE:
            break
        tag = int.from_bytes(image[offset:offset + 2], "little")
        length = int.from_bytes(image[offset + 2:offset + 4], "little")
        offset += 4
        if length == 0 or offset + length > HEADER_SIZE:
            break
        if tag == 0x20 and length == 64:
            corrupt = bytearray(image)
            corrupt[offset] ^= 1
            return corrupt
        offset += length
    raise RuntimeError("ED25519 signature TLV not found")


def test_boot(bootloader, flash, v1, v2, wrong_key_image=None, invalid_pe=None):
    directory = flash.parent
    exec_temp = directory / "native launcher temporary files"
    env = os.environ.copy()
    if os.name == "nt":
        exec_temp.mkdir()
        env["TEMP"] = str(exec_temp)
        env["TMP"] = str(exec_temp)

    def boot(*args, **kwargs):
        run(bootloader, directory, *args, env=env, **kwargs)
        if os.name == "nt" and any(exec_temp.iterdir()):
            raise RuntimeError("Native launcher left temporary files behind")

    init_flash(flash, v1, v2)
    boot("get_version", expected="1")
    boot("success", "update_trigger")
    boot("get_version", expected="2")
    boot("get_version", expected="1")
    init_flash(flash, v1, v2)
    boot("success", "update_trigger")
    boot("get_version", "success", expected="2")
    boot("get_version", expected="2")
    corrupt = bytearray(v2)
    corrupt[HEADER_SIZE] ^= 1
    init_flash(flash, v1, corrupt)
    boot("success", "update_trigger")
    boot("get_version", expected="1")
    print("PASS: authenticated boot, update, rollback and tampered update rejection",
          flush=True)

    # No valid recovery slot: the application must not be reached at all.
    corrupt = bytearray(v1)
    corrupt[-1] ^= 1
    cases = [("payload", corrupt), ("signature", corrupt_signature(v1)),
             ("truncated payload", v1[:-16])]
    oversized = bytearray(v1)
    oversized[4:8] = PARTITION_SIZE.to_bytes(4, "little")
    cases.append(("oversized manifest", oversized))
    if wrong_key_image is not None:
        cases.append(("wrong signing key", wrong_key_image))
    for name, bad_image in cases:
        init_flash(flash, bad_image)
        boot("echo_arg", "UNEXPECTED_EXECUTION", expected_code=ord("P"),
             stderr_contains="wolfBoot: PANIC!")
        print(f"PASS: rejected {name}", flush=True)

    init_flash(flash, v1)
    argument = 'argument with spaces "quotes" and trailing slash ' + chr(92)
    boot("echo_arg", argument, expected=argument)
    boot("exit_status", expected_code=37)
    print("PASS: authenticated argument forwarding and child exit status", flush=True)

    init_flash(flash, v1, v2)
    boot("success", "update_trigger")
    boot("powerfail", "0", "get_version", stderr_contains="POWER FAILURE")
    boot("get_version", "success", expected="2")
    boot("get_version", expected="2")
    print("PASS: interrupted update resumes and persists confirmed version", flush=True)

    if os.name == "nt":
        init_flash(flash, v1)
        # Verify only authenticated bytes, not the rest of the BOOT slot,
        # became the actual on-disk PE executable.
        with flash.open("r+b") as stream:
            stream.seek(BOOT_OFFSET + len(v1))
            stream.write(b"UNAUTHENTICATED TRAILING BYTES")
        boot("get_executable_size", expected=str(len(v1) - HEADER_SIZE))
        if invalid_pe is not None:
            init_flash(flash, invalid_pe)
            boot("echo_arg", "UNEXPECTED_EXECUTION", expected_code=1,
                 stderr_contains="CreateProcessW authenticated executable")
        print("PASS: exact PE length, invalid PE rejection and temporary cleanup",
              flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("application", type=pathlib.Path)
    parser.add_argument("signer", type=pathlib.Path)
    parser.add_argument("key", type=pathlib.Path)
    parser.add_argument("--bootloader", type=pathlib.Path)
    parser.add_argument("--keygen", type=pathlib.Path,
                        help="generate a disposable unrelated key for rejection testing")
    args = parser.parse_args()
    if args.keygen and not args.bootloader:
        parser.error("--keygen requires --bootloader")
    app = args.application.resolve(strict=True)
    signer = args.signer.resolve(strict=True)
    key = args.key.resolve(strict=True)
    bootloader = args.bootloader.resolve(strict=True) if args.bootloader else None
    with tempfile.TemporaryDirectory(prefix="wolfboot application test ") as tmp:
        directory = pathlib.Path(tmp)
        image = directory / app.name
        shutil.copyfile(app, image)
        v1 = sign_image(signer, key, image, 1)
        v2 = sign_image(signer, key, image, 2)
        flash = directory / "internal_flash.dd"
        test_app(app, flash, v1, v2)
        if bootloader:
            wrong_key_image = None
            invalid_pe = None
            if args.keygen:
                keygen = args.keygen.resolve(strict=True)
                other = directory / "unrelated signing key"
                other.mkdir()
                wrong_key = other / "wrong.der"
                subprocess.run([str(keygen), "--ed25519", "--no-overwrite",
                                "-g", str(wrong_key), "-keystoreDir", str(other)],
                               cwd=other, check=True, timeout=60)
                wrong_key_image = sign_image(signer, wrong_key, image, 3)
            if os.name == "nt":
                invalid_image = directory / "invalid.exe"
                invalid_image.write_bytes(b"MZ" + bytes(128))
                invalid_pe = sign_image(signer, key, invalid_image, 1)
            test_boot(bootloader, flash, v1, v2, wrong_key_image, invalid_pe)
        flash.unlink()


if __name__ == "__main__":
    main()
