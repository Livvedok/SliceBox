#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/prepare-mesh-kernel.sh
mkdir -p .build/module-cache dist
build_stage=$(mktemp -d /private/tmp/slicebox-build.XXXXXX)
trap 'rm -rf "$build_stage"' EXIT
app="$build_stage/SliceBox.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Source" "$app/Contents/Frameworks"
for architecture in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -O -parse-as-library -module-cache-path .build/module-cache \
    -target "$architecture-apple-macosx14.0" Sources/SliceBox/*.swift \
    -o "$build_stage/SliceBox-$architecture" -D SLICEBOX_MODEL_EDITING \
    -import-objc-header Sources/MeshKernel/PrintboxMesh.h \
    -L ".build/meshkernel-$architecture" -lPrintboxMesh \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -framework SwiftUI -framework SceneKit -framework AppKit -framework UniformTypeIdentifiers
done
lipo -create "$build_stage/SliceBox-arm64" "$build_stage/SliceBox-x86_64" -output "$app/Contents/MacOS/SliceBox"
lipo -create .build/meshkernel-arm64/libPrintboxMesh.dylib .build/meshkernel-x86_64/libPrintboxMesh.dylib -output "$app/Contents/Frameworks/libPrintboxMesh.dylib"
mkdir -p "$app/Contents/Resources/Licenses"
cp tools/manifold-src/LICENSE "$app/Contents/Resources/Licenses/Manifold-Apache-2.0.txt"
cp .build/meshkernel-arm64/_deps/clipper2-src/LICENSE "$app/Contents/Resources/Licenses/Clipper2-Boost-1.0.txt"
cp scripts/Info.plist "$app/Contents/Info.plist"
cp -R Sources scripts assets Package.swift README.md README.ru.md AGENTS.md CONTRIBUTING.md CHANGELOG.md LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/Source/"
mkdir -p "$app/Contents/Resources/Source/docs"
cp docs/README.md docs/PROJECT.md docs/USER_GUIDE.md docs/ARCHITECTURE.md docs/DEVELOPMENT.md docs/model-editor-0.7.md docs/mesh-repair-0.7.1.md docs/assembly-0.8.md docs/box-detection-0.9.md "$app/Contents/Resources/Source/docs/"
cp -R docs/images "$app/Contents/Resources/Source/docs/"
if [ -f assets/SliceBox.icns ]; then cp assets/SliceBox.icns "$app/Contents/Resources/SliceBox.icns"; fi
xattr -cr "$app"
codesign --force --sign - "$app/Contents/Frameworks/libPrintboxMesh.dylib"
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
if [ -d dist/SliceBox.app ]; then rm -rf dist/SliceBox.app; fi
ditto --norsrc "$app" dist/SliceBox.app
echo "Built: $(pwd)/dist/SliceBox.app"
