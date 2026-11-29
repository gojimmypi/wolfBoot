#!/usr/bin/env python3
"""Capture wolfBoot's native MSVC simulator settings for SBOM --options-h.

Do not modify the vendored compliance driver. MSVC has no documented -dM
counterpart: /d1PP retains definitions in preprocessor output. Check that
it works, then use an ordinary /EP pass to confirm which object-like macros
are still defined. Never silently produce a source-only SBOM on failure.
"""

import argparse
import re
import subprocess
import sys
import tempfile
from pathlib import Path


DEFINE = re.compile(r"^\s*#\s*define\s+([A-Za-z_]\w*)(.*)$")
UNDEF = re.compile(r"^\s*#\s*undef\s+([A-Za-z_]\w*)\b")
ACTIVE = re.compile(r'^\s*wolfboot_sbom_active\s+"([A-Za-z_]\w*)"\s*$')
PROBE = "wolfboot_sbom_probe"
REMOVED = "wolfboot_sbom_removed"


def read_definitions(text, initial):
    """Keep the last object-like definition; discard functions and undefs."""
    definitions = dict(initial)
    # Preprocessor output may contain continued replacement lists.
    for line in text.replace("\\\n", "").splitlines():
        match = DEFINE.match(line)
        if match:
            name, value = match.groups()
            if value.startswith("("):
                definitions.pop(name, None)
            else:
                definitions[name] = value.strip()
            continue
        match = UNDEF.match(line)
        if match:
            definitions.pop(match.group(1), None)
    return definitions


def preprocess(command, source, dump=False):
    args = list(command)
    if dump:
        args.append("/d1PP")
    args.append(str(source))
    result = subprocess.run(args, capture_output=True, text=True,
                            errors="replace", check=False)
    if result.returncode != 0:
        raise RuntimeError(
            f"MSVC SBOM preprocessing failed ({result.returncode}). "
            "Use the selected Visual Studio toolset and its SDK include paths.\n"
            f"{result.stderr}\n{result.stdout[-4000:]}")
    return result.stdout


def capture(args):
    command = [args.compiler, "/nologo", "/TC", "/EP"]
    if args.compiler_id == "MSVC":
        command.extend(["/Zc:preprocessor", "/Umin", "/Umax", "/USIGN", "/UHASH"])
    if args.configuration == "Debug":
        command.append("/MDd")
    else:
        command.extend(["/MD", "/DNDEBUG"])
    for directory in args.include_dir:
        command.extend(["/I", directory])

    initial = {}
    for definition in args.define:
        name, separator, value = definition.partition("=")
        if not re.fullmatch(r"[A-Za-z_]\w*", name):
            raise ValueError(f"Invalid SBOM configuration definition: {definition}")
        initial[name] = value if separator else "1"
        command.append("/D" + definition)

    # Forward slashes are understood by both MSVC and clang-cl. A real source
    # file avoids the GCC-specific stdin/NUL convention and permits paths with
    # spaces. /FI applies the settings before the capability probes.
    command.extend(["/FI", str(Path(args.settings_h).resolve())])
    probe = (f"#define {PROBE} 1\n#undef {PROBE}\n#define {PROBE} 2\n"
             f"#define {REMOVED} 1\n#undef {REMOVED}\n")
    with tempfile.TemporaryDirectory(prefix="wolfboot sbom ") as directory:
        source = Path(directory) / "settings.c"
        source.write_text(probe, encoding="ascii")
        definitions = read_definitions(preprocess(command, source, dump=True), initial)
        if definitions.get(PROBE) != "2":
            raise RuntimeError("MSVC /d1PP did not retain macro definitions. "
                               "Use a supported toolset or configure HOSTCC "
                               "with a GCC-compatible host preprocessor.")
        # Some toolsets may retain #define but omit #undef. A second, ordinary
        # preprocessor pass tests final membership, not the historical list.
        names = sorted(set(definitions) | {PROBE, REMOVED})
        checks = [probe]
        for name in names:
            checks.append(f'#ifdef {name}\nwolfboot_sbom_active "{name}"\n#endif\n')
        source.write_text("".join(checks), encoding="ascii")
        active = set()
        for line in preprocess(command, source).splitlines():
            match = ACTIVE.match(line)
            if match:
                active.add(match.group(1))
        if PROBE not in active or REMOVED in active:
            raise RuntimeError("MSVC SBOM final macro membership probe failed")

    required = {"WOLFSSL_USER_SETTINGS", "WOLFCRYPT_ONLY"}
    if "WOLFBOOT_SIGN_ED25519" in initial:
        required.add("HAVE_ED25519")
    if "WOLFBOOT_HASH_SHA256" in initial:
        required.add("WOLFBOOT_ENABLE_HASH_SHA256")
    for name in sorted(required):
        if name not in active or name not in definitions:
            raise RuntimeError(f"MSVC SBOM settings capture is missing {name}")
    # The two probe names are never part of the product configuration.
    active.discard(PROBE)
    active.discard(REMOVED)
    lines = []
    for name in sorted(active):
        if name in definitions:
            lines.append(f"#define {name} {definitions[name]}".rstrip())
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", required=True)
    parser.add_argument("--compiler-id", choices=("MSVC", "Clang"), required=True)
    parser.add_argument("--configuration", required=True)
    parser.add_argument("--settings-h", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--include-dir", action="append", default=[])
    parser.add_argument("--define", action="append", default=[])
    args = parser.parse_args()
    try:
        # Do not leave an old capture looking current after a failed run.
        if args.output.exists():
            args.output.unlink()
        text = capture(args)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(text, encoding="utf-8")
    except (OSError, RuntimeError, ValueError) as error:
        print(f"ERROR: {error}", file=sys.stderr)
        return 1
    print(f"Captured native simulator settings: {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
