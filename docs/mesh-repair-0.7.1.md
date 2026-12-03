# Mesh repair — SliceBox 0.7.1

Select one or more models, open **Shape → Repair mesh**, choose a mode, then **Preview → Apply**. Repair runs in the background. The original geometry stays unchanged until Apply; one Undo restores the damaged originals. Repaired parts export through the existing STL commands.

## Inspection

The primary model is inspected automatically. The panel reports open edges, non-manifold edges and vertices, inconsistent winding, duplicate faces and degenerate faces. Orange outlines mark open edges, magenta marks edge/vertex junctions, and red marks winding inconsistencies. To keep dense models responsive, display overlays are limited to 5,000 edges per kind and 500 vertex markers; counts include every detected issue. After Preview, the panel shows aggregate Before → After counts for all selected models.

## Preserve detail

This mode removes duplicate/degenerate faces, stitches nearby boundary vertices, propagates consistent face winding, closes eligible boundary loops and normalizes manifold contacts. Seam tolerance defaults to **0.001 mm** and is limited to **0–2 mm**. Welding is restricted to boundary vertices and avoids collapsing existing adjacent edges directly. Zero disables additional seam welding; the common 0.0001 mm topology comparison precision still applies.

**Close holes** enables boundary caps. **Maximum hole size** defaults to 50 mm and measures the boundary's three-dimensional bounding-box diagonal. Loops that exceed the limit are reported instead of silently filled. Planar nested loops are triangulated together, so a missing ring-shaped wall cap does not fill the enclosed channel with overlapping disks. Projectable nonplanar loops are triangulated using their existing three-dimensional boundary vertices. Branching or untriangulatable boundaries require Rebuild solid. Exact capping is limited to 4,096 boundary loops to bound work on fragmented inputs.

Face orientation follows the consistent majority within each component. Outermost shells are oriented outward while existing relative cavity winding is preserved, including globally inverted hollow objects. Nested outward solid shells are unioned rather than converted into invented cavities. Native normalization retains the earlier bounded separation of coincident indexed vertex fans before STL export.

The mode does not guarantee a valid result for every self-intersecting or branching surface. It reports unresolved damage and preserves originals; it does not silently switch to a shape-changing rebuild.

## Rebuild solid

Use this explicit mode for tangled non-manifold surfaces, branching seams or holes that exact capping cannot resolve. A six-direction inside vote and triangle-distance field reconstruct a closed solid. Closed geometry is normalized first when possible so overlapping closed shells form a union. The result is sampled at **Rebuild resolution** (0.1–3 mm). Smaller spacing retains more detail and requires more work. Each field pass is limited to four million estimated samples; outputs retain the two-million-triangle limit.

**Bridge gap width** (0–6 mm) optionally performs a dilation followed by erosion to bridge nearby gaps without retaining the full outward dilation. Zero disables this extra closing pass. This operation can merge nearby parts, smooth small features or close intended openings. Compare the result with its original before applying. Large missing surfaces may not contain enough information to infer the intended solid; such cases can still fail safely.

## Validation and export

Every repair must pass the same edge, vertex-fan, winding, duplicate/degenerate-face and finite-coordinate audits used by the other tools, including Float32 STL precision. A valid audit establishes these topology invariants, not freedom from every geometric self-intersection or the intended mechanical fit. No validation checks were relaxed. Cancellation, a changed selection, failed triangulation or a failed later selected model cannot partially apply the operation. Keeping an original copy is optional; export repaired selections when retained originals are still damaged.

Regression fixtures cover missing faces and triangles, seam stitching, local and global winding inversion, duplicate/degenerate faces, point-contact non-manifold fans, annular holes, preserved and globally inverted cavities, nested solid shells, branching fins, gap bridging, and open-surface reconstruction. Additional checks cover hole limits, disabled closure, cancellation, before/after reports, background diagnostics and atomic multi-model Undo. Native UI review includes diagnostic, exact-repair and rebuild states. The high-poly benchmark also exercises Repair mesh on the supplied figure.
