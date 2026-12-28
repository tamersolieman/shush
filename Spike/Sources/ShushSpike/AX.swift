import AppKit
import ApplicationServices

/// Where a selection sits. Native apps answer with character ranges; web content
/// often answers only with text markers, so both are kept.
enum SelectionAnchor {
    case range(CFTypeRef)
    case marker(CFTypeRef)

    var name: String {
        switch self {
        case .range: "range"
        case .marker: "text marker"
        }
    }
}

/// Thin wrappers over the Accessibility API.
@MainActor
enum AX {
    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    static func parameterized(_ element: AXUIElement, _ attribute: String, _ parameter: CFTypeRef) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, parameter, &result) == .success
        else { return nil }
        return result
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    static func element(_ parent: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let result = value(parent, attribute), CFGetTypeID(result) == AXUIElementGetTypeID() else { return nil }
        return (result as! AXUIElement)
    }

    static func isSettable(_ element: AXUIElement, _ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success && settable.boolValue
    }

    /// Chrome and Electron apps hide their text until a client asks for it.
    static func wakeUp(_ app: NSRunningApplication) {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
    }

    static func focusedElement(of app: NSRunningApplication) -> AXUIElement? {
        element(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute)
            ?? element(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute)
    }

    static func windowTitle(of app: NSRunningApplication) -> String {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = element(root, kAXFocusedWindowAttribute) else { return "" }
        return string(window, kAXTitleAttribute) ?? ""
    }

    static func isSecure(_ element: AXUIElement) -> Bool {
        string(element, kAXSubroleAttribute) == (kAXSecureTextFieldSubrole as String)
    }

    static func isEditable(_ element: AXUIElement) -> Bool {
        let role = string(element, kAXRoleAttribute) ?? ""
        return ["AXTextField", "AXTextArea", "AXComboBox"].contains(role)
            || isSettable(element, kAXValueAttribute)
            || isSettable(element, kAXSelectedTextAttribute)
    }

    static func selection(of element: AXUIElement) -> (text: String, anchor: SelectionAnchor)? {
        if let text = string(element, kAXSelectedTextAttribute), !text.isEmpty,
           let range = value(element, kAXSelectedTextRangeAttribute) {
            return (text, .range(range))
        }
        if let marker = value(element, "AXSelectedTextMarkerRange"),
           let text = parameterized(element, "AXStringForTextMarkerRange", marker) as? String, !text.isEmpty {
            return (text, .marker(marker))
        }
        return nil
    }

    static func selectedRange(of element: AXUIElement) -> CFRange? {
        guard let result = value(element, kAXSelectedTextRangeAttribute),
              CFGetTypeID(result) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(result as! AXValue, .cfRange, &range) else { return nil }
        return range
    }

    /// Screen rectangle of a selection, in AppKit coordinates.
    static func bounds(of element: AXUIElement, at anchor: SelectionAnchor) -> NSRect? {
        let raw: CFTypeRef?
        switch anchor {
        case .range(let range):
            raw = parameterized(element, kAXBoundsForRangeParameterizedAttribute, range)
        case .marker(let marker):
            raw = parameterized(element, "AXBoundsForTextMarkerRange", marker)
        }
        guard let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(raw as! AXValue, .cgRect, &rect), rect.height > 0, rect.width > 0 else { return nil }
        return flipped(rect)
    }

    static func frame(of element: AXUIElement) -> NSRect? {
        guard let position = value(element, kAXPositionAttribute), let size = value(element, kAXSizeAttribute),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return flipped(CGRect(origin: origin, size: extent))
    }

    /// AX counts from the top-left of the primary display, AppKit from the bottom-left.
    private static func flipped(_ rect: CGRect) -> NSRect? {
        guard let primary = NSScreen.screens.first else { return nil }
        return NSRect(x: rect.minX, y: primary.frame.height - rect.maxY, width: rect.width, height: rect.height)
    }
}
