// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum PreviewSeparationTarget: String, CaseIterable { case all = "All parts", selected = "Selected part" }
enum PreviewSeparationAxis: String, CaseIterable { case automatic = "Auto", x = "X", y = "Y", z = "Z" }
struct PreviewLayoutKey: Equatable {
  let id: UUID
  let spacing: Double
  let target: PreviewSeparationTarget
  let axis: PreviewSeparationAxis
  let manual: [Int:V3]
}
extension AppState {
  var previewSeparationKey: PreviewLayoutKey {
    PreviewLayoutKey(id:editingPreviewID,spacing:previewSeparation,target:previewSeparationTarget,axis:previewSeparationAxis,manual:previewManualOffsets)
  }
  func previewProjection() -> (V3,[(Double,Double)]) {
    let boxes = editingPreviewBounds
    let n: V3
    switch previewSeparationAxis {
    case .x: n = V3(1,0,0)
    case .y: n = V3(0,1,0)
    case .z: n = V3(0,0,1)
    case .automatic:
      if editingTool == .cut, let model { n = ModelEditing.plane(for:model,options:editOptions).1 }
      else {
        let centers = Bounds(boxes.map(\.center)).size
        let overall = Bounds(boxes.flatMap { [$0.min,$0.max] }).size
        let extent = simd_reduce_max(centers)>0.001 ? centers : overall
        n = extent.x>=max(extent.y,extent.z) ? V3(1,0,0) : extent.y>=extent.z ? V3(0,1,0) : V3(0,0,1)
      }
    }
    let intervals = boxes.map { box -> (Double,Double) in
      let a = box.min,b = box.max
      let points = [V3(a.x,a.y,a.z),V3(b.x,a.y,a.z),V3(a.x,b.y,a.z),V3(b.x,b.y,a.z),V3(a.x,a.y,b.z),V3(b.x,a.y,b.z),V3(a.x,b.y,b.z),V3(b.x,b.y,b.z)]
      let values = points.map { simd_dot($0,n) }
      return (values.min()!,values.max()!)
    }
    return (n,intervals)
  }
  func setSelectedPreviewGap(_ value: Double) {
    guard value.isFinite,let i = selectedPreviewPart,editingPreviewBounds.indices.contains(i),editingPreviewBounds.count>1 else { return }
    let gap = max(0,min(200,value))
    previewManualGaps[i] = gap
    guard gap>0 else { previewManualOffsets.removeValue(forKey:i);return }
    let (n,intervals) = previewProjection()
    let others = intervals.indices.filter { $0 != i }
    let ownCenter = (intervals[i].0+intervals[i].1)/2
    let originalOtherCenter = others.reduce(0) { $0+(intervals[$1].0+intervals[$1].1)/2 }/Double(others.count)
    let positive = abs(ownCenter-originalOtherCenter)<0.001 ? i>=intervals.count/2 : ownCenter>originalOtherCenter
    let otherLow = others.map { intervals[$0].0+simd_dot(previewManualOffsets[$0] ?? .zero,n) }.min()!
    let otherHigh = others.map { intervals[$0].1+simd_dot(previewManualOffsets[$0] ?? .zero,n) }.max()!
    let delta = positive ? max(gap,otherHigh-intervals[i].0+gap) : -max(gap,intervals[i].1-otherLow+gap)
    previewManualOffsets[i] = n*delta
  }
  func ensureSelectedPreviewSeparation() {
    guard previewSeparationTarget == .selected,editingPreviewBounds.count>1 else { return }
    if selectedPreviewPart == nil { selectedPreviewPart = 0 }
    if let i = selectedPreviewPart,previewManualGaps[i] == nil { setSelectedPreviewGap(previewSeparation) }
  }
  func reassemblePreview() {
    previewManualOffsets = [:]; previewManualGaps = [:]; previewSeparation = 0
  }
  func previewOffsets() -> [V3] {
    let boxes = editingPreviewBounds
    guard editingPreviewMode == .separated,boxes.count>1 else { return boxes.map { _ in .zero } }
    let key = previewSeparationKey
    if let memo = previewLayoutMemo,memo.0 == key { return memo.1 }
    if previewSeparationTarget == .selected {
      let offsets = boxes.indices.map { previewManualOffsets[$0] ?? .zero }
      previewLayoutMemo = (key,offsets); return offsets
    }
    guard previewSeparation>0 else { return boxes.map { _ in .zero } }
    let (n,intervals) = previewProjection()
    var offsets = boxes.map { _ in V3.zero }
    let order = intervals.indices.sorted {
      let a = intervals[$0].0+intervals[$0].1,b = intervals[$1].0+intervals[$1].1
      return abs(a-b)<0.0001 ? $0<$1 : a<b
    }
    var cursor = 0.0
    for i in order {
      offsets[i] = n*(cursor-intervals[i].0)
      cursor += intervals[i].1-intervals[i].0+previewSeparation
    }
    let originalCenter = (intervals.map(\.0).min()!+intervals.map(\.1).max()!)/2
    let shift = originalCenter-(cursor-previewSeparation)/2
    offsets = offsets.map { $0+n*shift }
    previewLayoutMemo = (key,offsets)
    return offsets
  }
}
