#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -x tools/mesh-build-env/bin/cmake ]; then
  python3 -m venv tools/mesh-build-env
  tools/mesh-build-env/bin/pip install cmake==4.5.1
fi
archive=tools/manifold-v3.5.5.tar.gz
if [ ! -f "$archive" ]; then
  curl -L --fail --retry 2 https://github.com/elalish/manifold/archive/refs/tags/v3.5.5.tar.gz -o "$archive.partial"
  mv "$archive.partial" "$archive"
fi
echo "e4542acaa8852e7151928a78f908711bf30f4da5132c0f735f1ba739997e19d1  $archive" | shasum -a 256 -c -
if [ ! -f tools/manifold-src/CMakeLists.txt ]; then
  mkdir -p tools/manifold-src
  tar -xzf "$archive" -C tools/manifold-src --strip-components=1
fi
for architecture in arm64 x86_64; do
  tools/mesh-build-env/bin/cmake -S Sources/MeshKernel -B ".build/meshkernel-$architecture" \
    -DMANIFOLD_SOURCE="$PWD/tools/manifold-src" -DCMAKE_OSX_ARCHITECTURES="$architecture" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_BUILD_TYPE=Release
  tools/mesh-build-env/bin/cmake --build ".build/meshkernel-$architecture" -j 8
done
