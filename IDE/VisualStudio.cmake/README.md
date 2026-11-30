# wolfBoot Visual Studio 2026 projects

The checked-in `wolfBoot.slnx` and `.vcxproj` files are maintained as
Visual Studio/MSBuild projects. They originated from CMake, but normal
Visual Studio builds must not reconfigure or regenerate them. CMake
remains the source build system for wolfBoot and is used for the native
simulator application and bootloader in separate build directories.
The checked-in projects are a convenience for Visual Studio development,
not a replacement for the upstream CMake configuration.

## Prerequisites and checkout

Use native Windows Developer PowerShell for Visual Studio 2026 (x64)
for the Windows commands below, not Ubuntu or WSL Bash. Install the
Desktop development with C++ workload, the required MSVC toolset and
Windows SDK, Git, Python 3 and CMake (4.2 or newer for the VS 2026
generator). Initialize the submodules before configuring or building.

For a new checkout, from a parent directory in Windows Developer
PowerShell (choose an unused destination):

```powershell
git clone --recurse-submodules https://github.com/wolfSSL/wolfBoot.git wolfBoot
cd wolfBoot
git branch --show-current
git rev-parse HEAD
```

Use a revision containing the Visual Studio projects and native Windows
simulator support described here.

For an existing checkout, from the repository root:

```powershell
git submodule update --init --recursive
git submodule status --recursive
Get-Command msbuild, cl, cmake, python, git
cmake --version
python --version
```

## Build with Visual Studio

Clone the repository with its submodules initialized. Use Visual Studio
with the C++ workload, the project toolset and Windows SDK, and Python on
PATH for the SBOM targets. The optional `WolfBootCMakeDir` and
`WolfBootPythonExecutable` MSBuild properties can override the default
CMake and Python locations for custom build commands.

Open `IDE/VisualStudio.cmake/wolfBoot.slnx` in Visual Studio. Select an x64 configuration and
build. No `CMakeCache.txt`, `CMakeFiles/`, or `lib/CMakeFiles/` should be
required by the checked-in project files.

The `rules/` directory contains stable, checked-in custom build inputs.
Keep these files in Git; do not put them in `CMakeFiles/`. The custom
commands remain defined in their respective project files. Some utility
projects intentionally use nonexistent `.always-run` outputs under their
intermediate directories so that the commands can run on each build.
The inert `ZERO_CHECK.vcxproj` is not part of the maintained solution
and does not perform CMake regeneration.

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

## Manual MSBuild commands

From anywhere in the wolfBoot checkout in Windows Developer PowerShell:

```powershell
$repo = git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) { throw 'Not inside the wolfBoot checkout.' }
$vs = Join-Path $repo 'IDE\VisualStudio.cmake'
if (-not (Test-Path -LiteralPath "$vs\wolfBoot.slnx" -PathType Leaf)) {
    throw 'The selected revision does not contain the Visual Studio solution.'
}
Set-Location -LiteralPath $vs
msbuild .\wolfBoot.slnx /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1
```

The solution is under `IDE/VisualStudio.cmake`, not at the repository
root. The commands below assume this working directory unless stated
otherwise. `git rev-parse --show-toplevel` finds the repository root even
if the current directory is already `IDE/VisualStudio.cmake`.

Use `Release`, `MinSizeRel`, or `RelWithDebInfo` in place of `Debug`
to select another configuration. For example:

```powershell
msbuild .\wolfBoot.slnx /t:Build /p:Configuration=Release /p:Platform=x64 /m:1
```

`/m:1` uses one MSBuild worker, as in the regression script, and makes
build logs easier to follow. The same command can be used for incremental
builds; a second invocation should reuse up-to-date compiled outputs.
Some custom commands, including SBOM generation, intentionally run again.
To retain a detailed log outside the checkout:

```powershell
$log = Join-Path $env:TEMP 'wolfboot-msbuild-debug.log'
msbuild .\wolfBoot.slnx /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1 /fl "/flp:logfile=$log;verbosity=normal"
```

Check `$LASTEXITCODE` immediately after a native command. A zero exit
code indicates success. Stop and investigate any unexpected nonzero exit
code before proceeding to dependent steps.

### Individual projects and outputs

From `IDE/VisualStudio.cmake` in Windows Developer PowerShell:

```powershell
msbuild .\keytools.vcxproj /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1
msbuild .\sim_flash_test.vcxproj /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1
msbuild .\binAssemble.vcxproj /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1
```

| Project | Debug output or purpose |
| --- | --- |
| `keytools` | Builds `Debug/keygen.exe` and `Debug/sign.exe` |
| `keystore` | Generates or preserves `keystore.c` and the private key |
| `public_key` | `Debug/public_key.lib` |
| `lib/wolfcrypt` | `lib/Debug/wolfcrypt.lib` |
| `wolfboot` | `Debug/wolfboot.lib` |
| `wolfboothal` | `Debug/wolfboothal.lib` |
| `sim_flash_test` | `Debug/sim_flash_test.exe` |
| `binAssemble` | `bin-assemble.exe` in this directory |
| `wolfboot_sbom_options` | `Debug/wolfboot-sbom-options.h` |
| `sbom` | CycloneDX and SPDX JSON documents |

The maintained solution builds static libraries, host tools and the
flash test; it does not build `wolfboot_sim.exe` or `image.exe`.
`binAssemble`, `install-sbom` and `uninstall-sbom` are optional targets
not selected for the default solution build. Building `binAssemble`
checks compilation and linking, not the assembled output's correctness.
Its output path is shared across configurations.

### Generate, inspect, install and uninstall an SBOM

From `IDE/VisualStudio.cmake` in Windows Developer PowerShell:

```powershell
msbuild .\sbom.vcxproj /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1
Get-Content .\wolfboot-sbom-srcs.txt
Get-ChildItem -File -Filter 'wolfboot-*.json'

msbuild .\install-sbom.vcxproj /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1
Get-ChildItem .\sbom-install\share\doc\wolfboot

msbuild .\uninstall-sbom.vcxproj /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1
```

The source list and the two JSON documents are generated automatically.
The install target copies the documents into the local `sbom-install`
directory, not a system-wide installation. Uninstall removes the installed
copies, not the generated originals. The filenames are shared across
configurations; archive the documents separately if comparing builds.

### Run the flash test manually

From `IDE/VisualStudio.cmake` in Windows Developer PowerShell, after
building the solution or `sim_flash_test`:

```powershell
python ..\..\tools\unit-tests\test-sim-flash.py .\Debug\sim_flash_test.exe
Write-Host "Exit code: $LASTEXITCODE"
```

The Python driver prepares the test flash files and passes the required
arguments to the executable. Running `sim_flash_test.exe` directly
without those arguments is not equivalent to running the test suite.
Expected negative-test diagnostics include missing or invalid flash files,
locked flash access, non-erased writes and injected power failure.
The final result should be:

```text
PASS: simulator flash locking, erase/write, persistence and power failure
Exit code: 0
```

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

## Deliberate CMake generation and upstream changes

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
This is a snapshot comparison workflow, not the normal CMake development
workflow. The CMake source files and presets remain authoritative. Review
source lists, compiler definitions, target dependencies, generated headers,
SBOM settings and signing configuration whenever upstream CMake changes.
For ordinary CMake development, use the separate preset build described
below, with automatic regeneration enabled.

## Validation

From `IDE/VisualStudio.cmake` in Windows PowerShell (Developer PowerShell
recommended for a complete build):

```powershell
.\test-visualstudio.ps1 -StaticOnly
.\test-visualstudio.ps1 -Configuration Debug
.\test-visualstudio.ps1 -Configuration Debug,Release
.\test-visualstudio.ps1
```

The static check does not build or require a pre-generated SBOM source
list. The full regression previews cleanup and asks for confirmation if
there are files to remove. It checks portable inputs, absence of CMake
regeneration metadata, builds, the flash driver, incremental builds,
SBOM generation/install/uninstall, signing key preservation and the Git
working tree. Use `-SkipOptionalTargets` only when intentionally omitting
the optional binary assembly and SBOM install/uninstall checks. Logs are
retained outside the repository and their location is printed.

After a full clean, also open the maintained solution in Visual Studio,
build and check the Git diff:

```powershell
git status --short
git diff --check
git diff --cached --check
```

If Git reports CRLF endings as trailing whitespace, inspect the repository
configuration first. The following one-command override recognizes CRLF
without suppressing actual trailing spaces or tabs:

```powershell
git ls-files --eol -- README.md force-clean.ps1 sbom.vcxproj test-visualstudio.ps1
git -c core.whitespace=blank-at-eol,blank-at-eof,space-before-tab,cr-at-eol diff --check
```

If this resolves the problem, the same `core.whitespace` value may be set
with `git config --local` for this repository only.

### Fresh-clone verification

After committing and making the intended revision available on the remote,
clone that revision into a new path containing spaces, initialize submodules,
and run both regression scripts. For a local committed revision, from the
original repository root in Windows Developer PowerShell:

```powershell
$source = (Get-Location).Path
$revision = (git rev-parse HEAD).Trim()
$clone = Join-Path $env:TEMP ('wolfBoot fresh clone ' + [guid]::NewGuid().ToString('N'))
git clone --recurse-submodules --no-local "$source" "$clone"
cd "$clone"
git checkout --detach "$revision"
git submodule update --init --recursive
cd IDE\VisualStudio.cmake
.\test-visualstudio.ps1
python .\test-secure-boot.py
```

This tests committed files only, not unstaged or staged-but-uncommitted
changes. Do not copy the existing signing keys, caches or generated files
into the clone. Keep the clone private; it will contain disposable signing
material. Review and remove it when finished. A complete fresh-clone pass
is a separate verification from tests in an existing checkout.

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
libraries produced by the maintained solution. Run both regression
suites in a fresh recursive clone to verify all four configurations,
including initial signing key and keystore generation. A successful
build alone does not establish end-to-end secure-boot functionality.

## Manual native Windows secure-boot example

The following steps reproduce the main operations of `test-secure-boot.py`
without using that wrapper. They demonstrate native key generation and
firmware signing with the maintained executables, and build the runnable
bootloader and application using the current CMake sources. No new project
generator or migration scripts are required.

### 1. Prepare the maintained tools and a disposable build directory

Start anywhere inside the wolfBoot checkout in Windows Developer PowerShell
for Visual Studio 2026, including `IDE/VisualStudio.cmake` after running
the regression scripts. The following commands locate the repository root,
verify the solution exists, and switch to the root for the CMake preset
and test driver commands. Build the maintained Debug solution first:

```powershell
$repo = git rev-parse --show-toplevel
if ($LASTEXITCODE -ne 0) { throw 'Not inside the wolfBoot checkout.' }
$vs = Join-Path $repo 'IDE\VisualStudio.cmake'
if (-not (Test-Path -LiteralPath "$vs\wolfBoot.slnx" -PathType Leaf)) {
    throw 'The selected revision does not contain the Visual Studio solution.'
}
Set-Location -LiteralPath $repo
msbuild "$vs\wolfBoot.slnx" /t:Build /p:Configuration=Debug /p:Platform=x64 /m:1
if ($LASTEXITCODE -ne 0) { throw 'Debug build failed.' }

$keygen = Join-Path $vs 'Debug\keygen.exe'
$signer = Join-Path $vs 'Debug\sign.exe'
Get-Item -LiteralPath $keygen, $signer -ErrorAction Stop
$build = Join-Path $env:TEMP ('wolfboot-manual-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $build | Out-Null
$key = Join-Path $build 'wolfboot_signing_private_key.der'
Write-Host "Scratch build: $build"
```

The unique directory is outside the repository, assuming Windows TEMP
has its normal location. Never use the maintained IDE directory or a
production key for this example.

### 2. Generate a test key and matching public keystore

```powershell
& $keygen --ed25519 --no-overwrite -g "$key" -keystoreDir "$build"
if ($LASTEXITCODE -ne 0) { throw 'Key generation failed.' }
Get-Item -LiteralPath $key, "$build\keystore.c" -ErrorAction Stop
```

`-g` selects the output private key; `-keystoreDir` selects the output
folder for the generated public-key C source. `--no-overwrite` protects
existing key material. Both files must be present before configuring the
bootloader. The bootloader must be compiled with the matching public
key; signing with a different key is expected to fail authentication.
Do not print, commit, or distribute the private key.

### 3. Configure and build the native simulator

Remain in the repository root in the same Developer PowerShell session:

```powershell
cmake --preset vs2026 -B "$build" -DBUILD_IMAGE=ON -DSIGN=ED25519 -DHASH=SHA256 `
  -DCMAKE_SUPPRESS_REGENERATION=OFF "-DCMAKE_INSTALL_PREFIX=$build\sbom-install"
if ($LASTEXITCODE -ne 0) { throw 'CMake configuration failed.' }
cmake --build "$build" --config Debug
if ($LASTEXITCODE -ne 0) { throw 'Simulator build failed.' }

$image = Join-Path $build 'test-app\Debug\image.exe'
$bootloader = Join-Path $build 'test-app\Debug\wolfboot_sim.exe'
Get-Item -LiteralPath $image, $bootloader -ErrorAction Stop
```

`BUILD_IMAGE=ON` enables the native Windows PE application and simulator
bootloader. `SIGN` and `HASH` select the authentication configuration.
The explicit `-B` prevents CMake from overwriting the checked-in projects.
Unlike the maintained solution, this generated build tree may and should
regenerate when its CMake inputs change. Re-run the build command after
editing CMake inputs; no manual project XML changes should be necessary
in this scratch tree. The initial-cache snapshot used for comparing
maintained projects is not needed for this preset build.

The application and bootloader are separate executables. The latter
verifies the wolfBoot-signed image, then launches its PE payload on
Windows. The pre-generated scratch key and keystore should be preserved
by the build. The generated solution in `$build` can also be opened in
Visual Studio for debugging while the scratch directory exists.

### 4. Sign the application manually

Copy the unsigned PE into the scratch directory so these examples do not
replace the signed image that CMake may have produced during the build:

```powershell
$payload = Join-Path $build 'manual-image.exe'
Copy-Item -LiteralPath $image -Destination $payload
& $signer --ed25519 --sha256 "$payload" "$key" 1
if ($LASTEXITCODE -ne 0) { throw 'Version 1 signing failed.' }
& $signer --ed25519 --sha256 "$payload" "$key" 2
if ($LASTEXITCODE -ne 0) { throw 'Version 2 signing failed.' }
Get-ChildItem "$build\manual-image_v*_signed.bin"
```

The last argument is the firmware version. Each output contains a
wolfBoot manifest and the application payload; it is not an ordinary
Windows executable or a Windows Authenticode signature. Successful
signing alone does not prove that the bootloader accepts the image.
See the [wolfBoot key tools manual](https://www.wolfssl.com/documentation/manuals/wolfboot/appendix11.html)
for additional signing options.

### 5. Exercise actual boot, update and rejection behavior

Run the existing application test driver explicitly from the repository
root in the same Developer PowerShell session:

```powershell
python .\tools\unit-tests\test-sim-app.py "$image" "$signer" "$key" `
  --bootloader "$bootloader" --keygen "$keygen"
Write-Host "Exit code: $LASTEXITCODE"
```

The driver creates its own isolated flash images and signs its own test
payloads; it does not consume the two manual signed files from step 4.
It exercises authenticated execution, updating, confirmation, rollback,
interrupted updates, malformed images, wrong keys and PE handling. This
is preferable to launching the bare bootloader with an unprepared flash
file. Running `image.exe` alone does not establish authenticated boot.
Expected output includes:

```text
PASS: authenticated boot, update, rollback and tampered update rejection
PASS: rejected wrong signing key
PASS: interrupted update resumes and persists confirmed version
PASS: exact PE length, invalid PE rejection and temporary cleanup
Exit code: 0
```

Use the wrapper in the previous section for automated checks of every
completion marker, key preservation and retained logs. The manual steps
are useful for inspecting artifacts and troubleshooting individual stages.

### 6. Finish the manual session

The scratch directory contains the generated solution, executables,
signed images and disposable signing key. Keep it while debugging. Close
any Visual Studio solution using it, review the exact path, and remove
only that directory when finished:

```powershell
Write-Host "$build"
Get-ChildItem -LiteralPath $build
Remove-Item -LiteralPath $build -Recurse -Confirm
```

Do not remove the maintained solution or its signing inputs. For native
Ubuntu or WSL builds, follow the repository's CMake documentation and
use a separate Linux build directory; the MSBuild and Windows PE tests
above require native Windows.
