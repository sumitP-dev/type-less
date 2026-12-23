import Foundation

/// Speech-to-text through an OpenAI-compatible /audio/transcriptions endpoint (Groq Whisper by default).
struct TranscriptionService {
    let client: APIClient
    let model: String
    var language: String = ""
    var vocabulary: [String] = []
    /// A short sample of the expected writing style (Hinglish), sent ahead of the vocabulary.
    var styleSample: String?

    func transcribe(fileURL: URL) async throws -> String {
        let audio = try Data(contentsOf: fileURL)
        var request = client.request(path: "audio/transcriptions")
        request.httpMethod = "POST"
        let form = TranscriptionService.makeForm(
            audio: audio,
            fileName: fileURL.lastPathComponent,
            model: model,
            language: language,
            vocabulary: vocabulary,
            styleSample: styleSample
        )
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.body
        let data = try await client.send(request)
        return try TranscriptionService.parseTranscript(data)
    }

    static func makeForm(
        audio: Data, fileName: String, model: String, language: String, vocabulary: [String] = [],
        styleSample: String? = nil
    ) -> MultipartForm {
        var form = MultipartForm()
        form.addFile("file", fileName: fileName, mimeType: mimeType(for: fileName), data: audio)
        form.addField("model", model)
        form.addField("response_format", "json")
        form.addField("temperature", "0")
        let lang = language.trimmingCharacters(in: .whitespacesAndNewlines)
        if !lang.isEmpty { form.addField("language", lang) }
        let prompt = [styleSample, VocabularyPrompt.whisperPrompt(for: vocabulary)].compactMap { $0 }.joined(separator: " ")
        if !prompt.isEmpty { form.addField("prompt", prompt) }
        form.finalize()
        return form
    }

    static func mimeType(for fileName: String) -> String {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "wav": return "audio/wav"
        case "m4a": return "audio/mp4"
        case "mp3": return "audio/mpeg"
        case "webm": return "audio/webm"
        default: return "application/octet-stream"
        }
    }

    static func parseTranscript(_ data: Data) throws -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = object["text"] as? String else {
            throw ProviderError.malformedResponse
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
