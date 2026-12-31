// SPDX-License-Identifier: GPL-3.0-or-later
// Single-use dictation target guard: consumes the captured editor target exactly once.

import Foundation

@MainActor
final class TargetSession {
    private(set) var target: CapturedTarget?

    var isActive: Bool { target != nil }

    func begin(_ target: CapturedTarget) {
        self.target = target
    }

    func matches(_ current: CapturedTarget) -> Bool {
        guard let target else { return false }
        return target.matches(current)
    }

    @discardableResult
    func consume() -> CapturedTarget? {
        let current = target
        target = nil
        return current
    }

    func cancel() {
        target = nil
    }
}
