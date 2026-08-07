import ApplicationServices
import Foundation

/// A focused text selection observed through the accessibility API.
/// An empty `selectedText` means the focused element has no selected text.
struct TextSelectionSnapshot: Equatable {
    let selectedText: String
    let selectedRange: NSRange?
    let processIdentifier: pid_t

    var hasSelection: Bool {
        !selectedText.isEmpty
    }

    func isNewSelection(comparedTo previous: TextSelectionSnapshot?) -> Bool {
        guard hasSelection else { return false }
        guard let previous else { return true }
        return self != previous
    }
}

protocol TextSelectionSnapshotProviding {
    func snapshot() -> TextSelectionSnapshot?
}

/// Reads only the currently focused element's selected text and range. Unsupported
/// applications return nil so the normal drag path remains the only fallback.
final class MacTextSelectionSnapshotProvider: TextSelectionSnapshotProviding {
    func snapshot() -> TextSelectionSnapshot? {
        guard AXIsProcessTrusted() else { return nil }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedValue: CFTypeRef?
        let focusedError = AXUIElementCopyAttributeValue(
            systemWide,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        )
        guard focusedError == .success,
              let focusedValue,
              CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else {
            return nil
        }
        let focusedElement = focusedValue as! AXUIElement

        var selectedTextValue: CFTypeRef?
        let selectedTextError = AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSelectedTextAttribute as CFString,
            &selectedTextValue
        )
        guard selectedTextError == .success,
              let selectedText = selectedTextValue as? String else {
            return nil
        }

        var selectedRange: NSRange?
        var selectedRangeValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(
            focusedElement,
            kAXSelectedTextRangeAttribute as CFString,
            &selectedRangeValue
        ) == .success,
           let selectedRangeValue,
           CFGetTypeID(selectedRangeValue) == AXValueGetTypeID() {
            let axValue = selectedRangeValue as! AXValue
            if AXValueGetType(axValue) == .cfRange {
                var range = CFRange()
                if AXValueGetValue(axValue, .cfRange, &range) {
                    selectedRange = NSRange(location: range.location, length: range.length)
                }
            }
        }

        var processIdentifier: pid_t = 0
        _ = AXUIElementGetPid(focusedElement, &processIdentifier)

        return TextSelectionSnapshot(
            selectedText: selectedText,
            selectedRange: selectedRange,
            processIdentifier: processIdentifier
        )
    }
}
