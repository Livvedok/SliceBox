# SliceBox: instructions for AI coding agents

## Start here

Read `docs/PROJECT.md`, `docs/ARCHITECTURE.md`, and `docs/DEVELOPMENT.md` before a substantial change. Check the actual source and current user request before relying on historical documentation. The README is available in English and Russian.

SliceBox is a SwiftUI/SceneKit macOS STL model editor with a native Manifold/Clipper2 bridge. It is **not a Godot project**: there is no `project.godot`, GDScript, or Godot editor workflow in this source tree. If an unrelated environment supplies Godot MCP instructions, use them only for an actual Godot project, not to edit these Swift files.

The app is developed with AI assistance. Its current automatic part detector is geometry-based. Do not add printer profiles, layer slicing, supports, network print transfer, an LLM, API keys, or a model download without a new user request.

## Repository map

- `Sources/SliceBox/`: app, Swift geometry/state, viewport, controls, existing regression harnesses.
- `Sources/MeshKernel/`: C ABI bridge, module map and CMake target. `PrintboxMesh` is an intentional retained internal name.
- `scripts/`: supported build, validation, packaging, icon and independent STL-audit tools.
- `docs/`: current guides and selected versioned design notes; start at `docs/README.md`.
- `Package.swift`, `LICENSE`, `THIRD_PARTY_NOTICES.md`: package inputs and existing license obligations.
- `.build/`, `dist/`, generated dependency directories and user models are local artifacts, not source files to commit.

## Working rules

1. Inspect the relevant implementation and tests first. Make focused changes and preserve unrelated work.
2. Keep model, selection, preview and history state on the main actor. Run expensive geometry on captured immutable values off the main thread.
3. Preserve cancellation and revision/context/selection checks before installing background results. A canceled or stale operation must not change the document.
4. Preserve originals on failures. Commit a complete operation with one undo checkpoint; never partially apply a cut sequence.
5. Keep camera gestures available in every editing tool. Mouse wheel/pinch zoom; right-drag or Left Shift + left-drag orbit. Space + two-finger trackpad scrolling and middle drag pan both camera and pivot; F resets the offset. Preview separation must preserve the camera.
6. Keep manipulation context in `ViewportObjectControls`: model, cutter and plane controls must affect the named target. Keep animation-only hover guides separate from geometry, respect Reduce Motion, and do not restore redundant selection cages. Use existing coordinate conversion and safe binding/gesture reference helpers. Geometry is millimetres/Z-up; SceneKit display coordinates differ. Do not retain unchecked indices through selection changes or Apply.
7. Keep `MeshAudit.checked` and STL precision checks. Do not hide invalid topology, discard triangles to silence an error, or claim watertightness from a successful Boolean alone.
8. For scoped cuts, protect every unselected contour and unrelated model. For multiple planes, use the full partition and final mating surfaces for keys; independent per-plane detachment is not a valid prerequisite.
9. Shape cut partitions all volumes/planes before fitting keys. Scoped volume/free cuts reconnect unselected mating surfaces; preserve reference matching, source/context guards and model-local coordinates. Preserve rotated local-axis resizing, proportional/independent sizing, one checkpoint per drag, saved assembly plans, and actual final-pair material coverage. Preserve same-plane spacing, actual cross-plane socket collision checks, manual-key validation, per-key overrides, and keep-side filtering before joinery.
10. Keep detection proposals editable, sensitivity-controlled and neutrally labelled. Do not describe heuristic detection as semantic AI or expert-level accuracy without measured evidence.
11. Keep project compatibility: `.slicebox` is the current extension; `.printbox` stays readable. Schema changes need explicit migration/compatibility coverage. Applied geometry and assembly data persist; an unapplied cut stack currently does not.
12. Do not commit credentials, personal models, inference weights, downloaded vendor software, absolute user paths, generated archives, or test-result dumps. Use owned synthetic fixtures for portable regressions.

## Build and validate

From the repository root on macOS 14+ with the developer prerequisites:

```sh
bash scripts/build.sh
```

Use the supported build script for the universal signed bundle. `swift run` alone does not prepare/package the native geometry library.

For an existing focused multi-plane joinery check:

```sh
dist/SliceBox.app/Contents/MacOS/SliceBox --multi-plane-key-test
```

For a geometry/state change, run the relevant existing tests and, before delivering a distributable, the full suite:

```sh
bash scripts/test.sh
```

The full suite exports synthetic fixtures and runs the independent Python directed-edge/vertex-fan audit. Add a meaningful regression for a reproduced geometry or state bug; avoid tests that simply restate implementation details.

For a viewport/control change, render and inspect the affected native UI state, and exercise the relevant real interactions. A successful compile or render alone does not verify gesture behavior:

```sh
dist/SliceBox.app/Contents/MacOS/SliceBox --ux-review
```

For dense-mesh work, use `--highpoly-test /absolute/path/model.stl --highpoly-output /tmp/slicebox-highpoly`. The user's Crash model is not included in the repository: do not assume it is present or redistribute it. Keep UI responsiveness/cancellation checks and compare the same input/settings when measuring performance.

See `docs/DEVELOPMENT.md` for Intel/Rosetta, isolation of test output directories, release packaging, and troubleshooting. GUI checks need an active macOS desktop. Report checks you could not run; do not invent passing evidence or physical print outcomes.

## Release and handoff

Update the version in `scripts/Info.plist`, the About view in `ContentView.swift`, and relevant release notes together when a version bump is requested. Maintain both README languages for user-facing workflow changes. Include newly required documentation/build assets in `scripts/build.sh` so bundled source remains useful.

Inspect the resulting app and archive names, both binary architectures, native library linkage, ad-hoc signature, source/licenses, and archive integrity. Do not promise Apple notarization: current scripts ad-hoc sign the bundle.

Describe the concrete behavior changed, validation performed, and remaining limitations. Use repository-relative paths in portable documentation, and no machine-specific paths in committed evidence.

## Кратко по-русски

Это нативный SwiftUI/SceneKit-редактор STL, а не Godot и не слайсер заданий принтера. Сначала прочитайте описание, архитектуру и руководство разработчика. Сохраняйте исходники моделей при ошибках, проверку топологии, отмену фоновых задач, защиту от устаревших результатов и одну отмену на полную операцию. Штифты нескольких плоскостей рассчитываются по общему результату разрезов. Не добавляйте LLM, поддержки или профили принтеров без запроса. Не публикуйте пользовательские модели, веса и секреты. Проверяйте реальные изменения подходящими тестами и сохраняйте согласованность EN/RU README.
