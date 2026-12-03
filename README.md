# SliceBox

[English](README.md) · [Русский](README.ru.md)

**An AI-generated macOS app for easy model slicing for 3D prints.**

SliceBox helps you turn an STL model into smaller, keyed parts for printing and assembly. Import a model, plan cuts, adjust the joints, inspect the separated pieces, and export individual STLs. The app is developed with AI assistance and runs locally on your Mac.

Here, “slicing” means cutting a model into printable parts. SliceBox does not generate printer layers, exposure settings, supports, or printer job files. Its current automatic part detection uses geometry heuristics; it does not require an LLM, LM Studio, API key, or cloud service.

![SliceBox model editor](docs/images/slicebox-editor.png)

## Download the app

[**Download SliceBox 0.13.0 for macOS**](https://github.com/Livvedok/SliceBox/releases/download/v0.13.0/SliceBox-0.13.0-macOS-universal.zip) · [Release notes and SHA-256 checksum](https://github.com/Livvedok/SliceBox/releases/latest)

Unzip the archive, move `SliceBox.app` to Applications, and open it. One download supports Apple Silicon and Intel on macOS 14+. No compilation or extra runtime setup is needed. This build is ad-hoc signed, not Apple-notarized; macOS may require explicit approval in Privacy & Security before its first launch.

## Requirements

- macOS 14 or later, Apple Silicon or Intel.
- For development: Xcode or Command Line Tools with a macOS 14+ SDK and Swift 5.9+, Python 3, Git, and internet access for the initial native dependency download.
- The built app needs no developer tools or additional runtime setup.

## Build and launch

```sh
git clone https://github.com/Livvedok/SliceBox.git
cd SliceBox
bash scripts/build.sh
open dist/SliceBox.app
```

The build script prepares pinned Manifold/Clipper2 dependencies and compiles both architectures. It produces an ad-hoc signed `dist/SliceBox.app`. Build outputs and downloaded dependencies stay out of version control. See [development instructions](docs/DEVELOPMENT.md) for details and troubleshooting.

## Learn the interface

Shape and free cuts highlight their actual cut surfaces. Use **Choose areas** to cut one or several numbered areas and keep other connections intact. Shape/plane plans have **Clear all** controls.

Follow **Add model → Cut & edit → Export**. Choose **Change tool** to open graphical tool cards; hover a card or the current tool title for an animated before/after example. The **?** button opens the explanation on click. Reduced-motion accessibility settings use a still illustration.

Select a model, cutter or plane in the scene. The floating viewport toolbar names the selected object and provides **Move**, **Rotate**, and **Resize** where applicable. Use its object menu to switch targets and its sliders icon for exact values. Models resize proportionally; solid cutters also support stretching individual axes. Selection boxes and redundant mesh cages are hidden; functional cut surfaces and resize grips remain visible.

## First cut

1. Choose **Add model** and select a binary or ASCII STL.
2. Select the model, open **Plane cut**, and position the plane using the handles or numeric controls.
3. Choose **Whole model**, or **One area** and pick a closed highlighted contour to restrict the cut.
4. Optionally add more planes, setting each plane's position and area. For keys, finish all areas first, enable key pins, then **Refresh keys** for each plane.
5. Choose **Preview**. Inspect **Together**, **Compare**, or **Apart**; separation changes only the display positions.
6. Choose **Apply** to commit one undoable edit, then **Export STLs** to save the results.

Save work as `.slicebox` projects. Older `.printbox` projects remain readable. Apply a plane-cut plan before closing the app: an unapplied plane stack is session state, rather than saved project geometry.

## Controls

| Action | Mouse / trackpad |
| --- | --- |
| Zoom | Mouse wheel or trackpad pinch |
| Orbit | Right-drag or Left Shift + left-drag; Shift + two-finger scroll |
| Pan / move orbit pivot | Middle-mouse drag, or hold Space and scroll with two fingers on the trackpad |
| Frame selection | **F** or the focus button |
| Select several models | Command-click |
| Move / rotate a selected model or plane | Axis handles or numeric fields |

Camera controls remain available while editing. Orbit starts at the selected geometry; panning moves the camera and orbit pivot together. A yellow marker shows the moved pivot. Press F to reset it to the selection. Changing preview separation preserves the viewing direction.

## Features

- **Shape cut:** boxes/cubes, spheres/ellipsoids, cylinders, and planes in one cut plan. Move/rotate cutters, resize with colored face and white corner handles, and link or independently edit X/Y/Z dimensions. Keys use the final mating pieces, including overlapping cuts.
- Single and multi-plane cuts with separate contour scopes and one Apply/Undo operation.
- Key pins and sockets with round, square, hexagonal, tapered, frustum, and trapezoid profiles; editable size, clearance, orientation, and per-key overrides.
- Keys fitted against the complete multi-plane result, with cross-plane socket collision checks.
- Assembly proposals from fitted boxes and narrow geometric connections; adjustable sensitivity and editable seams, shaped cutters, and surface painting.
- Repair tools for open boundaries, winding, seams, non-manifold areas, and resolution-controlled solid rebuilding.
- Hollow, drill, free cut, Boolean, part by color, split, copy, mirror, label, combine, align, and fill cavity tools.
- Separate STL export for models or preview results, with topology validation and overwrite protection.

Detection proposals need review. Topology checks do not establish every possible self-intersection, mechanical fit, or physical print outcome. Test joint clearance on your printer/material before a large assembly.

## Develop and verify

```sh
bash scripts/test.sh
```

This builds the universal app, runs the native geometry and interaction regressions, and independently audits exported STL topology. For a focused existing test:

```sh
dist/SliceBox.app/Contents/MacOS/SliceBox --multi-plane-key-test
```

For native interface captures:

```sh
dist/SliceBox.app/Contents/MacOS/SliceBox --ux-review
```

GUI checks need a logged-in macOS desktop. See [development and validation](docs/DEVELOPMENT.md) for Intel, high-poly, and packaging commands.

## Documentation

- [Project description, scope, and principles](docs/PROJECT.md) — English and Russian.
- [User guide](docs/USER_GUIDE.md) — English and Russian.
- [Architecture](docs/ARCHITECTURE.md).
- [Development, tests, and releases](docs/DEVELOPMENT.md).
- [Contribution guide](CONTRIBUTING.md).
- [AI agent instructions](AGENTS.md) — start here when co-developing with an agent.
- [Documentation index](docs/README.md) and [changelog](CHANGELOG.md).

## License

The existing application source is **AGPL-3.0-or-later**; see [LICENSE](LICENSE). Manifold uses Apache-2.0 and Clipper2 uses Boost-1.0; see [third-party notices](THIRD_PARTY_NOTICES.md). The native bridge retains the internal name `PrintboxMesh` for compatibility with the build inputs; the application is SliceBox.
