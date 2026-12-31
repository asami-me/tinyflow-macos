// SPDX-License-Identifier: GPL-3.0-or-later
// Global hotkey via Carbon RegisterEventHotKey (default ⌃⌥Space), no Input Monitoring needed.

import Carbon.HIToolbox
import Foundation

private let tinyFlowHotKeySignature: OSType = 0x54464C57 // 'TFLW'
private let tinyFlowHotKeyID: UInt32 = 1

private func hotKeyEventHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return noErr }
    let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
    manager.fire()
    return noErr
}

final class HotKeyManager: @unchecked Sendable {
    private let handler: @Sendable () -> Void
    private let log: (String) -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private(set) var registered = false

    init(handler: @escaping @Sendable () -> Void, log: @escaping (String) -> Void) {
        self.handler = handler
        self.log = log
        register()
    }

    deinit {
        unregister()
    }

    func fire() {
        handler()
    }

    private func register() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(), hotKeyEventHandler, 1, &eventType, userData, &eventHandlerRef)
        guard installStatus == noErr else { return }
        let hotKeyID = EventHotKeyID(signature: tinyFlowHotKeySignature, id: tinyFlowHotKeyID)
        let status = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(controlKey | optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef)
        if status != noErr {
            if let eventHandlerRef {
                RemoveEventHandler(eventHandlerRef)
                self.eventHandlerRef = nil
            }
            log("hotkey registration failed status=\(status)")
        } else {
            registered = true
            log("hotkey registered ctrl+opt+space")
        }
    }

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}
