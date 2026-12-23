import Foundation

/// Turns the custom vocabulary into hints for the two provider calls. Pure, so it is unit-tested.
enum VocabularyPrompt {
    /// Whisper reads at most ~224 tokens of prompt; stay well under that.
    static let maxWhisperPromptCharacters = 600

    /// Whisper `prompt` field: a plain list of spellings biases recognition toward them.
    /// Returns nil when there is no vocabulary.
    static func whisperPrompt(for words: [String]) -> String? {
        guard !words.isEmpty else { return nil }
        var result = ""
        for word in words {
            let next = result.isEmpty ? word : result + ", " + word
            guard next.count <= maxWhisperPromptCharacters else { break }
            result = next
        }
        return result.isEmpty ? nil : result + "."
    }

    /// Extra lines for the cleanup system prompt. Empty when there is no vocabulary.
    static func cleanupInstructions(for words: [String]) -> String {
        guard !words.isEmpty else { return "" }
        let list = words.map { "- \($0)" }.joined(separator: "\n")
        return """

        Custom vocabulary (exact spellings the speaker uses):
        \(list)
        When the transcript contains a word that sounds like or is a close misspelling of one of these, use the exact spelling above. Never insert vocabulary words the speaker did not say.
        """
    }
}
