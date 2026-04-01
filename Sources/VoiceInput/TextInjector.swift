import Cocoa
import Carbon

/// Injects text into the focused input field.
/// Strategy: AXUIElement (set focused element value) → CGEvent Cmd+V fallback
class TextInjector {
    func inject(text: String) {
        Log.shared.info("TextInjector: injecting '\(text)'")

        // Strategy 1: AXUIElement - set value of focused text field directly
        if injectViaAccessibility(text: text) {
            Log.shared.info("TextInjector: ✅ injected via Accessibility API")
            return
        }

        // Strategy 2: Clipboard + CGEvent Cmd+V
        Log.shared.info("TextInjector: Accessibility failed, trying clipboard + Cmd+V")
        injectViaClipboard(text: text)
    }

    // MARK: - Strategy 1: AXUIElement

    private func injectViaAccessibility(text: String) -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            Log.shared.info("TextInjector: no frontmost app")
            return false
        }
        let pid = app.processIdentifier
        Log.shared.info("TextInjector: frontmost app=\(app.localizedName ?? "?") pid=\(pid)")

        let appElement = AXUIElementCreateApplication(pid)

        // Get focused element
        var focusedValue: CFTypeRef?
        let focusErr = AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedValue)
        guard focusErr == .success, let focused = focusedValue else {
            Log.shared.info("TextInjector: can't get focused element, error=\(focusErr.rawValue)")
            return false
        }

        let element = focused as! AXUIElement

        // Check if it has a value attribute we can set
        var settable: DarwinBoolean = false
        let settableErr = AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable)
        guard settableErr == .success, settable.boolValue else {
            Log.shared.info("TextInjector: focused element value not settable, error=\(settableErr.rawValue) settable=\(settable.boolValue)")
            return false
        }

        // Get current value to append (or replace)
        var currentValue: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &currentValue)
        let current = (currentValue as? String) ?? ""
        
        // Append text at cursor position (or just append to end)
        let newValue = current + text
        let setErr = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, newValue as CFTypeRef)
        if setErr == .success {
            Log.shared.info("TextInjector: ✅ set value via AX, '\(current)' → '\(newValue)'")
            return true
        } else {
            Log.shared.info("TextInjector: AX set value failed, error=\(setErr.rawValue)")
            return false
        }
    }

    // MARK: - Strategy 2: Clipboard + Cmd+V

    private func injectViaClipboard(text: String) {
        let pasteboard = NSPasteboard.general

        // Save original clipboard
        let originalItems = pasteboard.pasteboardItems?.compactMap { item -> (String, Data)? in
            guard let type = item.types.first,
                  let data = item.data(forType: type) else { return nil }
            return (type.rawValue, data)
        } ?? []

        // Set text
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        // Handle CJK input method
        let originalSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
        let needSwitch = isCJKInputSource(originalSource)
        if needSwitch {
            switchToASCIIInput()
            usleep(50_000)
        }

        // Simulate Cmd+V via CGEvent
        let vKeyCode: CGKeyCode = 9
        let source = CGEventSource(stateID: .combinedSessionState)

        if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true) {
            keyDown.flags = .maskCommand
            keyDown.post(tap: .cghidEventTap)
        }
        usleep(50_000)
        if let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) {
            keyUp.flags = .maskCommand
            keyUp.post(tap: .cghidEventTap)
        }
        Log.shared.info("TextInjector: posted Cmd+V via CGEvent")

        // Restore input method
        if needSwitch, let original = originalSource {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                TISSelectInputSource(original)
            }
        }

        // Restore clipboard
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            pasteboard.clearContents()
            for (typeStr, data) in originalItems {
                let type = NSPasteboard.PasteboardType(typeStr)
                pasteboard.setData(data, forType: type)
            }
            Log.shared.info("TextInjector: clipboard restored")
        }
    }

    private func isCJKInputSource(_ source: TISInputSource?) -> Bool {
        guard let source = source else { return false }
        guard let idRef = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
        let id = Unmanaged<CFString>.fromOpaque(idRef).takeUnretainedValue() as String
        let cjkPatterns = ["SCIM", "TCIM", "Japanese", "Korean", "sogou", "baidu", "tencent", "iflytek"]
        return cjkPatterns.contains(where: { id.contains($0) })
    }

    private func switchToASCIIInput() {
        guard let sources = TISCreateInputSourceList(
            [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource] as CFDictionary,
            false
        )?.takeRetainedValue() as? [TISInputSource] else { return }

        for source in sources {
            guard let idRef = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { continue }
            let id = Unmanaged<CFString>.fromOpaque(idRef).takeUnretainedValue() as String
            if id == "com.apple.keylayout.ABC" || id == "com.apple.keylayout.US" {
                TISSelectInputSource(source)
                return
            }
        }
    }
}
