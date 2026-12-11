#!/usr/bin/env sh
# Installs the compilers and interpreters used by the benchmarks on macOS (Homebrew) or
# Debian/Ubuntu Linux (apt + official installers).
#
# By default this only PRINTS the commands. Pass --install to run them:
#   sh scripts/install-toolchains.sh             # show what would be installed
#   sh scripts/install-toolchains.sh --install   # install everything
#
# Everything is optional: the harness skips any language whose toolchain is missing.
# Afterwards open a new shell and run  ./run.sh doctor
set -eu

INSTALL=0
[ "${1:-}" = "--install" ] && INSTALL=1

run() {
    echo "  $*"
    if [ "$INSTALL" -eq 1 ]; then sh -c "$*" || echo "  ^ failed (continuing)" >&2; fi
}

[ "$INSTALL" -eq 1 ] || echo "Dry run - these commands would be executed (re-run with --install):"

case "$(uname -s)" in
Darwin)
    command -v brew >/dev/null 2>&1 || { echo "Install Homebrew first: https://brew.sh" >&2; exit 1; }
    echo "# Xcode command line tools: clang (C, C++, Objective-C) and swiftc"
    run "xcode-select --install || true"
    echo "# Harness + C# + VB"
    run "brew install --cask dotnet-sdk"
    echo "# gcc/gfortran, Go, Rust, JVM, JS runtimes, scripting languages"
    run "brew install gcc go rustup openjdk kotlin node deno oven-sh/bun/bun python python-tk php perl lua r sbcl ghcup"
    run "rustup-init -y --no-modify-path || rustup default stable"
    run "ghcup install ghc recommended"
    echo "# Note: the x86-64 assembly implementation targets Windows (win64) and Linux (elf64) only."
    ;;
Linux)
    command -v apt-get >/dev/null 2>&1 || {
        echo "This script knows apt (Debian/Ubuntu). On other distributions install the equivalents of:" >&2
        echo "  gcc g++ gfortran clang nasm golang openjdk-25 nodejs python3 php-cli perl lua5.4 r-base sbcl ghc" >&2
        exit 1
    }
    echo "# Compilers and interpreters from the distribution"
    run "sudo apt-get update"
    run "sudo apt-get install -y build-essential gfortran clang nasm python3 python3-tk php-cli perl r-base-core tk sbcl ghc lua5.4 gnustep-devel libx11-dev openjdk-25-jdk"
    echo "# GUI tasks: python3-tk (tkinter), libx11-dev (Xlib for C/C++/Rust/...), the full (not -headless) JDK for Swing"
    echo "# Newer versions than most distributions ship, from the official installers"
    echo "# R from CRAN's apt repository: Ubuntu 24.04's r-base is 4.3, too old for backup-sync (needs 4.5) and chat-server (4.4)"
    run "curl -fsSL https://cloud.r-project.org/bin/linux/ubuntu/marutter_pubkey.asc | sudo tee /etc/apt/trusted.gpg.d/cran_ubuntu_key.asc >/dev/null"
    run "echo \"deb https://cloud.r-project.org/bin/linux/ubuntu \$(lsb_release -cs)-cran40/\" | sudo tee /etc/apt/sources.list.d/cran-r.list >/dev/null"
    run "sudo apt-get update && sudo apt-get install -y --no-install-recommends r-base r-base-dev"
    run "curl -fsSL https://dot.net/v1/dotnet-install.sh | bash -s -- --channel 11.0"
    run "curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y"
    run "curl -s https://get.sdkman.io | bash && . \"\$HOME/.sdkman/bin/sdkman-init.sh\" && sdk install kotlin"
    run "curl -fsSL https://deno.land/install.sh | sh"
    run "curl -fsSL https://bun.sh/install | bash"
    echo "# Install by hand (no stable one-line installer):"
    echo "#   Go:      https://go.dev/dl/ (apt's golang is usually several versions behind)"
    echo "#   Node.js: https://nodejs.org or nvm"
    echo "#   Swift:   https://www.swift.org/install/linux/ (swiftly)"
    ;;
*)
    echo "Unsupported OS: $(uname -s). On Windows use scripts/install-toolchains.ps1" >&2
    exit 1
    ;;
esac

[ "$INSTALL" -eq 1 ] && echo "Done. Open a new shell and run ./run.sh doctor"
exit 0
