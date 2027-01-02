import AppKit
import Observation

/// Tells the person when a newer Shush has been published. It only reads a version number
/// from the Shush website; downloading and installing stay manual.
@MainActor
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    /// The website lists the installer it currently offers for each platform.
    nonisolated static let feedURL = URL(string: "https://tamersolieman.com/apps/shush/latest.json")!
    /// Redirects to the newest DMG, whose name carries its version. Fixed here rather than
    /// read from the feed, so the feed can't send anyone elsewhere.
    nonisolated static let downloadURL = URL(string: "https://tamersolieman.com/apps/shush/download/mac")!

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
        NSWorkspace.shared.open(Self.downloadURL)
    }

    private nonisolated static func fetchPublishedVersion() async -> String? {
        let request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return publishedVersion(in: data)
    }

    /// The Mac version in the website's `latest.json`, or `nil` when it lists none.
    nonisolated static func publishedVersion(in data: Data) -> String? {
        struct Feed: Decodable {
            struct Release: Decodable { let version: String }
            struct Platforms: Decodable { let mac: Release? }
            let platforms: Platforms
        }
        guard let feed = try? JSONDecoder().decode(Feed.self, from: data),
              let mac = feed.platforms.mac
        else { return nil }
        return version(from: mac.version)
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
