#!/usr/bin/env sh
# Runs the language benchmarks on macOS or Linux.
#
# With no arguments: runs the full benchmark for every language whose toolchain is installed,
# then regenerates docs/index.html and docs/RESULTS.md. Any arguments go straight to the harness:
#
#   ./run.sh                        # full run + report
#   ./run.sh doctor                 # which toolchains are installed?
#   ./run.sh check                  # quick correctness pass on small inputs
#   ./run.sh run --lang c,rust      # only some languages
#   ./run.sh run --task primes --runs 10
#   ./run.sh report                 # rebuild the web page from saved results
#   ./run.sh help
#
# Requires the .NET 11 SDK (https://dotnet.microsoft.com/download). The harness itself is a
# C# file-based app in tools/bench/bench.cs; nothing else needs installing for it.
set -eu
cd "$(dirname "$0")"

if ! command -v dotnet >/dev/null 2>&1; then
    echo "The .NET SDK was not found. Install the .NET 11 SDK:" >&2
    echo "  macOS:  brew install --cask dotnet-sdk" >&2
    echo "  Linux:  https://learn.microsoft.com/dotnet/core/install/linux (or the dotnet-install.sh script)" >&2
    exit 1
fi
if ! dotnet --list-sdks 2>/dev/null | awk -F. '$1 >= 11 { found = 1 } END { exit !found }'; then
    echo "The harness needs the .NET 11 SDK or newer. Installed SDKs:" >&2
    dotnet --list-sdks >&2 || true
    exit 1
fi

if [ "$#" -eq 0 ]; then set -- run; fi
exec dotnet tools/bench/bench.cs -- "$@"
