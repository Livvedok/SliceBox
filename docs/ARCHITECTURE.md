# Architecture

Read [PROJECT.md](PROJECT.md) for current scope and [DEVELOPMENT.md](DEVELOPMENT.md) for commands. Paths below are relative to the repository root.

## Runtime and entry points

SliceBox is a native macOS application, not a Godot, Electron, or web project. `Sources/SliceBox/SliceBoxApp.swift` owns the SwiftUI app lifecycle and diagnostic command-line entry points. `ContentView.swift` builds the workspace and About/error UI. `Package.swift` describes the Swift executable and native system-library target; the supported distributable is built by `scripts/build.sh`.

`Sources/MeshKernel/PrintboxMesh.{h,cpp}` exposes the Manifold native geometry implementation through a C ABI. `ModelEditing.swift` wraps it in `NativeSolid`. The retained `PrintboxMesh` library/module name is internal; changing it requires coordinated CMake, module map, package, linker, and bundle changes. Similarly, `app.printbox.editor` remains the bundle identifier to retain application identity through the rename.

## Main subsystems

| Area | Main files in `Sources/SliceBox/` | Responsibility |
| --- | --- | --- |
| Documents | `ModelDocument.swift`, `AppState.swift` | Models, project schema, selection, import/save, history |
| Edit execution | `EditingState.swift`, `ModelEditing.swift` | Capture requests, run geometry, validate current context, preview/commit |
| Viewport | `Viewport.swift`, `ViewportInteraction.swift`, `ViewportEditingUX.swift` | Scene display, camera, picking, gestures and guides |
| Beginner UI and help | `ViewportObjectControls.swift`, `ModelResizeViewport.swift`, `OperationGuidance.swift`, `OperationIllustration.swift` | Contextual model/cutter/plane controls, uniform model grips, per-operation animated hover guidance |
| Controls | `ModelEditingInspector.swift`, `ModelTransformControls.swift`, `EditingUX.swift` | Tool settings, bindings and editing UX |
| Mesh primitives and queries | `Geometry.swift`, `MeshAudit.swift` | Triangles, transforms, bounds, BVH, STL and topology audits |
| Local plane cuts | `PlaneSection.swift`, `LocalPlaneCut.swift`, `CutContourState.swift`, `CutContourViewport.swift` | Closed contour extraction, scope matching, protected areas and highlights |
| Shaped cut plans | `ShapeCutEngine.swift`, `ShapeCutControls.swift`, `CutterResizeViewport.swift` | Full mixed volume/plane partition, final-pair keys, linked/local-axis resize handles |
| Plane sequences | `MultiPlaneCut.swift`, `MultiPlanePartition.swift`, `MultiPlaneJoinery.swift` | Plane stack, simultaneous partitioning and final-piece key placement |
| Joinery | `KeyPlacement.swift`, `PlaneGizmo.swift` | Profiles, footprint samples, candidate search and handles |
| Preview/export | `PreviewSeparation.swift`, `STLExport.swift` | Display-only separation, validated atomic batch export |
| Repair | `MeshRepair*.swift` | Analysis, bounded topology fixes and solid rebuilding |
| Assembly | `Assembly*.swift` | Detection proposals, fitted boxes, seam refinement, shape/paint cuts and joinery |
| Display caches | `ModelDisplayCache.swift` | Cached presentation of model geometry |

## Beginner interface and guidance

`ViewportObjectTarget` derives the active model/plane/cutter selection. `selectViewportObject` and `selectViewportMode` route Move/Rotate/Resize to that object; do not assume every Move button targets the source model. Model resize is a positive uniform transform around the cached model center, with one checkpoint per drag and stale context guards. Cutters retain independent local-axis resizing. Numeric values are available in a viewport popover.

The side panel uses a collapsible graphical tool chooser and progressive disclosure for exact/pin settings. Preview labels are Together, Compare and Apart; the internal enum cases are unchanged. Redundant model/hover/preview selection boxes and resize cages are not drawn. Detector fit guides are optional and off by default.

`OperationGuide` provides operation-specific purpose/instructions and diagram kinds. `AnimatedOperationCard` uses lightweight Canvas illustrations and a visible-only TimelineView. Hover reveal/dismiss tasks are canceled on exit/disappearance; moving into the card keeps it open. Reduce Motion shows a still frame. Illustrations never call mesh operations or mutate AppState.

## Document and coordinate model

`EditorModel` stores an ID, name, mesh, transform, optional painted face colors, and optional assembly plan. `model.world` applies the model transform. Geometry operations generally consume world-space meshes; committed results use identity transforms so they retain assembly coordinates.

Geometry uses millimetres and Z as the vertical axis. SceneKit presentation uses a rotated world node; use the existing world/local conversion helpers instead of mixing SceneKit coordinates with geometry coordinates. A local contour reference includes a model identity and model-local seed/area/radius metadata. Resolve it through `PlaneSection.selected(options:model:)`; do not reuse a cached contour index after a geometry or plane change.

`ProjectFile` currently uses schema version 2. The loader accepts supported older schema-1 projects, validates data and bounds, and ignores retired fields through normal decoding. `.slicebox` and `.printbox` extensions select the same document representation. Applied geometry and assembly settings are saved; the unapplied plane stack is session state.

## Editing lifecycle and concurrency

```mermaid
flowchart LR
  A[Selection and tool options] --> B[Capture immutable request]
  B --> C[Background geometry operation]
  C --> D[Geometry and STL-precision validation]
  D --> E[Cancellation and request revision check]
  E --> F[Preview]
  F --> G[Apply and checkpoint]
  G --> H[Independent model pieces]
  H --> I[Validated STL export]
```

`AppState` owns UI state on the main actor. `runEditing(apply:)` captures models, options, plane steps, selection, scene revision, option revision, and editing context before starting a detached operation. Before installation it checks cancellation and whether the request still matches the current editor. Preserve this pattern for new expensive work.

`EditingResult` returns meshes, names, consumed model IDs, and optional reports. `commitEditing` checkpoints the document, replaces only consumed models, updates selection, and clears preview/session state. Multi-plane cuts commit as one history action. Do not mutate the document incrementally inside a worker.

Bindings and gesture references can outlive a selection, preview, or Apply. Existing reference/context checks and regression tests protect against stale indices, including a negative selected anchor. Prefer the existing safe binding helpers to direct retained array-index bindings.

## Multi-plane cuts and pins

`partitionPlanes` clips the source into signed plane cells, bounds intermediate complexity, then reconnects protected interfaces for scoped cuts. This allows two or more selected contours to detach a part jointly even if a single contour would leave another connection. A sequence supports at most 12 planes and 256 intermediate cells.

Side-retention filters run before multi-plane joinery. `CutPlanJoinery` uses the retained final pieces to locate the actual negative/positive mating pair for each pin. Candidate footprints must remain in the chosen contour and in the material of those two pieces. Minimum spacing applies to keys on the same plane; keys across planes are checked for actual socket collisions. Manual keys and per-key settings are validated too. Keys that extend outside their pair, enter a protected contour, or span a third piece are rejected before commit.

This full-plan path is essential: routing a keyed multi-plane plan through independent `localPlaneCut` calls reintroduces the “contour alone cannot detach” failure. Single-plane operations retain their own local-cut path.

## Shape cuts and camera panning

Shape cut uses saved `AssemblyPart`/`AssemblyPlan` data with box, ellipsoid, cylinder and plane cutters. `ShapeCutLayout` runs the generalized cell partition with Boolean volumes, preserving scoped plane reconnections. It fits keys after partitioning, validates exact male/socket material coverage in a unique pair, and checks cross-cutter socket collisions. Worker results use the existing edit/refresh context guards and commit atomically. Assembly builder retains its paint/shell workflow.

Cutter resize handles operate in the cutter's rotated local axes; model transforms are converted explicitly. Face handles use Linked/Independent sizing; corners scale uniformly. A drag checkpoints once and invalidates affected key guides. Shift during an active resize changes proportions rather than starting orbit; Shift-drag away from an active handle remains the camera override.

Camera pan stores a view-only offset from the geometry pivot, translating the camera and target together. Space + trackpad scrolling and middle drag route before tool input. Pivot offsets persist through orbit/zoom and reset on framing/presets/new selection. Do not persist the camera offset into model or export coordinates.

## Assembly detection

The default detector samples a bounded solid grid, iteratively fits/tightens boxes, finds material connections between them, and refines narrow cross-sections into assembly proposals. The section-scanning approach remains an alternative. Sensitivity changes proposal thresholds and detail scale. Proposals use neutral labels rather than semantic body-part names.

Detection, reviewed assembly plans, shaped/painted cuts, and key preparation are separate stages. Keep them separate when extending the detector: a plausible seam is not automatically a printable keyed joint. The current implementation is heuristic geometry, not neural inference.

## Mesh safety and persistence

Native operations and `MeshAudit.checked` enforce topology invariants, including Float32 STL precision. Keep validation at operation, commit-result, and export boundaries as implemented. Do not “fix” a failure by dropping triangles or suppressing the audit.

`STLExport.parts` stages a complete batch, validates it, and protects existing destinations. Preview separation never changes exported assembly positions. Repair may intentionally alter geometry; its preview/report is part of the user decision. A clean edge/fan audit does not prove all self-intersections or physical assembly constraints are absent.

## Historical material

The local workspace may contain `archive/`, old benchmark outputs, downloaded tools, model weights, and older research reports. They are not runtime dependencies or the current product specification. The initial public source publication includes the active app and curated editing documentation. Do not revive retired printer or LLM code based only on historical files.

## Scoped shaped and free-cut surfaces

`CutSurfaceAreas` extracts connected, edge-adjacent mating patches from the source/cutter intersection. Only genuine interfaces with source material on both sides are shown. References contain model-local seeds, area/radius and patch count; stale/disappeared/merged matches are rejected.

`partitionPlanes` handles scoped Boolean volumes by reconnecting unselected interfaces after all cutters have partitioned the model. Do not remove triangles or discard unselected pieces to imitate local scope. `CutSurfaceState` performs debounced background analysis with cancellation, source/context guards and a geometry-only cache key so toggling selection preserves highlight identity. `CutSurfaceViewport` displays numbered surfaces/outlines and routes clicks through the current preview identity. Free-cut highlights use the same exact extruded polygon as the actual cut after two committed anchors; no separate approximate mask defines scope. Open ends meet an enclosing rectangle along its counterclockwise perimeter; closed paths extrude directly. The lightweight `FreeCutCurtain` also previews the first-anchor/pointer segment without invoking Boolean operations.

Scoped free cuts reuse final-pair shape joinery, including manual pin settings, flip and scoped pin refresh. AssemblyPart's optional `surfaceAreas` field preserves decoding of previous plans. `cutPlanCleared` distinguishes a genuinely empty plane session from the implicit initial plane; it is session state, not project geometry.

## Dense detection and model sizes

`DenseAssemblyDetection` activates above 100,000 source triangles. Native tolerance-based simplification is temporary and never replaces the document mesh. Proposal search/provisional validation runs on that proxy; model-local contour seeds are rematched to the original BVH and proxy display labels are mapped to original faces. Pin guides are marked stale and exact Preview still validates/fits the original. All heavy work runs in the existing detached detection task; cancellation is checked between native calls and through Swift loops.

STL uses mapped reads with exact binary-length/coordinate checks. Fixed byte/triangle caps were removed from STL import, project load/save and edited-mesh extraction. Native Int32 array capacity remains a real representation constraint. Assembly paint display skips per-vertex brush sampling when no strokes exist. Camera/draft curtains use cached display bounds to avoid scanning millions of vertices on pointer movement.
