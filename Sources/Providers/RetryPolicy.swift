import Foundation

/// Decides whether a failed provider call is worth one more try. Pure, so it is unit-tested.
///
/// Retried: dropped connections, rate limits (429) and server errors (5xx); these usually pass quickly.
/// Not retried: timeouts (the user already waited the full timeout), bad keys, bad URLs, offline.
struct RetryPolicy {
    var maxRetries: Int = 1
    var serverErrorDelay: TimeInterval = 0.6
    var rateLimitDelay: TimeInterval = 1.5

    /// Seconds to wait before retrying, or nil to give up.
    func delayBeforeRetry(after error: ProviderError, attempt: Int) -> TimeInterval? {
        guard attempt < maxRetries else { return nil }
        guard case .http(let status, _) = error else { return nil }
        switch status {
        case 429: return rateLimitDelay
        case 500...599, -1005: return serverErrorDelay
        default: return nil
        }
    }
}
