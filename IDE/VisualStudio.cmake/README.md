# Portable Visual Studio projects

The checked-in `wolfBoot.slnx` and `.vcxproj` files are maintained as
Visual Studio/MSBuild projects. They originated from CMake, but normal
Visual Studio builds must not reconfigure or regenerate them.

## Build with Visual Studio

Clone the repository with its submodules initialized. Use Visual Studio
with the C++ workload, the project toolset and Windows SDK, and Python on
PATH for the SBOM targets. The optional `WolfBootCMakeDir` and
`WolfBootPythonExecutable` MSBuild properties can override the default
CMake and Python locations for custom build commands.

Open `wolfBoot.slnx` in Visual Studio. Select an x64 configuration and
build. No `CMakeCache.txt`, `CMakeFiles/`, or `lib/CMakeFiles/` should be
required by the checked-in project files.

The `rules/` directory contains stable, checked-in custom build inputs.
Keep these files in Git; do not put them in `CMakeFiles/`. The custom
commands remain defined in their respective project files. Some utility
projects intentionally use nonexistent `.always-run` outputs under their
intermediate directories so that the commands can run on each build.
The inert `ZERO_CHECK.vcxproj` is retained only to replace the former
regeneration project when applying this update; it is not in the solution.

The checked-in configuration and input files must also be present. In
particular, `target.h` must match the selected simulator partition layout,
`host_shims/` must contain the required compatibility headers. Review
these inputs for machine-specific paths before claiming fresh-clone
build support.

The SBOM project runs `generate-sbom-srcs.py` before invoking the SBOM
driver in each build configuration. The script reads the explicit
`ClCompile` source items from `wolfboot.vcxproj`, `wolfboothal.vcxproj`,
`public_key.vcxproj`, and `lib/wolfcrypt.vcxproj`, including the generated
`keystore.c`. It writes `wolfboot-sbom-srcs.txt` with paths relative to
this directory. Keep that generated list ignored by Git. No separate
source inventory or CMake configuration is needed. If these projects
begin using conditional, wildcard, or imported source items, review the
source-list generator as well.
Do not commit private signing keys. Retain the existing key-generation
options and keep any existing keys outside routine cleanup.

The `sim_requires_posix` project is not a member of the solution; its
existing explicit POSIX-only diagnostic behavior is unchanged.

## Clean

Close any Visual Studio solution or folder using this checkout before
cleaning or running the full regression test. Other Visual Studio instances
may remain open. The scripts do not determine which checkout each running
instance is using.

From `IDE/VisualStudio.cmake` in Windows PowerShell:

```powershell
.\force-clean.ps1
```

This removes local CMake metadata and known build outputs after preview
and confirmation, including the generated SBOM source list. Use
`-BuildOnly` to keep the local CMake metadata.
The `-ResetCMake` switch is accepted for compatibility and is equivalent
to the default full clean. The maintained project files, rule inputs,
configuration header and signing keys are not cleanup targets.

## Deliberate CMake generation

Do not configure CMake with `IDE/VisualStudio.cmake` as its binary
directory: doing so overwrites the maintained projects. If regeneration
is required, use a separate scratch binary directory and review any
project changes before incorporating them.

From the repository root in Windows Developer PowerShell:

```powershell
cmake -S . -B build/wolfboot-vs-regenerate `
  -G "Visual Studio 18 2026" -A x64 `
  -C IDE/VisualStudio.cmake/initial-cache.cmake
```

The initial cache preserves the simulator settings and disables automatic
CMake regeneration. Generated projects in the scratch directory are not
portable replacements for the maintained projects. Do not copy generated
absolute paths, cache files, signing keys, or toolchain detection results
into Git. Changes to CMake inputs will no longer automatically update the
maintained Visual Studio solution; review and apply such changes explicitly.

## Validation

After a full clean, open the maintained solution, build, and check the
Git diff. Repeat from a separate fresh clone, including a clone path with
spaces. Verify all four configurations and the key generation and SBOM
outputs separately. The current update was statically checked, not built
with Windows MSBuild.

## Native Windows end-to-end secure boot

After building the maintained solution, run the following from
`IDE/VisualStudio.cmake` in Developer PowerShell for Visual Studio 2026
with native Windows Python and CMake on PATH:

```powershell
python .\test-secure-boot.py --configuration Debug
```

Omit `--configuration` to test all four x64 configurations. The script
uses the existing `keygen.exe` and `sign.exe` in each configuration's
output directory; build those outputs first. It generates a disposable
ED25519 key and keystore with that keygen executable, then uses the
`vs2026` CMake preset with `BUILD_IMAGE=ON` in a separate temporary binary
directory to build `image.exe` and `wolfboot_sim.exe`. The maintained
solution is not regenerated. The test driver is the existing
`tools/unit-tests/test-sim-app.py`, with the maintained signing and
key-generation executables, disposable key, and scratch bootloader.

The test requires successful application execution, authenticated boot,
update and rollback, rejection of corrupted and wrong-key images,
argument forwarding, interrupted-update recovery, and PE handling.
Missing test completion markers are failures even if the driver returns
zero. Temporary build directories and test keys are removed when the
script exits normally or handles a test failure. Logs are retained under
Windows TEMP, outside the repository; their location is printed.
The script also checks that the maintained projects, target header,
keystore and signing key have not changed.

This supplements `test-visualstudio.ps1`; it does not replace it. The
bootloader and application are currently built by CMake in the scratch
directory, not by the maintained solution. This tests the maintained
key tools and the native simulator source build, not the exact static
libraries produced by the maintained solution. Native Windows runtime
validation of this wrapper is required before declaring a pass.
