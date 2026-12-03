// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import SwiftUI
import simd

@MainActor enum BeginnerUXTests {
  static func run()throws {
    let model=ShapeCutTests.fixture([ShapeCutTests.part(.ellipsoid)]),state=AppState()
    state.project.models=[model];state.selected=model.id;state.chooseEditingTool(.shapeCut)
    let part=state.assemblyPart!.id,original=state.project
    for mode in CutterHandleMode.allCases {
      state.selectViewportObject(.cutter(part));state.selectViewportMode(mode)
      try EngineTests.check(state.viewportObjectTarget == .cutter(part) && state.viewportObjectMode==mode && !state.showTransformGizmo,"Viewport \(mode.rawValue) controls the selected cutter, not the model")
    }
    state.selectViewportObject(.model);state.selectViewportMode(.resize)
    try EngineTests.check(state.modelResizeMode && state.showTransformGizmo && state.viewportObjectTarget == .model,"Viewport Resize targets an explicitly selected model")
    state.selectViewportMode(.rotate)
    try EngineTests.check(!state.modelResizeMode && state.gizmoMode == .rotate && state.showTransformGizmo,"Changing the viewport mode leaves no stale resize mode")
    state.chooseEditingTool(.cut);state.selectViewportObject(.plane);state.selectViewportMode(.rotate)
    try EngineTests.check(state.planeGizmoMode == .rotate && !state.viewportCanResize,"A selected plane gets its own angle controls")
    state.selectViewportMode(.resize)
    try EngineTests.check(state.viewportObjectMode == .rotate,"Unavailable plane resizing does not change the current tool")
    state.selectViewportObject(.model);state.selectCutPlane(0)
    try EngineTests.check(state.viewportObjectTarget == .plane,"Clicking the active plane card returns controls from the model to the plane")
    try EngineTests.check(state.project.models[0].transform==original.models[0].transform && state.project.models[0].mesh.triangles.count==original.models[0].mesh.triangles.count,"Choosing viewport controls never edits geometry")
    let old=Transform(position:V3(20,30,5),rotation:V3(15,25,35),scale:1.3),localPivot=V3(3,5,7),pivot=old.apply(localPivot)
    let scaled=old.scaled(around:pivot,factor:1.5)!
    for point in [localPivot,V3.zero,V3(7,9,12)] {try EngineTests.check(length(scaled.apply(point)-(pivot+(old.apply(point)-pivot)*1.5))<0.000001,"Uniform model resizing keeps the selected center fixed")}
    try EngineTests.check(old.scaled(around:pivot,factor:-1)==nil,"Resize rejects inverted geometry")
    let guides=ModelEditTool.allCases.map(OperationGuide.tool)
    try EngineTests.check(Set(guides.map(\.id)).count==ModelEditTool.allCases.count && Set(guides.map(\.diagram)).count==ModelEditTool.allCases.count,"Each editing operation has its own explanation and animation")
    try EngineTests.check(guides.allSatisfy{!$0.summary.isEmpty && !$0.instruction.isEmpty},"Every operation explains its purpose and next step")
    print("PASS: contextual viewport model/cutter/plane routing, safe mode switching, pivot-preserving model resize and distinct guidance for all editing operations")
  }
}
