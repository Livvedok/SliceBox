# Iterative box detection

Open **Separate → Assembly builder**, choose **Iterative boxes**, set sensitivity and press **Detect assembly parts**. The model stays unchanged until you preview and apply the cuts.

The detector samples the inside of the solid on a uniform grid, fits an enclosing oriented box, and repeatedly splits and refits regions where doing so removes empty space. It tests physical positions along each box, so a small appendage can be isolated from a much larger body. Connected pieces of a region are fitted separately. Both principal-axis and axis-aligned frames are considered when tightening a box.

A graph records where occupied regions actually meet. Box overlap alone does not establish a connection. The detector examines single connections and small groups of interfaces, then searches between neighboring regions for a narrow cross-section. Directions come from the box axes, region centers and interface geometry. The fitted region identifies which side should become the part.

Sensitivity controls grid resolution, fitting detail and minimum part size. **Detection limits** caps the number of proposed cuts. **Show fitted boxes** displays the fitted regions; selecting a proposed part highlights its associated boxes. You can hide the boxes to inspect the model's colors and seams. Boxes are helpers, not replacement meshes or exported geometry.

Each proposed cut is checked against the original solid. The final ordered sequence is checked again with its pins and sockets. Cuts that leave loose fragments or invalid geometry are rejected. Narrow joints remain available as plain seams when safe pins cannot fit. Select a colored part or its row to edit its seam, paint a boundary or choose a shaped cutter before Preview. Detect regenerates proposals; Undo restores your previous plan.

The method uses geometric fitting, not semantic recognition. A smoothly fused part without a narrow connection may still require manual adjustment. Grid resolution can miss very thin details. **Section scan (legacy)** remains available for comparison. Saved projects retain detection settings, fitted boxes, region associations and editable cuts.
