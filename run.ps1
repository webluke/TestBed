<#
.SYNOPSIS
  Runs the language benchmarks on Windows (or with PowerShell 7 on macOS/Linux).

.DESCRIPTION
  With no arguments: runs the full benchmark for every language whose toolchain is installed,
  then regenerates docs/index.html and docs/RESULTS.md.
  Any arguments are passed straight to the harness, for example:

    ./run.ps1                       # full run + report
    ./run.ps1 doctor                # which toolchains are installed?
    ./run.ps1 check                 # quick correctness pass on small inputs
    ./run.ps1 run --lang c,rust     # only some languages
    ./run.ps1 run --task primes --runs 10
    ./run.ps1 report                # rebuild the web page from saved results
    ./run.ps1 help

  Requires the .NET 11 SDK (https://dotnet.microsoft.com/download). The harness itself is a
  C# file-based app in tools/bench/bench.cs; nothing else needs installing for it.
#>
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

$dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
if (-not $dotnet) {
    Write-Host 'The .NET SDK was not found. Install the .NET 11 SDK from https://dotnet.microsoft.com/download' -ForegroundColor Red
    Write-Host '  winget install Microsoft.DotNet.SDK.11' -ForegroundColor Yellow
    exit 1
}
$sdks = & dotnet --list-sdks 2>$null
if (-not ($sdks | Where-Object { $_ -match '^(\d+)\.' -and [int]$Matches[1] -ge 11 })) {
    Write-Host "The harness needs the .NET 11 SDK or newer. Installed SDKs:" -ForegroundColor Red
    $sdks | ForEach-Object { Write-Host "  $_" }
    Write-Host '  winget install Microsoft.DotNet.SDK.11' -ForegroundColor Yellow
    exit 1
}

$cmd = @(if ($args.Count -gt 0) { $args } else { 'run' })
& dotnet tools/bench/bench.cs -- @cmd
exit $LASTEXITCODE
