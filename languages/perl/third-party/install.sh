#!/bin/sh
# Installs the pinned CPAN distributions (dists.txt) into build/perl5 for the Perl third-party
# variants. Run from the repo root on Linux/macOS. Uses build/cpanm (App::cpanminus 1.7048, the
# fatpacked script from its CPAN tarball), so no system cpanm is needed or touched.
# Windows (Strawberry Perl): cpanm -L build/perl5 --notest <the same list>
set -e
cd "$(dirname "$0")/../../.."
if [ ! -f build/cpanm ]; then
  mkdir -p build/cpanm-dl
  curl -sSfL -o build/cpanm-dl/App-cpanminus-1.7048.tar.gz https://cpan.metacpan.org/authors/id/M/MI/MIYAGAWA/App-cpanminus-1.7048.tar.gz
  tar -xzf build/cpanm-dl/App-cpanminus-1.7048.tar.gz -C build/cpanm-dl
  cp build/cpanm-dl/App-cpanminus-1.7048/bin/cpanm build/cpanm
fi
perl build/cpanm -L build/perl5 --notest $(grep -v '^#' languages/perl/third-party/dists.txt)
