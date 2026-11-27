#!/bin/sh
# Build dist/kbench.sh = POSIX launcher + embedded bash main program.
set -eu
cd "$(dirname "$0")"
mkdir -p dist
if grep -qx '__KBENCH_MAIN__' src/main.bash; then
    echo "src/main.bash must not contain the line __KBENCH_MAIN__" >&2; exit 1
fi
awk 'FNR==NR { main = main $0 "\n"; next }
     $0 == "@@MAIN@@" { printf "%s", main; next }
     { print }' src/main.bash src/launcher.sh > dist/kbench.sh
chmod +x dist/kbench.sh
mkdir -p docs && cp dist/kbench.sh docs/kbench.sh
echo "built dist/kbench.sh ($(wc -l < dist/kbench.sh) lines)"
