import Foundation

enum ProviderError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidBaseURL
    case http(status: Int, message: String)
    case timedOut
    case offline
    case noCredit(String)
    case cannotReachHost(String)
    case emptyResponse
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "No API key yet. Open Settings and paste your Groq key."
        case .invalidBaseURL:
            return "The API base URL isn't valid. Check it in Settings."
        case .http(_, let message):
            return message
        case .timedOut:
            return "The provider took too long to answer. Try again."
        case .offline:
            return "You're offline. Connect to the internet and try again."
        case .noCredit(let host):
            return "Your account at \(host) is out of credit. Add billing or credit with the provider, then try again."
        case .cannotReachHost(let host):
            return "Couldn't reach \(host). Check the base URL, or that your local server is running."
        case .emptyResponse:
            return "The provider returned no text."
        case .malformedResponse:
            return "The provider's answer couldn't be read."
        }
    }
}

/// Minimal OpenAI-compatible HTTP helper. Pure functions are static so tests can cover them.
struct APIClient {
    let baseURL: URL
    let apiKey: String
    var session: URLSession = .shared
    var timeout: TimeInterval = 30

    /// - Parameter requiresKey: false for local or custom servers that don't check keys.
    init(
        baseURLString: String,
        apiKey: String,
        requiresKey: Bool = true,
        session: URLSession = .shared,
        timeout: TimeInterval = 30
    ) throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty || !requiresKey else { throw ProviderError.missingAPIKey }
        let url = try APIClient.normalizedBaseURL(baseURLString)
        self.baseURL = url
        self.apiKey = key
        self.session = session
        self.timeout = APIClient.effectiveTimeout(timeout, for: url)
    }

    func request(path: String) -> URLRequest {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.timeoutInterval = timeout
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    /// Sends the request, retrying brief failures (timeouts, dropped connections, 429, 5xx) per RetryPolicy.
    func send(_ request: URLRequest, policy: RetryPolicy = RetryPolicy()) async throws -> Data {
        var attempt = 0
        while true {
            do {
                return try await sendOnce(request)
            } catch let error as ProviderError {
                guard let delay = policy.delayBeforeRetry(after: error, attempt: attempt) else { throw error }
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
    }

    private func sendOnce(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw APIClient.providerError(for: error, host: baseURL.host)
        }
        guard let http = response as? HTTPURLResponse else { throw ProviderError.malformedResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw APIClient.providerError(status: http.statusCode, body: data, host: baseURL.host)
        }
        return data
    }

    // MARK: - Pure helpers

    /// Local models are often slow, especially on first load, so local servers get at least 90 seconds.
    static func effectiveTimeout(_ timeout: TimeInterval, for url: URL) -> TimeInterval {
        isLocalHost(url.host) ? max(timeout, 90) : timeout
    }

    static func isLocalHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]" || host.hasSuffix(".local")
    }

    static func normalizedBaseURL(_ raw: String) throws -> URL {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") { value.removeLast() }
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host != nil else {
            throw ProviderError.invalidBaseURL
        }
        return url
    }

    /// Maps a failed HTTP response to an error, reading the provider's error code when there is one.
    /// OpenAI answers "out of credit" with 429 too, so the body decides between that and real rate-limiting.
    static func providerError(status: Int, body: Data, host: String?) -> ProviderError {
        let name = host ?? "the provider"
        if let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let error = object["error"] as? [String: Any] {
            let markers = [error["code"], error["type"]].compactMap { $0 as? String }.map { $0.lowercased() }
            let creditCodes: Set<String> = ["insufficient_quota", "credit_balance_exhausted", "billing_hard_limit_reached"]
            if markers.contains(where: creditCodes.contains) || status == 402 {
                return .noCredit(name)
            }
        } else if status == 402 {
            return .noCredit(name)
        }
        return .http(status: status, message: friendlyHTTPMessage(status: status, host: host))
    }

    static func providerError(for error: URLError, host: String?) -> ProviderError {
        switch error.code {
        case .timedOut:
            return .timedOut
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return .offline
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return .cannotReachHost(host ?? "the provider")
        case .networkConnectionLost:
            return .http(status: -1005, message: "The connection dropped. Try again.")
        default:
            return .http(status: error.errorCode, message: "Network error: \(error.localizedDescription)")
        }
    }

    static func friendlyHTTPMessage(status: Int, host: String?) -> String {
        let provider = host ?? "the provider"
        switch status {
        case 400: return "\(provider) rejected the request (HTTP 400). Check the model name and base URL in Settings."
        case 401: return "\(provider) didn't accept the API key (HTTP 401). Check it in Settings."
        case 403: return "The key isn't allowed to use this endpoint at \(provider) (HTTP 403)."
        case 404: return "\(provider) couldn't find that endpoint or model (HTTP 404). Check Settings."
        case 413: return "The recording is too long for \(provider) (HTTP 413)."
        case 429: return "\(provider) is rate-limiting you (HTTP 429). Wait a moment and try again."
        case 500...599: return "\(provider) is having trouble (HTTP \(status)). Try again shortly."
        default: return "\(provider) returned HTTP \(status)."
        }
    }
}

/// Builds multipart/form-data bodies.
struct MultipartForm {
    let boundary: String
    private(set) var body = Data()

    init(boundary: String = "typeless-\(UUID().uuidString)") {
        self.boundary = boundary
    }

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func addField(_ name: String, _ value: String) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
        append("\(value)\r\n")
    }

    mutating func addFile(_ name: String, fileName: String, mimeType: String, data: Data) {
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(fileName)\"\r\n")
        append("Content-Type: \(mimeType)\r\n\r\n")
        body.append(data)
        append("\r\n")
    }

    mutating func finalize() {
        append("--\(boundary)--\r\n")
    }

    private mutating func append(_ string: String) {
        body.append(Data(string.utf8))
    }
}
