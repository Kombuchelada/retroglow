#!/bin/bash
# Builds Retroglow's Linux window and runs its tests, in a container that has Qt's
# development files (the `qt` stage of packaging/linux/Dockerfile, which the packages are built in too), so the machine needs only Docker.
#
#   ./scripts/linux-window.sh [build-dir]   (default: build/linux)
#
# The window is left at <build-dir>/retroglow. To try it, put the engine beside it:
#
#   (cd engine && cargo build --release) && cp engine/target/release/retroglow-engine build/linux/
#   build/linux/retroglow
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
build="${1:-build/linux}"

docker buildx build --quiet --load --target qt --tag retroglow-qt-build --file "$root/packaging/linux/Dockerfile" "$root" > /dev/null
# As the person running this, so what is built isn't root's. HOME is somewhere Qt may write.
docker run --rm --user "$(id -u):$(id -g)" --env HOME=/tmp --volume "$root:/src" --workdir /src retroglow-qt-build sh -ec "
  cmake -S linux -B '$build' -G Ninja
  cmake --build '$build'
  ctest --test-dir '$build' --output-on-failure
"
