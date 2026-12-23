import Foundation

/// "Test key" button: asks the provider for its model list, which every OpenAI-compatible
/// server supports, costs nothing, and fails fast with a bad key.
enum KeyTester {
    enum Result: Equatable {
        case works(modelCount: Int)
        case invalidKey
        case problem(String)

        var message: String {
            switch self {
            case .works(let count) where count > 0: return "Works! The provider offers \(count) models."
            case .works: return "Works!"
            case .invalidKey: return "The provider rejected this key. Copy it again from the provider's key page."
            case .problem(let message): return message
            }
        }

        var isSuccess: Bool {
            if case .works = self { return true }
            return false
        }
    }

    static func test(baseURL: String, apiKey: String, requiresKey: Bool) async -> Result {
        do {
            let client = try APIClient(baseURLString: baseURL, apiKey: apiKey, requiresKey: requiresKey, timeout: 15)
            var request = client.request(path: "models")
            request.httpMethod = "GET"
            let data = try await client.send(request, policy: RetryPolicy(maxRetries: 0))
            return .works(modelCount: modelCount(in: data))
        } catch let error as ProviderError {
            return result(for: error)
        } catch {
            return .problem(error.localizedDescription)
        }
    }

    static func result(for error: ProviderError) -> Result {
        switch error {
        case .http(let status, _) where status == 401 || status == 403: return .invalidKey
        default: return .problem(error.localizedDescription)
        }
    }

    static func modelCount(in data: Data) -> Int {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = object["data"] as? [Any] else { return 0 }
        return models.count
    }
}
