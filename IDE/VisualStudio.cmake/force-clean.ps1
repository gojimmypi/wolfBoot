# Directory/file        Full   BuildOnly  Reason
# --------------------  -----  ---------  ------------------------------------------
# _build                No     No         May contain configuration and signing keys
# CMakeFiles            Yes    No         CMake regeneration dependencies
# lib/CMakeFiles        Yes    No         CMake regeneration dependencies
# CMakeCache.txt        Yes    No         Machine-specific CMake cache
# bin-assemble.exe      Yes    Yes        Generated host executable
# Debug                 Yes    Yes        Compiled output
# Release               Yes    Yes        Compiled output
# MinSizeRel            Yes    Yes        Compiled output
# RelWithDebInfo        Yes    Yes        Compiled output
# host_shims            No     No         Generated compatibility headers
# lib                   No     No         Contains wolfcrypt.vcxproj
# obj                   Yes    Yes        Intermediate objects
# obj_bin_assemble      Yes    Yes        Intermediate objects
# obj_keygen            Yes    Yes        Intermediate objects
# obj_sign              Yes    Yes        Intermediate objects
# sbom-install          Yes    Yes        Locally installed SBOM copies
# wolfboot-sbom-srcs.txt Yes    Yes        Generated SBOM source list
# x64                   Yes    Yes        Intermediate build output
# *.dir                 Yes    Yes        CMake target intermediates
# .vs                   No     No         Visual Studio local settings
# initial-cache.cmake   No     No         Portable CMake configuration
# cmake_install.cmake   No     No         Retained installation script
# *.vcxproj*            No     No         Retained Visual Studio projects
# *.slnx                No     No         Retained Visual Studio solution
#
# Full cleanup: .\force-clean.ps1
# Build only:   .\force-clean.ps1 -BuildOnly
# The checked-in Visual Studio solution does not require CMake reconfiguration.
# Explicit CMake generation must use a separate build directory.

param(
    [switch]$BuildOnly,
    [switch]$ResetCMake  # Compatibility with earlier versions; full cleanup is now the default.
)

if ($BuildOnly -and $ResetCMake) {
    throw "-BuildOnly and -ResetCMake cannot be combined."
}

$directoryNames = @(
    'Debug'
    'Release'
    'MinSizeRel'
    'RelWithDebInfo'
    'obj'
    'obj_bin_assemble'
    'obj_keygen'
    'obj_sign'
    'sbom-install'
    'x64'
)

# The lib directory contains both a retained project and generated output.
# Clean its generated output without deleting the directory itself.
$libDirectory = Join-Path $PSScriptRoot 'lib'
$buildDirectories = @($PSScriptRoot)
if (Test-Path -LiteralPath $libDirectory -PathType Container) {
    $buildDirectories += $libDirectory
}

if (-not $BuildOnly) {
    $directoryNames += 'CMakeFiles'
}

$directories = @(
    foreach ($buildDirectory in $buildDirectories) {
        Get-ChildItem -LiteralPath $buildDirectory -Directory -Force -ErrorAction Stop |
            Where-Object { $_.Name -in $directoryNames }
    }
    Get-ChildItem -LiteralPath $PSScriptRoot -Directory -Recurse -Force -Filter '*.dir' -ErrorAction Stop |
        Where-Object {
            # Do not select intermediate directories within retained local directories.
            $relativePath = $_.FullName.Substring($PSScriptRoot.Length)
            $relativePath -notmatch '[\\/](_build|host_shims|\.vs|CMakeFiles)[\\/]'
        }
)

$files = @()
foreach ($name in @('bin-assemble.exe', 'wolfboot-sbom-srcs.txt')) {
    $path = Join-Path $PSScriptRoot $name
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $files += Get-Item -LiteralPath $path -Force -ErrorAction Stop
    }
}
if (-not $BuildOnly) {
    $cachePath = Join-Path $PSScriptRoot 'CMakeCache.txt'
    if (Test-Path -LiteralPath $cachePath -PathType Leaf) {
        $files += Get-Item -LiteralPath $cachePath -Force -ErrorAction Stop
    }
}

# Delete nested directories before their parents.
$directories = $directories | Sort-Object { $_.FullName.Length } -Descending

if (-not $directories -and -not $files) {
    Write-Host 'No matching files or directories found.'
    return
}

Write-Warning 'Close any Visual Studio solution or folder using this checkout before cleaning. Unrelated instances may remain open. Review the listed paths before confirming deletion.'
if (-not $BuildOnly) {
    Write-Host 'Full cleanup removes local CMake metadata. The checked-in Visual Studio projects are retained.'
}

# Preview every file and directory that will be removed.
try {
    $deletions = @(
        foreach ($file in $files) {
            $file.FullName
        }
        foreach ($directory in $directories) {
            $directory.FullName
            Get-ChildItem -LiteralPath $directory.FullName -Recurse -Force -ErrorAction Stop |
                ForEach-Object { $_.FullName }
        }
    ) | Sort-Object -Unique
}
catch {
    Write-Error "Unable to complete deletion preview: $_"
    return
}

Write-Host 'The following files and directories will be deleted:'
$deletions | ForEach-Object { Write-Host $_ }
Write-Host "Total paths: $($deletions.Count)"

$confirmation = Read-Host 'Type YES to delete the files and directories listed above'
if ($confirmation -cne 'YES') {
    return
}

$directories | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop }

$files | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop }
