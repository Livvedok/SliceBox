# SliceBox model editor 0.7

The app is now a standalone model editor. Its interface, runtime, build and exported projects contain model geometry and editing features; printer settings, slicing, printer transfer, support generation and language-model integration have been removed from the active app. Historical source snapshots remain in the development archive and are not bundled.

## Mouse and camera

The mouse wheel zooms with every editing tool, without a modifier. Trackpad pinch zooms. Right-drag or Left Shift + left-drag orbits; Shift + two-finger scroll also orbits. Select-mode left drags orbit when a handle is not being dragged. The camera pivot follows the selected model(s), chosen local cut area or selected preview part. With no selection it uses the complete model bounds. Panning cannot move the pivot away from that geometry. Pitch is bounded to keep orbit upright.

Separate, Compare, gap and separation-axis changes do not reposition or rotate the camera. Use F / the focus button when parts extend outside the view. Explicit focus preserves viewing orientation, including top and bottom presets, while framing the selected geometry. Reference grid lines have no printer dimensions and do not hide pieces below Z=0.

## Multiple planes

1. Open Plane cut, move/rotate the working plane, and choose its scope.
2. For One area, pick a closed contour in the scene or an Area chip. Yellow marks the selected interface; gray contours remain joined.
3. Click Add another plane. The new plane begins 5 mm along the preceding normal; adjust its position/angle and choose its own area.
4. Switch plane cards to revise an earlier plane, or remove a card. Other planes' relevant contours appear purple.
5. Preview the entire sequence, inspect Result / Compare / Separate, then Apply. One Undo restores the original; one Redo restores all resulting pieces.

Each plane keeps its own position, orientation, scope, area reference and joinery settings. A sequence targets the primary model. Other selected models remain unchanged. Keep original is shared across the sequence. Up to 12 planes and 256 intermediate parts are allowed to bound work and memory. Geometry is validated before any result replaces its original. Cancellation, changed settings or an invalid later plane cannot partially commit a sequence.

All multi-plane sequences partition the source by every plane, classify interfaces against each original cross-section, and reconnect protected interfaces. This preserves the torso when different planes target separate wrists. Final disconnected solids become independent parts, with enclosed cavities retained. Side-retention settings filter these final pieces before joinery.

As of 0.9.1, key placement uses the complete partition too: a contour need not detach a piece on its own if the combined cuts do. Set all planes and areas, enable keys on the desired planes, then use Refresh keys for each plane. Keys attach to one retained mating part and cut a matching socket in the other. Existing keys on other planes are respected during refresh. Minimum spacing applies within each plane; actual socket intersections are checked across planes. Per-key dimensions, shape and flip still apply. Keys spanning a third part, protected contour or outside surface are rejected before anything is applied.

A local area must be a closed cross-section; it is not semantic recognition of a hand or torso. Change the plane when anatomy shares one contour. Original-area references are checked before the sequence runs. Tool setup, including an unapplied plane sequence, lasts for the current editing session; Apply before saving if you want its resulting geometry in the project.

## STL and projects

Export STLs offers individual files for every current model, selected models or preview pieces. Preview separation is display-only: exported coordinates stay in their assembly positions. Another command fuses selected models into one combined STL. Batch filenames have numbered safe names, and existing files are never overwritten. All files are validated into a temporary staging folder before the output set is published; failures roll back only files created by that export.

Project schema 2 stores models, transforms and painted regions. Existing schema-1 model projects can be read; retired printer/support fields are ignored. Newly saved projects use schema 2. Cut geometry retains the previous high-poly bounded contact repair and strict edge/fan/Float32 audits. These checks do not prove absence of every possible self-intersection or physical assembly fit.

## Verification

Regression coverage includes perpendicular and transformed plane sequences, independently scoped wrists, protected torso material, joinery, cancellation, invalid later areas, plane-card state, atomic Undo/Redo, camera orientation/position through Separate, locked pivots, unmodified wheel input during editing, safe independent STL files and overwrite protection. Native renders cover the standalone workspace, plane cards, ghost contours and separated results. The existing geometry and high-poly checks remain in the test commands.
