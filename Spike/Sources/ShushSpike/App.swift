import AppKit
import ApplicationServices
import SwiftUI

@main
struct SpikeApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        Window("Shush Release 0 tests", id: "main") {
            TabView {
                Tab("Apps", systemImage: "macwindow") { AppsView() }
                Tab("Rewrite quality", systemImage: "text.badge.checkmark") { RewriteTestView() }
                Tab("Harper", systemImage: "textformat.abc") { HarperTestView() }
            }
            .frame(minWidth: 780, minHeight: 560)
        }
        MenuBarExtra("Shush Spike", systemImage: "testtube.2") {
            MenuContent()
        }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Spelled out: the SDK constant is a mutable global, unusable in Swift 6.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        SelectionWatcher.shared.start()
    }
}

private struct MenuContent: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("No icon here: diagnose this field") { SelectionWatcher.shared.diagnose() }
        Button("Remove underline") { UnderlineOverlay.shared.remove() }
        Button("Show test window") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Divider()
        Button("Quit") { NSApp.terminate(nil) }
    }
}

struct AppsView: View {
    @Bindable private var results = Results.shared

    var body: some View {
        VStack(alignment: .leading) {
            Text("Select text in another app, click the pencil icon, try a tone and Replace, then press ⌘Z. Apps appear here as you test them.")
            Text("Apple model: \(Rewriter.appleStatus)").foregroundStyle(.secondary)
            Text(AXIsProcessTrusted() ? "Accessibility: allowed" : "Accessibility: NOT allowed yet")
                .foregroundStyle(.secondary)
            List($results.apps) { $app in
                VStack(alignment: .leading) {
                    Text(app.name).bold()
                    Text("Selection read: \(app.selectionRead ? "yes" : "no"), icon by \(app.iconAnchor), replace: \(app.replace), underline drawn: \(app.underlineDrawn ? "yes" : "no")")
                        .font(.caption)
                    if !app.diagnosis.isEmpty { Text(app.diagnosis).font(.caption) }
                    HStack {
                        Toggle("⌘Z restored it", isOn: $app.undoWorked)
                        Toggle("Formatting kept", isOn: $app.formattingKept)
                        Toggle("Underline in place", isOn: $app.underlinePlaced)
                        Toggle("Follows scroll, move, resize", isOn: $app.underlineFollows)
                    }
                }
            }
            HStack {
                Toggle("Dictation still works as before", isOn: $results.dictationUnaffected)
                Spacer()
                Button("Copy report") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(results.report, forType: .string)
                }
            }
        }.padding()
    }
}
