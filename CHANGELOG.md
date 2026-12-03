# Changelog

Selected changes in the current model-editor line. This is not a complete history of the earlier printing prototype.

## 0.13.0

- Free cuts now use exact extruded paths instead of sampled volumes; closed paths keep their cut highlights and large bounds no longer hit a sampling-grid limit.
- Added a lightweight cutting curtain while adding path points, including a draft plane after the first anchor; Close path is idempotent.
- Large-model part detection uses a temporary simplified mesh for search, maps contours and display labels back to the original, and leaves final cut/pin validation to the original geometry.
- Added an unpainted assembly-display fast path, memory-mapped STL reads, and removed fixed STL/project byte and two-million-face limits. Native address-range and geometry validation remain.
- Added closed-path/large-bounds geometry regressions, native curtain checks and large-import/detection responsiveness diagnostics.

## 0.12.0

- Added live numbered cut surfaces for active solid cutters and open free-cut paths with two or more anchors.
- Added one/multiple-area selection for shaped and free cuts, reconnecting protected interfaces before final-pair pin fitting.
- Preserved scoped free-cut pin refresh, flipped pins, manual settings and model-local shape scope persistence.
- Added Clear all for genuinely empty plane plans and undoable removal of all cutting shapes.
- Added scope/material/topology and stale-reference regressions.

## 0.11.0

- Added graphical tool cards and animated, operation-specific before/after hover explanations, including a reduced-motion alternative.
- Moved model/cutter/plane Move, Rotate and Resize selection into one named-object viewport toolbar, with exact values in a popover.
- Added center-preserving uniform model resize grips and retained independent cutter resizing.
- Removed selection/hover/preview bounding boxes and redundant resize/mesh cages; detector fit guides are off by default.
- Simplified tool choice, step guidance, pin settings and preview labels (Together / Compare / Apart).
- Added native model-resize/Undo, selection-routing and guide illustration checks.

## 0.10.0

- Added Space + two-finger trackpad pan and middle-mouse drag to move the camera and orbit pivot together; F resets it.
- Added Shape cut with boxes/cubes, spheres/ellipsoids, cylinders and planes in one plan.
- Partition all shaped cuts before fitting keys and matching sockets to final pieces; validate curved interfaces, manual keys and cross-cutter collisions.
- Added linked/independent size fields, rotated local-axis face handles and uniform corner handles, with one Undo per drag.
- Added geometry, dense-fixture, camera-routing and native resize-interaction regressions.

## 0.9.2

- Renamed the app, UI, executable, package and Swift source target to SliceBox.
- New project files use `.slicebox`; legacy `.printbox` projects remain readable.
- Added English/Russian project and user documentation, architecture/development guides, and AI-agent co-development instructions for source publication.

## 0.9.1

- Fit multi-plane keys against the complete cut partition, including parts requiring several contours to detach.
- Apply keys and sockets to actual retained mating pairs; validate manual keys, protected contours and per-key overrides.
- Use socket collision checks across planes instead of the same-plane minimum spacing rule.
- Added joint-dependent, intersecting-plane, nearby-socket, transformed/dense-fixture and state-refresh regressions.

## 0.9.0

- Added iterative fitted-box part detection and narrow-connection seam refinement.
- Exposed fitted-box guides and retained the section scanner for comparison.
- Kept detection sensitivity and editable assembly proposals.

## Earlier model-editor milestones

- Standalone model editor with printer settings, job generation and LLM/support runtime removed from the active app.
- Multiple scoped cut planes, stable separated previews, camera controls and STL batch export.
- Mesh diagnostics/repair and editable shaped/painted assembly cutting.
