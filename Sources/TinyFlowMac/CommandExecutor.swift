// SPDX-License-Identifier: GPL-3.0-or-later
// Whole-utterance editing commands via synthetic keyboard shortcuts/backspaces; edits only TinyFlow's own text.

import Carbon.HIToolbox
import CoreGraphics
import Foundation
import TinyFlowCore

enum CommandOutcome: Equatable {
    case done
    case nothingToDelete
    case failed
}

@MainActor
enum CommandExecutor {
    static func run(_ action: VoiceAction, tracker: inout InsertedBuffer) -> CommandOutcome {
        switch action {
        case .text:
            return .failed
        case .undoLast:
            let count = tracker.consumeUndoLast()
            guard count > 0 else { return .nothingToDelete }
            return keyBackspaces(count) ? .done : .failed
        case .deleteWord:
            let count = tracker.consumeDeleteWord()
            guard count > 0 else { return .nothingToDelete }
            return keyBackspaces(count) ? .done : .failed
        case .backspace:
            let count = tracker.consumeBackspace()
            guard count > 0 else { return .nothingToDelete }
            return keyBackspaces(count) ? .done : .failed
        case .clearField:
            guard keyCommand(UInt32(kVK_ANSI_A)) else { return .failed }
            usleep(40_000)
            guard keyBackspaces(1) else { return .failed }
            tracker.clear()
            return .done
        case .selectAll:
            guard keyCommand(UInt32(kVK_ANSI_A)) else { return .failed }
            tracker.clear()
            return .done
        case .copy:
            return keyCommand(UInt32(kVK_ANSI_C)) ? .done : .failed
        case .cut:
            guard keyCommand(UInt32(kVK_ANSI_X)) else { return .failed }
            tracker.clear()
            return .done
        case .paste:
            guard keyCommand(UInt32(kVK_ANSI_V)) else { return .failed }
            tracker.clear()
            return .done
        case .enter:
            guard keyPress(UInt32(kVK_Return)) else { return .failed }
            tracker.track("\n")
            return .done
        }
    }

    private static func post(
        keyCode: UInt32,
        flags: CGEventFlags,
        count: Int
    ) -> Bool {
        guard let source = CGEventSource(stateID: .privateState) else { return false }
        for _ in 0..<max(0, count) {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(keyCode), keyDown: false)
            else { return false }
            down.flags = flags
            up.flags = flags
            down.post(tap: .cgAnnotatedSessionEventTap)
            usleep(1_500)
            up.post(tap: .cgAnnotatedSessionEventTap)
            usleep(1_500)
        }
        return true
    }

    private static func keyBackspaces(_ count: Int) -> Bool {
        post(keyCode: UInt32(kVK_Delete), flags: [], count: count)
    }

    private static func keyCommand(_ keyCode: UInt32) -> Bool {
        post(keyCode: keyCode, flags: [.maskCommand], count: 1)
    }

    private static func keyPress(_ keyCode: UInt32) -> Bool {
        post(keyCode: keyCode, flags: [], count: 1)
    }
}
