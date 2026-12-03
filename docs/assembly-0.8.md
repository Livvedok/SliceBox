# Assembly builder

Select a model and open **Separate → Assembly builder**. **Detect assembly parts** scans the solid for isolated branches and narrow cross-sections, and finds existing disconnected solids. Proposals are highlighted and use neutral labels: Part 1, Part 2, etc. Select a region on the model or in the list to edit it. No naming is required.

Detection is a local geometric heuristic. It does not identify anatomy or infer unseen semantic boundaries; overlapping or smoothly merged forms may need correction. Nothing is cut during detection. No model download, LLM server, printer configuration or network connection is required.

In 0.8.1, set **Detection sensitivity** before pressing Detect. Lower values favor larger parts; higher values lower the minimum detail volume and scan more positions and directions, including oblique seams. The detector scores necks and branch attachments and checks material depth to avoid treating surface creases as assembly parts. Detection limits shows the volume threshold and lets you cap proposals at 1–12 parts. Settings are saved with the generated plan. Changing the slider alone leaves the current plan intact; Detect regenerates proposals, and Undo restores your prior edits.

Small details are retained with a plain seam when a pin cannot fit safely. A warning explains this in the selected part's controls; you can adjust the seam or pin settings. Automatic proposals are checked for loose fragments as well as closed mesh topology. Fine searches take longer and remain cancellable. Detection remains a geometric suggestion, so inspect the highlighted regions before applying.

For a plane proposal, move or rotate its viewport axes, adjust numerical coordinates, choose a closed contour and pick which side becomes the detached part. The selected seam is yellow. Other contours remain connected. The contour updates as you move the plane.

Add a **Painted region** to paint directly on the surface with a round brush. Painting is stored as continuous surface strokes; it is not triangle selection. Use Erase to correct the region. You can also switch a detected proposal to Paint boundary and refine its colored surface. A distance field extends the painted boundary through the solid, allowing curved seams. Cut spacing controls the resolution of this internal surface. The original external surface is retained. Avoid brushes smaller than the chosen cut spacing.

Alternatively, add a **Box**, **Ellipsoid** or **Cylinder** volume. Change its position, size and rotation with numeric fields and the viewport handles. The intersection of that volume with the model becomes the detached part; the remainder stays as the body.

Enable **Add fitted key pins** for a joint. Choose the profile, width, length, clearance, count and spacing. **Fit / refresh pins** checks the actual material on both sides and displays pin guides. Automatic refitting on Preview is enabled by default. Optional size reduction helps narrow joints. To adjust an individual pin, edit its K coordinates; this switches to manual placement. A changed seam marks guides stale. The final operation rechecks containment, pin attachment and socket geometry; an unsafe joint blocks the operation and preserves the source. Disable pins for a plain seam.

Parts are cut in list order from the remaining body. Use the row menu to reorder, disable or remove proposals, especially if cuts overlap. Preview validates the complete sequence and shows the resulting pieces and pin count. Compare and Separate retain the existing camera controls. **Apply** commits one undoable edit; export results as individual STLs. Unapplied plans, strokes and pin settings are saved with `.slicebox` projects.

Limits: 12 enabled cuts, 4096 brush samples, 6 pins per joint. Dense painted cuts can take longer than plane or Boolean cuts. Cancel remains available. The app validates closed edges, edge winding, vertex fans, duplicates, degeneracy and exported STL precision before replacing a model.
