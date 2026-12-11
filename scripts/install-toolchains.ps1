<#
.SYNOPSIS
  Installs the compilers and interpreters used by the benchmarks on Windows.

.DESCRIPTION
  By default this only PRINTS what it would install. Pass -Install to actually install.
  Uses winget (built into Windows 11) and scoop (https://scoop.sh, installed per-user, no admin).
  Pick a subset with -Only, e.g.  ./scripts/install-toolchains.ps1 -Only go,rust -Install

  Everything here is optional: the harness skips any language whose toolchain is missing.
  After installing, open a new terminal (PATH changes) and run  ./run.ps1 doctor
  Tools that are not on PATH can be pointed to in config/local.json (see config/local.example.json).
#>
param(
    [switch]$Install,
    [string[]]$Only
)
$ErrorActionPreference = 'Stop'

# id -> list of commands. winget ids are exact; scoop apps come from the main/extras buckets.
$steps = [ordered]@{
    dotnet  = @('winget install -e --id Microsoft.DotNet.SDK.11')             # harness + C# + VB
    winui   = @('winget install -e --id Microsoft.WindowsAppRuntime.2.4')     # runtime for the C# winui3 variant
    msvc    = @('winget install -e --id Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.VC.ATLMFC --includeRecommended"')   # + MFC for the C++ mfc variant
    scoop   = @('if (-not (Get-Command scoop -ErrorAction SilentlyContinue)) { Invoke-RestMethod get.scoop.sh | Invoke-Expression }',
                'scoop bucket add extras')
    gcc     = @('scoop install mingw-winlibs')                                 # gcc, g++, gfortran (C, C++, Fortran, ObjC front end)
    nasm    = @('scoop install nasm')                                          # assembly
    go      = @('scoop install go')
    rust    = @('winget install -e --id Rustlang.Rustup')
    java    = @('winget install -e --id Microsoft.OpenJDK.25')
    kotlin  = @('scoop install kotlin')
    node    = @('winget install -e --id OpenJS.NodeJS')                        # JavaScript + TypeScript (type stripping)
    deno    = @('winget install -e --id DenoLand.Deno')
    bun     = @('scoop install bun')
    python  = @('winget install -e --id Python.Python.3.14')
    php     = @('scoop install php')
    perl    = @('winget install -e --id StrawberryPerl.StrawberryPerl')        # or use the perl bundled with Git for Windows
    lua     = @('scoop install lua')
    r       = @('scoop install r')
    lisp    = @('scoop install sbcl')
    haskell = @('Set-ExecutionPolicy Bypass -Scope Process -Force; [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072; & ([ScriptBlock]::Create((Invoke-WebRequest https://www.haskell.org/ghcup/sh/bootstrap-haskell.ps1 -UseBasicParsing))) -InBash')
    swift   = @('winget install -e --id Swift.Toolchain')                     # also needs the msvc step
}

$selected = if ($Only) { $Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLower() } } else { $steps.Keys }
$unknown = $selected | Where-Object { -not $steps.Contains($_) }
if ($unknown) { throw "Unknown id(s): $($unknown -join ', '). Known: $($steps.Keys -join ', ')" }
$needsScoop = $selected | Where-Object { $steps[$_] -match '^scoop ' }
if ($needsScoop -and 'scoop' -notin $selected) { $selected = @('scoop') + $selected }

if (-not $Install) {
    Write-Host 'Dry run - these commands would be executed (re-run with -Install to install):' -ForegroundColor Yellow
}
foreach ($id in $steps.Keys) {
    if ($id -notin $selected) { continue }
    foreach ($cmd in $steps[$id]) {
        Write-Host ("[{0,-8}] {1}" -f $id, $cmd)
        if ($Install) {
            try { Invoke-Expression $cmd }
            catch { Write-Host "  failed: $($_.Exception.Message)" -ForegroundColor Red }
        }
    }
}
if ($Install) { Write-Host "`nDone. Open a new terminal and run ./run.ps1 doctor" -ForegroundColor Green }
