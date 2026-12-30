import Foundation
import Testing
@testable import Shush

@Suite("Rewrite panel placement")
@MainActor
struct RewritePanelTests {
    private let visible = NSRect(x: 0, y: 0, width: 1440, height: 870)
    private let size = NSSize(width: 320, height: 200)

    @Test("A panel near an edge is moved back on screen")
    func staysOnScreen() {
        #expect(RewritePanel.keptOnScreen(NSPoint(x: -100, y: -50), size: size, visible: visible) == NSPoint(x: 8, y: 8))
        #expect(
            RewritePanel.keptOnScreen(NSPoint(x: 1400, y: 860), size: size, visible: visible)
                == NSPoint(x: 1112, y: 662))
    }

    @Test("A panel with room is left where it is")
    func leftAlone() {
        #expect(
            RewritePanel.keptOnScreen(NSPoint(x: 300, y: 300), size: size, visible: visible)
                == NSPoint(x: 300, y: 300))
    }
}
