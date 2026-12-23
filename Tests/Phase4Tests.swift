import Foundation

enum VersionTests {
    static func run() {
        func v(_ raw: String) -> SemanticVersion? { SemanticVersion(raw) }

        expectEqual(v("1.2.3")?.description, "1.2.3")
        expectEqual(v("v1.2")?.description, "1.2.0", "leading v, padded")
        expectEqual(v("2")?.description, "2.0.0")
        expectEqual(v("1.4.0-beta.2")?.description, "1.4.0", "suffix ignored")
        expect(v("") == nil && v("latest") == nil && v("1.x") == nil && v("1..2") == nil, "junk rejected")

        expect(v("1.0.0")! < v("1.0.1")!, "patch")
        expect(v("1.9.0")! < v("1.10.0")!, "numeric, not alphabetical")
        expect(v("1.2")! == v("1.2.0")!, "padding equal")
        expect(!(v("2.0.0")! < v("1.99.99")!), "major wins")
    }
}

enum UpdateCheckTests {
    static func run() {
        func release(_ fields: [String: Any]) -> Data {
            (try? JSONSerialization.data(withJSONObject: fields)) ?? Data()
        }
        let page = "https://github.com/sumitP-dev/type-less/releases/tag/v1.1.0"

        let newer = UpdateChecker.update(
            fromReleaseJSON: release(["tag_name": "v1.1.0", "html_url": page]), currentVersion: "1.0.0")
        expectEqual(newer?.version, "1.1.0")
        expectEqual(newer?.pageURL.absoluteString, page)

        expect(UpdateChecker.update(fromReleaseJSON: release(["tag_name": "v1.0.0"]), currentVersion: "1.0.0") == nil,
               "same version: no update")
        expect(UpdateChecker.update(fromReleaseJSON: release(["tag_name": "v0.9.0"]), currentVersion: "1.0.0") == nil,
               "older: no update")
        expect(UpdateChecker.update(fromReleaseJSON: release(["tag_name": "v2.0.0", "prerelease": true]),
                                    currentVersion: "1.0.0") == nil, "pre-releases skipped")
        expect(UpdateChecker.update(fromReleaseJSON: release(["tag_name": "v2.0.0", "draft": true]),
                                    currentVersion: "1.0.0") == nil, "drafts skipped")
        expect(UpdateChecker.update(fromReleaseJSON: Data("not json".utf8), currentVersion: "1.0.0") == nil,
               "bad JSON ignored")

        // Never open a page off GitHub, or a different repository, even if the response says so.
        let evil = UpdateChecker.update(
            fromReleaseJSON: release(["tag_name": "v9.0.0", "html_url": "https://evil.example/download"]),
            currentVersion: "1.0.0")
        expectEqual(evil?.pageURL, UpdateChecker.releasesPage, "foreign host replaced")
        let otherRepo = UpdateChecker.update(
            fromReleaseJSON: release(["tag_name": "v9.0.0", "html_url": "https://github.com/someone/else/releases"]),
            currentVersion: "1.0.0")
        expectEqual(otherRepo?.pageURL, UpdateChecker.releasesPage, "other repo replaced")
    }
}

enum KeyTesterTests {
    static func run() {
        expectEqual(KeyTester.result(for: .http(status: 401, message: "bad")), .invalidKey)
        expectEqual(KeyTester.result(for: .http(status: 403, message: "bad")), .invalidKey)
        expect(!KeyTester.result(for: .offline).isSuccess, "offline is a problem")
        expectEqual(KeyTester.modelCount(in: Data(#"{"data":[{"id":"a"},{"id":"b"}]}"#.utf8)), 2)
        expectEqual(KeyTester.modelCount(in: Data("nope".utf8)), 0)
        expect(KeyTester.Result.works(modelCount: 3).isSuccess, "works")
        expect(KeyTester.Result.invalidKey.message.contains("rejected"), "explains bad key")

        expectEqual(ProviderPreset.groq.keyPageURL?.host, "console.groq.com")
        expect(ProviderPreset.local.keyPageURL == nil, "local needs no key page")
        expect(ProviderPreset.allCases.compactMap(\.keyPageURL).allSatisfy { $0.scheme == "https" }, "https only")
    }
}

enum Phase4SettingsTests {
    static func run() {
        let suite = "typeless.tests.phase4.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return expect(false, "defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }

        let fresh = AppSettings.load(from: defaults)
        expect(fresh.checkForUpdates, "update checks on by default")
        expect(!fresh.hasCompletedOnboarding, "new users see the welcome guide")

        var changed = fresh
        changed.checkForUpdates = false
        changed.hasCompletedOnboarding = true
        changed.save(to: defaults)
        let loaded = AppSettings.load(from: defaults)
        expect(!loaded.checkForUpdates, "update checks can be turned off")
        expect(loaded.hasCompletedOnboarding, "welcome guide remembered")
    }
}
