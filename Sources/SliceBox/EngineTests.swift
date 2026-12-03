// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import simd

enum EngineTests {
  static func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw SliceBoxError.message(message) }
  }
  static func rejects(_ message: String, _ work: () throws -> Void) throws {
    do { try work() } catch { return }
    throw SliceBoxError.message("Expected rejection: \(message)")
  }
}
