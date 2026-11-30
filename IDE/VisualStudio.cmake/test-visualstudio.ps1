# Local regression test for the maintained Windows Visual Studio solution.
# Close any Visual Studio solution or folder using this checkout.
# Other Visual Studio instances may remain open. Logs are outside the repository.
# Requires Windows PowerShell 5.1 or later, Git, Visual Studio/MSBuild,
# the C++ workload, Python, CMake and initialized repository submodules.
[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [ValidateSet('Debug', 'Release', 'MinSizeRel', 'RelWithDebInfo')]
    [string[]]$Configuration = @('Debug', 'Release', 'MinSizeRel', 'RelWithDebInfo'),
    [switch]$StaticOnly,
    [switch]$SkipOptionalTargets,
    [string]$MSBuildPath
)

$ErrorActionPreference = 'Stop'
$projectDirectory = $PSScriptRoot
$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $projectDirectory '..\..'))
$solution = Join-Path $projectDirectory 'wolfBoot.slnx'
$cleanScript = Join-Path $projectDirectory 'force-clean.ps1'
$gitScope = 'IDE/VisualStudio.cmake'
$cachePaths = @('CMakeCache.txt', 'CMakeFiles', 'lib\CMakeFiles')
$keyPath = Join-Path $projectDirectory 'wolfboot_signing_private_key.der'
$sbomSourcesPath = Join-Path $projectDirectory 'wolfboot-sbom-srcs.txt'
$logDirectory = $null

function Invoke-Git {
    param([string[]]$GitArguments)
    $result = & git -C $repoRoot @GitArguments
    if ($LASTEXITCODE -ne 0) {
        if ($GitArguments -contains '--check') {
            $result | ForEach-Object { Write-Host $_ }
        }
        throw "Git failed: $($GitArguments -join ' ') (exit $LASTEXITCODE)"
    }
    return $result
}

function Assert-File {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required file missing: $Path"
    }
}

function Assert-NonemptyFile {
    param([string]$Path)
    Assert-File $Path
    if ((Get-Item -LiteralPath $Path).Length -eq 0) {
        throw "Empty output: $Path"
    }
}

function Get-MaintainedFiles {
    foreach ($directory in @($projectDirectory, (Join-Path $projectDirectory 'lib'))) {
        Get-ChildItem -LiteralPath $directory -File -Force | Where-Object {
            $_.Name -like '*.vcxproj' -or $_.Name -like '*.vcxproj.filters' -or
            $_.Name -like '*.slnx' -or $_.Name -like '*.props' -or
            $_.Name -like '*.targets' -or $_.Name -like '*.ps1' -or
            $_.Name -like '*.cmake' -or $_.Name -like 'README*' -or
            $_.Name -in @('target.h', 'generate-sbom-srcs.py')
        }
    }
    foreach ($name in @('rules', 'host_shims')) {
        Get-ChildItem -LiteralPath (Join-Path $projectDirectory $name) -File -Recurse -Force
    }
}

function Get-FileSnapshot {
    $snapshot = @{}
    foreach ($file in Get-MaintainedFiles) {
        $snapshot[$file.FullName] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    return $snapshot
}

function Get-GitSnapshot {
    # Compare against the starting state, not HEAD alone: staged and unstaged
    # development changes are allowed, but the test must not change them.
    return @{
        Index = ((Invoke-Git @('diff', '--cached', '--binary', '--no-ext-diff', '--no-textconv', '--no-color', '--')) -join "`n")
        Worktree = ((Invoke-Git @('diff', '--binary', '--no-ext-diff', '--no-textconv', '--no-color', '--')) -join "`n")
    }
}

function Assert-Unchanged {
    $currentFiles = Get-FileSnapshot
    $changed = @()
    foreach ($path in $originalFiles.Keys) {
        if (-not $currentFiles.ContainsKey($path) -or $currentFiles[$path] -cne $originalFiles[$path]) {
            $changed += $path
        }
    }
    foreach ($path in $currentFiles.Keys) {
        if (-not $originalFiles.ContainsKey($path)) {
            $changed += $path
        }
    }
    if ($changed.Count -gt 0) {
        throw "Maintained files changed during the test:`n$($changed -join "`n")"
    }
    if ($null -ne $originalKeyHash) {
        Assert-File $keyPath
        if ((Get-FileHash -LiteralPath $keyPath -Algorithm SHA256).Hash -cne $originalKeyHash) {
            throw 'The existing signing key changed. Stop and investigate.'
        }
    }
    $currentGit = Get-GitSnapshot
    if ($currentGit.Index -cne $originalGit.Index -or $currentGit.Worktree -cne $originalGit.Worktree) {
        throw 'Tracked repository state changed during the test. Review git diff and git diff --cached.'
    }
}

function Assert-NoCMakeMetadata {
    foreach ($name in $cachePaths) {
        $path = Join-Path $projectDirectory $name
        if (Test-Path -LiteralPath $path) {
            throw "CMake metadata remains or was regenerated: $path"
        }
    }
}

function Resolve-MSBuild {
    if ($MSBuildPath) {
        Assert-File $MSBuildPath
        return (Resolve-Path -LiteralPath $MSBuildPath).Path
    }
    $command = Get-Command MSBuild.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) {
        return $command.Source
    }
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    Assert-File $vswhere
    $install = & $vswhere -latest -products '*' -requires Microsoft.Component.MSBuild Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $install) {
        throw 'No suitable Visual Studio installation found. Use Developer PowerShell or -MSBuildPath.'
    }
    foreach ($relative in @('MSBuild\Current\Bin\amd64\MSBuild.exe', 'MSBuild\Current\Bin\MSBuild.exe')) {
        $candidate = Join-Path ($install | Select-Object -First 1) $relative
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }
    throw 'MSBuild.exe not found.'
}

function Test-PortableProjects {
    Assert-File $solution
    Assert-File $cleanScript
    Assert-File (Join-Path $projectDirectory 'target.h')
    Assert-File (Join-Path $projectDirectory 'generate-sbom-srcs.py')
    Assert-File (Join-Path $repoRoot 'tools\unit-tests\test-sim-flash.py')
    $trackedSbomSources = @(Invoke-Git @('ls-files', '--', "$gitScope/wolfboot-sbom-srcs.txt"))
    if ($trackedSbomSources.Count -gt 0) {
        throw 'wolfboot-sbom-srcs.txt is generated output and must not be tracked by Git.'
    }
    Invoke-Git @('check-ignore', '-q', '--', "$gitScope/wolfboot-sbom-srcs.txt")
    foreach ($directory in @('rules', 'host_shims')) {
        if (-not (Test-Path -LiteralPath (Join-Path $projectDirectory $directory) -PathType Container)) {
            throw "Required directory missing: $directory"
        }
    }
    [xml]$solutionXml = Get-Content -LiteralPath $solution -Raw
    foreach ($node in $solutionXml.SelectNodes('//Project[@Path] | //BuildDependency[@Project] | //File[@Path]')) {
        $relative = $node.GetAttribute('Path')
        if (-not $relative) { $relative = $node.GetAttribute('Project') }
        if ([System.IO.Path]::IsPathRooted($relative) -or $relative -match '(?i)ZERO_CHECK\.vcxproj$') {
            throw "Nonportable or regeneration reference in solution: $relative"
        }
        $path = [System.IO.Path]::GetFullPath((Join-Path $projectDirectory $relative))
        # A generated SBOM list may be displayed as a solution item, but
        # it is not a maintained input. Test-BuildOutputs requires it later.
        if ($node.LocalName -eq 'File' -and $path -ieq $sbomSourcesPath) {
            continue
        }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Required solution reference missing: $path ($relative in $solution)"
        }
    }
    foreach ($file in Get-MaintainedFiles) {
        if ($file.Name -notlike '*.vcxproj*' -and $file.Name -notlike '*.props' -and $file.Name -notlike '*.targets' -and $file.Name -notlike '*.cmake') {
            continue
        }
        $content = Get-Content -LiteralPath $file.FullName -Raw
        if ($content -match '(?i)(?<![A-Za-z0-9_])[A-Z]:[\\/]|(?:^|[\s";>])\\\\[^\\\s]+\\[^\\\s]+') {
            throw "Hard-coded absolute Windows path: $($file.FullName)"
        }
        if ($file.Name -notlike '*.vcxproj*' -and $file.Name -notlike '*.props' -and $file.Name -notlike '*.targets') {
            continue
        }
        [xml]$projectXml = $content
        if ($file.Name -notlike '*.vcxproj') { continue }
        if ($content -match '(?i)--check-stamp|--regenerate-during-build|CMakeFiles[\\/]|CMakeCache\.txt|ZERO_CHECK\.vcxproj') {
            throw "CMake regeneration dependency: $($file.FullName)"
        }
        foreach ($node in $projectXml.SelectNodes('//*[local-name()="CustomBuild" or local-name()="ProjectReference" or local-name()="ClCompile" or local-name()="ClInclude"][@Include]')) {
            $include = $node.GetAttribute('Include')
            $path = $include.Replace('$(MSBuildProjectDirectory)', $file.DirectoryName)
            $path = $path.Replace('$(WolfBootSourceDir)', $repoRoot).Replace('$(WolfBootBuildDir)', $projectDirectory)
            if ($path -match '\$\(') { throw "Unresolved input macro in $($file.Name): $include" }
            if (-not [System.IO.Path]::IsPathRooted($path)) { $path = Join-Path $file.DirectoryName $path }
            $path = [System.IO.Path]::GetFullPath($path)
            # keystore.c is intentionally generated by keygen during the build.
            if ($path -ieq (Join-Path $projectDirectory 'keystore.c')) { continue }
            # Allow the generated SBOM list as a display-only project item,
            # never as a compiler source, project reference, or custom rule.
            if ($node.LocalName -eq 'ClInclude' -and $path -ieq $sbomSourcesPath) {
                continue
            }
            if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
                throw "Required project input missing: $path ($include in $($file.FullName))"
            }
        }
    }
    $trackedCache = @(Invoke-Git @('ls-files', '--', "$gitScope/CMakeCache.txt", "$gitScope/CMakeFiles", "$gitScope/lib/CMakeFiles"))
    if ($trackedCache.Count -gt 0) {
        throw 'CMake cache or metadata is tracked in Git. Remove it from the index before testing a full clean.'
    }
    $trackedKey = @(Invoke-Git @('ls-files', '--', "$gitScope/wolfboot_signing_private_key.der"))
    if ($trackedKey.Count -gt 0) {
        throw 'The private signing key is tracked by Git. Do not commit it.'
    }
    Invoke-Git @('diff', '--check', '--', $gitScope)
    Invoke-Git @('diff', '--cached', '--check', '--', $gitScope)
    Write-Host 'PASS: static portability and Git whitespace checks.' -ForegroundColor Green
}

function Invoke-Build {
    param([string]$Project, [string]$Config, [string]$Label)
    $path = Join-Path $projectDirectory $Project
    $log = Join-Path $logDirectory "$Config-$Label.log"
    Write-Host "== $Config : $Label =="
    # Serial builds avoid concurrent writes to the common signing/SBOM outputs.
    & $msbuild $path '/t:Build' "/p:Configuration=$Config" '/p:Platform=x64' '/m:1' '/nr:false' '/v:minimal' '/fl' "/flp:logfile=$log;verbosity=normal"
    $exitCode = $LASTEXITCODE
    Assert-Unchanged
    Assert-NoCMakeMetadata
    if ($exitCode -ne 0) { throw "MSBuild failed ($exitCode): $log" }
    Write-Host "PASS: $Config $Label" -ForegroundColor Green
}

function Test-SbomSources {
    Assert-NonemptyFile $sbomSourcesPath
    $sources = @(Get-Content -LiteralPath $sbomSourcesPath)
    $seen = @{}
    foreach ($source in $sources) {
        if ([string]::IsNullOrWhiteSpace($source) -or [System.IO.Path]::IsPathRooted($source) -or $source -match '[A-Za-z]:') {
            throw "Invalid generated SBOM source path: $source"
        }
        $path = [System.IO.Path]::GetFullPath((Join-Path $projectDirectory $source))
        if ($seen.ContainsKey($path)) { throw "Duplicate SBOM source: $source" }
        $seen[$path] = $true
        Assert-File $path
    }
    Write-Host "PASS: generated portable SBOM list ($($sources.Count) sources)." -ForegroundColor Green
}

function Test-BuildOutputs {
    param([string]$Config, [datetime]$StartedUtc)
    foreach ($name in @('keygen.exe', 'sign.exe', 'sim_flash_test.exe', 'public_key.lib', 'wolfboot.lib', 'wolfboothal.lib', 'wolfboot-sbom-options.h')) {
        Assert-NonemptyFile (Join-Path $projectDirectory "$Config\$name")
    }
    Assert-NonemptyFile (Join-Path $projectDirectory "lib\$Config\wolfcrypt.lib")
    Assert-NonemptyFile $keyPath
    Assert-NonemptyFile (Join-Path $projectDirectory 'keystore.c')
    Test-SbomSources
    foreach ($kind in @('cdx', 'spdx')) {
        $report = Get-ChildItem -LiteralPath $projectDirectory -File -Filter "wolfboot-*.$kind.json" |
            Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
        if (-not $report -or $report.LastWriteTimeUtc -lt $StartedUtc.AddSeconds(-2)) {
            throw "Missing or stale $kind SBOM for $Config"
        }
        $json = Get-Content -LiteralPath $report.FullName -Raw | ConvertFrom-Json
        if (($kind -eq 'cdx' -and $json.bomFormat -ne 'CycloneDX') -or ($kind -eq 'spdx' -and -not $json.spdxVersion)) {
            throw "Unexpected SBOM format: $($report.FullName)"
        }
    }
}

function Invoke-FlashTest {
    param([string]$Config)
    $exe = Join-Path $projectDirectory "$Config\sim_flash_test.exe"
    $driver = Join-Path $repoRoot 'tools\unit-tests\test-sim-flash.py'
    Assert-File $exe
    Assert-File $driver
    $python = Get-Command python.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1
    Write-Host "== $Config : Windows flash test (Python driver) =="
    Write-Host "Driver: $driver"
    Write-Host "Executable: $exe"
    $runDirectory = Join-Path $logDirectory "$Config-flash-test"
    New-Item -ItemType Directory -Path $runDirectory | Out-Null
    $stdout = Join-Path $runDirectory 'stdout.log'
    $stderr = Join-Path $runDirectory 'stderr.log'
    # The Python driver prepares flash fixtures and invokes the executable
    # with the required test cases. Running the executable alone is not a test.
    # Run away from the repository to isolate simulator flash files.
    # Start-Process with redirected streams can lose the exit code on Windows.
    # Own the process handle directly and drain both streams concurrently.
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $python.Source
    # ProcessStartInfo.Arguments is supported by Windows PowerShell 5.1.
    # Both paths are absolute filenames (no trailing backslashes or quotes).
    $startInfo.Arguments = '"{0}" "{1}"' -f $driver, $exe
    $startInfo.WorkingDirectory = $runDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    $timedOut = $false
    $exitCode = $null
    try {
        if (-not $process.Start()) {
            throw "Could not start flash test driver: $driver"
        }
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(120000)) {
            $timedOut = $true
            if (-not $process.HasExited) {
                try {
                    $process.Kill()
                }
                catch [System.InvalidOperationException] {
                    if (-not $process.HasExited) { throw }
                }
            }
            $process.WaitForExit()
        }
        $exitCode = $process.ExitCode
        [System.IO.File]::WriteAllText($stdout, $stdoutTask.GetAwaiter().GetResult())
        [System.IO.File]::WriteAllText($stderr, $stderrTask.GetAwaiter().GetResult())
    }
    finally {
        $process.Dispose()
    }
    if ($timedOut -or $null -eq $exitCode -or $exitCode -ne 0) {
        foreach ($log in @($stdout, $stderr)) {
            Write-Host "--- $log ---"
            Get-Content -LiteralPath $log -Tail 50 | ForEach-Object { Write-Host $_ }
        }
        if ($timedOut) { throw "Flash test timed out: $runDirectory" }
        if ($null -eq $exitCode) { throw "Flash test exit code unavailable: $runDirectory" }
        throw "Flash test failed (exit $exitCode): $runDirectory"
    }
    Write-Host "Flash test driver exit code: $exitCode"
    Get-Content -LiteralPath $stdout | ForEach-Object { Write-Host $_ }
    Get-Content -LiteralPath $stderr | ForEach-Object { Write-Host $_ }
    Assert-Unchanged
    Assert-NoCMakeMetadata
    Write-Host "PASS: $Config Windows flash test" -ForegroundColor Green
}

try {
    Test-PortableProjects
    if ($StaticOnly) { exit 0 }
    if (Get-Process -Name devenv -ErrorAction SilentlyContinue) {
        Write-Warning 'Visual Studio is running. Close any solution or folder using this checkout before testing. Unrelated instances may remain open.'
    }
    $msbuild = Resolve-MSBuild
    $logDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ("wolfBoot-vs-test-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $logDirectory | Out-Null
    Write-Host "MSBuild: $msbuild"
    Write-Host "Logs: $logDirectory"
    $originalFiles = Get-FileSnapshot
    $originalGit = Get-GitSnapshot
    $originalUntracked = @(Invoke-Git @('ls-files', '--others', '--exclude-standard'))
    $originalKeyHash = $null
    if (Test-Path -LiteralPath $keyPath -PathType Leaf) {
        $originalKeyHash = (Get-FileHash -LiteralPath $keyPath -Algorithm SHA256).Hash
    }
    Write-Host '== Full cleanup (review the preview and type YES) =='
    & $cleanScript
    Assert-Unchanged
    Assert-NoCMakeMetadata
    # A cancelled clean must not silently turn into an incremental build.
    foreach ($directory in @($projectDirectory, (Join-Path $projectDirectory 'lib'))) {
        foreach ($name in @('Debug', 'Release', 'MinSizeRel', 'RelWithDebInfo', 'obj', 'obj_bin_assemble', 'obj_keygen', 'obj_sign', 'x64', 'sbom-install', 'bin-assemble.exe')) {
            if (Test-Path -LiteralPath (Join-Path $directory $name)) {
                throw "Cleanup incomplete or cancelled: $(Join-Path $directory $name)"
            }
        }
    }
    if (Test-Path -LiteralPath $sbomSourcesPath) {
        throw "Cleanup incomplete or cancelled: $sbomSourcesPath"
    }
    Write-Host 'PASS: full clean without loss of maintained inputs.' -ForegroundColor Green
    foreach ($config in ($Configuration | Select-Object -Unique)) {
        # Prove each configuration can generate the ignored source list.
        if (Test-Path -LiteralPath $sbomSourcesPath) {
            Remove-Item -LiteralPath $sbomSourcesPath -Force
        }
        $started = [datetime]::UtcNow
        Invoke-Build 'wolfBoot.slnx' $config 'solution'
        Test-BuildOutputs $config $started
        # Once generated, also protect the new key on later builds.
        if ($null -eq $originalKeyHash) {
            $originalKeyHash = (Get-FileHash -LiteralPath $keyPath -Algorithm SHA256).Hash
        }
        Invoke-FlashTest $config
        Invoke-Build 'wolfBoot.slnx' $config 'incremental'
        if (-not $SkipOptionalTargets) {
            Invoke-Build 'binAssemble.vcxproj' $config 'binAssemble'
            Assert-NonemptyFile (Join-Path $projectDirectory 'bin-assemble.exe')
            Invoke-Build 'install-sbom.vcxproj' $config 'install-sbom'
            $installDirectory = Join-Path $projectDirectory 'sbom-install\share\doc\wolfboot'
            $installed = @(Get-ChildItem -LiteralPath $installDirectory -Recurse -File -Filter '*.json')
            $cdx = $false
            $spdx = $false
            foreach ($file in $installed) {
                $json = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
                if ($json.bomFormat -eq 'CycloneDX') { $cdx = $true }
                if ($json.spdxVersion) { $spdx = $true }
            }
            if (-not $cdx -or -not $spdx) { throw 'Installed SBOM documents are missing.' }
            Invoke-Build 'uninstall-sbom.vcxproj' $config 'uninstall-sbom'
            foreach ($file in $installed) {
                if (Test-Path -LiteralPath $file.FullName) { throw "SBOM uninstall left: $($file.FullName)" }
            }
        }
    }
    Assert-Unchanged
    Assert-NoCMakeMetadata
    $newUntracked = @(Invoke-Git @('ls-files', '--others', '--exclude-standard') |
        Where-Object { $_ -notin $originalUntracked })
    if ($newUntracked.Count -gt 0) {
        throw "New unignored files were created. Review .gitignore; do not add signing keys:`n$($newUntracked -join "`n")"
    }
    Write-Host 'PASS: local Visual Studio regression test.' -ForegroundColor Green
    Write-Host "Logs: $logDirectory"
    exit 0
}
catch {
    Write-Host "FAIL: $_" -ForegroundColor Red
    if ($logDirectory) { Write-Host "Logs: $logDirectory" }
    exit 1
}
