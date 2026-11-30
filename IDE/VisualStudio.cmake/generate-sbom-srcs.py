#!/usr/bin/env python3
"""Generate the local SBOM source list from the maintained VS projects."""

import os
from pathlib import Path, PureWindowsPath
import sys
import xml.etree.ElementTree as ET


PROJECT_DIRECTORY = Path(__file__).resolve().parent
REPO_ROOT = PROJECT_DIRECTORY.parent.parent
OUTPUT = PROJECT_DIRECTORY / "wolfboot-sbom-srcs.txt"
NAMESPACE = {"ms": "http://schemas.microsoft.com/developer/msbuild/2003"}

# The SBOM covers the bootloader, HAL, public key and linked wolfCrypt sources,
# not the host signing tools or simulator test executable.
PROJECTS = (
    "wolfboot.vcxproj",
    "wolfboothal.vcxproj",
    "public_key.vcxproj",
    "lib/wolfcrypt.vcxproj",
)


def source_paths(project):
    root = ET.parse(project).getroot()
    paths = []
    for group in root.findall("ms:ItemGroup", NAMESPACE):
        for item in group.findall("ms:ClCompile", NAMESPACE):
            include = item.get("Include", "")
            # These projects use explicit, configuration-independent source
            # items. Do not silently misinterpret more complex MSBuild items.
            if (group.get("Condition") or item.get("Condition")
                    or not include or item.get("Exclude")
                    or item.get("Remove") or item.get("Update")
                    or item.find("ms:ExcludedFromBuild", NAMESPACE) is not None):
                raise ValueError(f"Unsupported conditional or modified source item in {project}: {include}")
            if PureWindowsPath(include).drive or include.startswith(("/", "\\")):
                raise ValueError(f"Nonportable source path in {project}: {include}")
            if any(character in include for character in (";", "*", "?")):
                raise ValueError(f"Unsupported source list or wildcard in {project}: {include}")

            expanded = include.replace("\\", "/")
            expanded = expanded.replace("$(WolfBootSourceDir)", REPO_ROOT.as_posix())
            expanded = expanded.replace("$(MSBuildProjectDirectory)", project.parent.as_posix())
            expanded = expanded.replace("$(WolfBootBuildDir)", PROJECT_DIRECTORY.as_posix())
            if any(marker in expanded for marker in ("$(", "@(", "%(")):
                raise ValueError(f"Unresolved MSBuild expression in {project}: {include}")
            source = (project.parent / expanded).resolve()
            try:
                source.relative_to(REPO_ROOT)
            except ValueError:
                raise ValueError(f"Source outside repository: {source}") from None
            if not source.is_file():
                raise ValueError(f"Required SBOM source missing: {source}")
            paths.append(source)

    # Fail rather than silently omit sources moved into a Choose or Target.
    if len(paths) != len(root.findall(".//ms:ClCompile[@Include]", NAMESPACE)):
        raise ValueError(f"Unsupported nested source items in {project}")
    if not paths:
        raise ValueError(f"No source items in {project}")
    return paths


def main():
    try:
        sources = []
        for name in PROJECTS:
            for source in source_paths(PROJECT_DIRECTORY / name):
                relative = Path(os.path.relpath(source, PROJECT_DIRECTORY)).as_posix()
                if relative not in sources:
                    sources.append(relative)

        # The SBOM driver runs with PROJECT_DIRECTORY as its working directory.
        # Replace any stale list only after all inputs have been validated.
        with OUTPUT.open("w", encoding="utf-8", newline="\n") as stream:
            stream.write("\n".join(sources) + "\n")
        print(f"Generated {OUTPUT.name} ({len(sources)} sources)")
    except (OSError, ValueError, ET.ParseError) as error:
        print(f"SBOM source list generation failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
