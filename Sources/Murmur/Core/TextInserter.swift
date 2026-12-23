import Cocoa
import Carbon.HIToolbox

/// Universally inserts transcribed text into the active input across native Cocoa apps,
/// Electron apps (Cursor, VS Code, Slack, Notion, Linear), browsers, and terminals
/// by temporarily swapping the pasteboard, synthesizing Cmd+V, and restoring the user's original clipboard.
@MainActor
public final class TextInserter {
    private struct PasteboardSnapshot {
        let items: [[NSPasteboard.PasteboardType: Data]]
    }

    public init() {}

    @discardableResult
    public func insert(_ text: String, restoreClipboard: Bool) -> Bool {
        guard AXIsProcessTrusted() else { return false }

        let pasteboard = NSPasteboard.general
        let snapshot = restoreClipboard ? captureSnapshot(from: pasteboard) : nil

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        let changeCountAfterSet = pasteboard.changeCount

        let posted = synthesizeCommandV()

        if let snapshot {
            // Wait long enough for slower Electron / browser apps to read the pasteboard on Cmd+V
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                // Only restore if nothing else overwrote the clipboard in the meantime
                if pasteboard.changeCount == changeCountAfterSet {
                    self.restore(snapshot: snapshot, to: pasteboard)
                }
            }
        }

        return posted
    }

    public func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func synthesizeCommandV() -> Bool {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return false }
        let vKeyCode = CGKeyCode(kVK_ANSI_V)

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return false
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cgAnnotatedSessionEventTap)
        keyUp.post(tap: .cgAnnotatedSessionEventTap)
        return true
    }

    private func captureSnapshot(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        var savedItems: [[NSPasteboard.PasteboardType: Data]] = []
        for item in pasteboard.pasteboardItems ?? [] {
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            if !dict.isEmpty {
                savedItems.append(dict)
            }
        }
        return PasteboardSnapshot(items: savedItems)
    }

    private func restore(snapshot: PasteboardSnapshot, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return }

        let restoredItems: [NSPasteboardItem] = snapshot.items.map { typeMap in
            let item = NSPasteboardItem()
            for (type, data) in typeMap {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restoredItems)
    }
}
