// SPDX-License-Identifier: GPL-3.0-or-later
// Clipboard + ⌘V fallback with pasteboard snapshot/restore. Only called for verified editable targets.

import AppKit
import CoreGraphics
import Foundation

public enum ClipboardInserter {
    private struct SnapshotItem {
        let data: [(NSPasteboard.PasteboardType, Data)]
    }

    private static func snapshot(_ pasteboard: NSPasteboard) -> [SnapshotItem] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.map { item in
            var entries: [(NSPasteboard.PasteboardType, Data)] = []
            for type in item.types {
                if let data = item.data(forType: type) {
                    entries.append((type, data))
                }
            }
            return SnapshotItem(data: entries)
        }
    }

    private static func restore(
        _ snapshot: [SnapshotItem],
        to pasteboard: NSPasteboard,
        onlyIfChangeCount expectedChangeCount: Int? = nil
    ) {
        if let expectedChangeCount, pasteboard.changeCount != expectedChangeCount {
            // Something else updated the clipboard while we were waiting; do not overwrite the user's copy.
            return
        }
        pasteboard.clearContents()
        guard !snapshot.isEmpty else { return }
        let items = snapshot.map { entry -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in entry.data {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(items)
    }

    private static func postCommandV() -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 0x09, keyDown: false)
        else { return false }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        usleep(12_000)
        keyUp.post(tap: .cghidEventTap)
        return true
    }

    public static func insert(
        text: String,
        settleMilliseconds: UInt32 = 180,
        restoreSynchronously: Bool = false
    ) -> Bool {
        let pasteboard = NSPasteboard.general
        let saved = snapshot(pasteboard)
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Mark the temporary paste as transient so clipboard managers do not keep it as a normal entry.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.clearContents()
        let wrote = pasteboard.writeObjects([item])
        let writtenChangeCount = pasteboard.changeCount
        guard wrote, postCommandV() else {
            restore(saved, to: pasteboard, onlyIfChangeCount: writtenChangeCount)
            return false
        }
        if restoreSynchronously {
            usleep(settleMilliseconds * 1_000)
            restore(saved, to: pasteboard, onlyIfChangeCount: writtenChangeCount)
        } else {
            let delay = DispatchTimeInterval.milliseconds(Int(settleMilliseconds))
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                restore(saved, to: pasteboard, onlyIfChangeCount: writtenChangeCount)
            }
        }
        return true
    }
}
