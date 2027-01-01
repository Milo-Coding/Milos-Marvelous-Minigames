#!/bin/zsh
# Tests the pure-Swift engines on macOS, without a simulator.
# Usage: tools/test_engines.sh [filter…]   (several filters run side by side)
# Takes in Core, the engines and the *Game classes; views stay out, and so
# does Ant Art's dealing, which draws emoji with UIKit, along with its tests.
set -e -o pipefail
root=${0:A:h:h}
pkg=${TMPDIR:-/tmp}/milo-engine-tests
src=$pkg/Sources/MiloMinigames tests=$pkg/Tests/T
mkdir -p $src $tests
cat > $pkg/Package.swift.new <<'P'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "MiloMinigames", platforms: [.macOS(.v15)], targets: [
    .target(name: "MiloMinigames", resources: [.copy("WordGuessAnswers.txt"), .copy("WordGuessAllowed.txt")]),
    .testTarget(name: "T", dependencies: ["MiloMinigames"]),
])
P
# Only changed files are copied, so rebuilds stay quick.
cmp -s $pkg/Package.swift.new $pkg/Package.swift || cp $pkg/Package.swift.new $pkg/Package.swift
rm $pkg/Package.swift.new
files=($root/MiloMinigames/Core/*.swift $root/MiloMinigames/Games/*/*(Engine|AI|Game|GameFX).swift)
files=(${files:#*/(AntArtGame|WordGuessEngine).swift})
for f in $src/*.swift(N); do [[ ${f:t} == WordGuessEngine.swift ]] || (( ${files[(I)*/${f:t}]} )) || rm $f; done
for f in $tests/*.swift(N); do [[ -e $root/MiloMinigamesTests/${f:t} && ${f:t} != AntArtTests.swift ]] || rm $f; done
rsync -t $files $root/MiloMinigames/Games/WordGuess/*.txt $src/
# A package keeps its resources in Bundle.module, not the main bundle.
sed 's/Bundle\.main/Bundle.module/' $root/MiloMinigames/Games/WordGuess/WordGuessEngine.swift > $pkg/words.swift
cmp -s $pkg/words.swift $src/WordGuessEngine.swift || cp $pkg/words.swift $src/WordGuessEngine.swift
testfiles=($root/MiloMinigamesTests/*.swift)
rsync -t ${testfiles:#*/AntArtTests.swift} $tests/
cd $pkg
# Debug, for the test-only hooks, but optimized: some tests play whole games.
opts=(-Xswiftc -O)
# A failed build must stop here, or the last good build's tests would run.
swift build $opts --build-tests > build.log 2>&1 || { grep -A4 'error:' build.log | grep -v 'Command line' | cut -c1-200 | head -40; echo "Build failed"; exit 1; }
(( $# )) || set -- .
pids=()
for filter in "$@"; do swift test $opts --skip-build --filter "$filter" 2>&1 | grep -E '✘|failed|Test run|error:' & pids+=($!); done
fail=0
for p in $pids; do wait $p || fail=1; done
exit $fail
