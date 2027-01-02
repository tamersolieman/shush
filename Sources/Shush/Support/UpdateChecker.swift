import AppKit
import Observation

/// Tells the person when a newer Shush has been published. It only reads a version number
/// from the public repository; downloading and installing stay manual.
@MainActor
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    /// Written by `make release` next to the DMG, so the two are published together.
    nonisolated static let feedURL = URL(string: "https://raw.githubusercontent.com/tamersolieman/shush/main/versions/latest.txt")!
    /// Fixed here rather than read from the feed, so the feed can't send anyone elsewhere.
    private nonisolated static let downloadFolder = URL(string: "https://github.com/tamersolieman/shush/raw/main/versions/")!

    /// The DMG with the version in its name. Only digits and dots reach the address;
    /// anything else gets the unnumbered copy of the latest release.
    nonisolated static func downloadURL(for version: String?) -> URL {
        let numbered = version.flatMap { version in
            version.allSatisfy { "0123456789.".contains($0) } ? self.version(from: version) : nil
        }
        return downloadFolder.appendingPathComponent(numbered.map { "Shush-\($0).dmg" } ?? "Shush.dmg")
    }

    /// The newer published version, or `nil` when this copy is up to date.
    private(set) var availableVersion: String?

    @ObservationIgnored private var task: Task<Void, Never>?

    /// Checks now, then once a day. A check that fails (offline, say) is retried in an hour.
    func start() {
        guard task == nil,
              let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        else { return }

        task = Task {
            while !Task.isCancelled {
                let published = await Self.fetchPublishedVersion()
                if let published {
                    availableVersion = Self.isNewer(published, than: current) ? published : nil
                }
                try? await Task.sleep(for: .seconds(published == nil ? 3_600 : 86_400))
            }
        }
    }

    func download() {
        NSWorkspace.shared.open(Self.downloadURL(for: availableVersion))
    }

    private nonisolated static func fetchPublishedVersion() async -> String? {
        let request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let text = String(data: data, encoding: .utf8)
        else { return nil }
        return version(from: text)
    }

    /// Accepts only a dotted number such as "0.11.10", so an error page is never shown as a version.
    nonisolated static func version(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 20, components(trimmed) != nil else { return nil }
        return trimmed
    }

    /// Compares number by number, so 0.11.10 is newer than 0.11.9.
    nonisolated static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard var new = components(candidate), var old = components(current) else { return false }
        let count = max(new.count, old.count)
        new += Array(repeating: 0, count: count - new.count)
        old += Array(repeating: 0, count: count - old.count)
        return old.lexicographicallyPrecedes(new)
    }

    private nonisolated static func components(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count, numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        return numbers
    }
}
