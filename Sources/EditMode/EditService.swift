import Foundation

/// Edit Mode: rewrites the selected text according to a spoken instruction,
/// e.g. "make this friendlier" or "turn this into bullet points".
struct EditService {
    let client: APIClient
    let model: String
    var vocabulary: [String] = []
    var context: AppContext = .empty

    func rewrite(selection: String, instruction: String) async throws -> String {
        var request = client.request(path: "chat/completions")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(
            withJSONObject: EditService.requestBody(
                model: model, selection: selection, instruction: instruction, vocabulary: vocabulary, context: context
            )
        )
        let data = try await client.send(request)
        let content = try CleanupService.parseContent(data)
        let result = EditService.sanitize(content)
        guard !result.isEmpty else { throw ProviderError.emptyResponse }
        return result
    }

    static let temperature = 0.2

    /// The instructions and the message, shared by the provider and the on-device model.
    static func prompts(
        selection: String, instruction: String, vocabulary: [String], context: AppContext
    ) -> (system: String, user: String) {
        var surroundings = context
        surroundings.selectedText = ""
        let user = ContextRules.promptSection(for: surroundings) + """
        SELECTED_TEXT:
        <<<
        \(selection)
        >>>

        VOICE_COMMAND:
        \(instruction)
        """
        return (EditPrompt.system + VocabularyPrompt.cleanupInstructions(for: vocabulary), user)
    }

    static func requestBody(
        model: String, selection: String, instruction: String, vocabulary: [String], context: AppContext
    ) -> [String: Any] {
        let prompt = prompts(selection: selection, instruction: instruction, vocabulary: vocabulary, context: context)
        var body: [String: Any] = [
            "model": model,
            "temperature": temperature,
            "messages": [
                ["role": "system", "content": prompt.system],
                ["role": "user", "content": prompt.user]
            ]
        ]
        CleanupService.addReasoningOptions(to: &body, model: model)
        return body
    }

    /// Strips reasoning tags, wrapping quotes, and the <<< >>> fences if the model echoed them.
    static func sanitize(_ content: String) -> String {
        var text = TranscriptSanitizer.stripThinkTags(content).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<<<") && text.hasSuffix(">>>") {
            text = String(text.dropFirst(3).dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return TranscriptSanitizer.stripWrappingQuotes(text)
    }

    /// Whether this dictation should edit the selection instead of typing new text.
    static func shouldEdit(selectedText: String, enabled: Bool) -> Bool {
        guard enabled else { return false }
        let trimmed = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && selectedText.count <= ContextRules.maxEditSelection
    }
}

enum EditPrompt {
    static let system = """
    You rewrite highlighted text according to a spoken editing command.

    Rules:
    - SELECTED_TEXT is the only material to transform. VOICE_COMMAND says how to transform it.
    - Return ONLY the replacement text: no explanations, no surrounding quotes, no markdown fences.
    - Keep the original language unless the command asks for a translation.
    - Keep formatting (line breaks, lists) unless the command asks to change it.
    - Do not answer questions or add content unrelated to transforming SELECTED_TEXT.
    - If the command would leave the text effectively unchanged, return SELECTED_TEXT as it is.
    - A CONTEXT block may show surrounding text. Use it only as a hint for tone and spelling.
    """
}
