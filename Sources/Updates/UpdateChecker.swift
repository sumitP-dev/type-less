import Foundation

/// A version like 1.2.3, compared numerically. Accepts a leading "v" and ignores suffixes like "-beta".
struct SemanticVersion: Comparable, CustomStringConvertible {
    let parts: [Int]

    init?(_ raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        let core = text.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? ""
        let numbers = core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !numbers.isEmpty, numbers.count <= 4, numbers.allSatisfy({ $0 != nil }) else { return nil }
        var parts = numbers.compactMap { $0 }
        while parts.count < 3 { parts.append(0) }
        self.parts = parts
    }

    var description: String { parts.map(String.init).joined(separator: ".") }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        let count = max(lhs.parts.count, rhs.parts.count)
        for index in 0..<count {
            let left = index < lhs.parts.count ? lhs.parts[index] : 0
            let right = index < rhs.parts.count ? rhs.parts[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    static func == (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }
}

struct AvailableUpdate: Equatable {
    let version: String
    let pageURL: URL
}

/// Asks GitHub once a day whether a newer release exists. Sends no personal data (just a plain
/// request for the latest release) and never downloads or installs anything by itself.
@MainActor
final class UpdateChecker: ObservableObject {
    nonisolated static let repository = "sumitP-dev/type-less"
    nonisolated static let releasesPage = URL(string: "https://github.com/sumitP-dev/type-less/releases")!
    private static let lastCheckKey = "lastUpdateCheck"
    private static let interval: TimeInterval = 24 * 60 * 60

    @Published private(set) var available: AvailableUpdate?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private var timer: Timer?

    /// Checks now if a day has passed, then keeps checking daily while enabled.
    func start() {
        timer?.invalidate()
        guard AppSettings.load().checkForUpdates else { return }
        let last = UserDefaults.standard.double(forKey: UpdateChecker.lastCheckKey)
        if Date().timeIntervalSince1970 - last > UpdateChecker.interval {
            Task { await check() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: UpdateChecker.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard AppSettings.load().checkForUpdates else { return }
                Task { await self?.check() }
            }
        }
    }

    /// Returns a short message for the "Check for Updates…" menu item.
    @discardableResult
    func check() async -> String {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: UpdateChecker.lastCheckKey)
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(UpdateChecker.repository)/releases/latest")!)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("type-less/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return "Couldn't check for updates." }
            if http.statusCode == 404 { return "No releases published yet." }
            guard http.statusCode == 200 else { return "Couldn't check for updates (HTTP \(http.statusCode))." }
            available = UpdateChecker.update(fromReleaseJSON: data, currentVersion: currentVersion)
            if let available { return "Version \(available.version) is available." }
            return "You're up to date (\(currentVersion))."
        } catch {
            return "Couldn't check for updates: you may be offline."
        }
    }

    /// Pure: the newer release described by GitHub's JSON, or nil if there isn't one.
    nonisolated static func update(fromReleaseJSON data: Data, currentVersion: String) -> AvailableUpdate? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String,
              object["draft"] as? Bool != true,
              object["prerelease"] as? Bool != true,
              let latest = SemanticVersion(tag),
              let current = SemanticVersion(currentVersion),
              current < latest else { return nil }
        // Only ever open pages on github.com for this repository.
        let page = (object["html_url"] as? String).flatMap(URL.init(string:))
        let safePage = page.flatMap { $0.host == "github.com" && $0.path.hasPrefix("/\(repository)/") ? $0 : nil }
        return AvailableUpdate(version: latest.description, pageURL: safePage ?? releasesPage)
    }
}
