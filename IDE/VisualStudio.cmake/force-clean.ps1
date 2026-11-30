# Directory/file        Clean  Reset  Reason
# --------------------  -----  -----  ------------------------------------------
# _build                No     No     May contain configuration and signing keys
# CMakeFiles            No     Yes    CMake regeneration dependencies
# lib/CMakeFiles        No     Yes    CMake regeneration dependencies
# CMakeCache.txt        No     Yes    Machine-specific CMake cache
# Debug                 Yes    Yes    Compiled output
# Release               Yes    Yes    Compiled output
# MinSizeRel            Yes    Yes    Compiled output
# RelWithDebInfo        Yes    Yes    Compiled output
# host_shims            No     No     Generated compatibility headers
# lib                   No     No     Contains wolfcrypt.vcxproj
# obj                   Yes    Yes    Intermediate objects
# obj_bin_assemble      Yes    Yes    Intermediate objects
# obj_keygen            Yes    Yes    Intermediate objects
# obj_sign              Yes    Yes    Intermediate objects
# sbom-install          Yes    Yes    Locally installed SBOM copies
# x64                   Yes    Yes    Intermediate build output
# *.dir                 Yes    Yes    CMake target intermediates
# .vs                   No     No     Visual Studio local settings
# initial-cache.cmake   No     No     Portable CMake configuration
# cmake_install.cmake   No     No     Retained installation script
# *.vcxproj*            No     No     Retained Visual Studio projects
# *.slnx                No     No     Retained Visual Studio solution
#
# Clean: .\force-clean.ps1
# Reset: .\force-clean.ps1 -ResetCMake
# Reset requires CMake reconfiguration before building again.
# CMake regeneration may overwrite the portable Visual Studio project files.

param(
    [switch]$ResetCMake
)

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

if ($ResetCMake) {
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
if ($ResetCMake) {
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

Write-Warning 'Close Visual Studio before cleaning. Review the listed files and directories before confirming deletion.'
if ($ResetCMake) {
    Write-Warning 'CMake must be reconfigured before building again. Regeneration may overwrite portable Visual Studio project files.'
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
