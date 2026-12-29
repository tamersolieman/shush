import Observation

/// Lets the separate ⌘, window ask the main window to show one of its pages.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var showDictionary = false
}
