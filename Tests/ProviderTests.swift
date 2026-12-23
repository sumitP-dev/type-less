import Foundation

enum ProviderTests {
    static func run() {
        baseURLNormalization()
        missingKeyIsRejected()
        multipartFormContainsFields()
        transcriptParsing()
        cleanupRequestBody()
        cleanupResponseParsing()
        friendlyErrors()
    }

    static func baseURLNormalization() {
        expectEqual(try? APIClient.normalizedBaseURL(" https://api.example.test/openai/v1/ ").absoluteString,
                    "https://api.example.test/openai/v1")
        expectEqual(try? APIClient.normalizedBaseURL("http://localhost:11434/v1").absoluteString,
                    "http://localhost:11434/v1")
        expect((try? APIClient.normalizedBaseURL("ftp://example.test")) == nil, "ftp rejected")
        expect((try? APIClient.normalizedBaseURL("not a url")) == nil, "garbage rejected")
    }

    static func missingKeyIsRejected() {
        do {
            _ = try APIClient(baseURLString: "https://api.example.test/v1", apiKey: "   ")
            expect(false, "blank key should throw")
        } catch {
            expectEqual(error as? ProviderError, .missingAPIKey)
        }
    }

    static func multipartFormContainsFields() {
        let form = TranscriptionService.makeForm(
            audio: Data("FAKEAUDIO".utf8), fileName: "clip.wav", model: "test-model", language: "en"
        )
        let body = String(decoding: form.body, as: UTF8.self)
        expect(body.contains("name=\"file\"; filename=\"clip.wav\""), "file part")
        expect(body.contains("Content-Type: audio/wav"), "wav mime")
        expect(body.contains("FAKEAUDIO"), "audio bytes")
        expect(body.contains("name=\"model\"\r\n\r\ntest-model\r\n"), "model field")
        expect(body.contains("name=\"language\"\r\n\r\nen\r\n"), "language field")
        expect(body.hasSuffix("--\(form.boundary)--\r\n"), "closing boundary")

        let noLang = TranscriptionService.makeForm(audio: Data(), fileName: "a.wav", model: "m", language: " ")
        expect(!String(decoding: noLang.body, as: UTF8.self).contains("name=\"language\""), "blank language omitted")
    }

    static func transcriptParsing() {
        expectEqual(try? TranscriptionService.parseTranscript(Data(#"{"text":"  hello there \n"}"#.utf8)), "hello there")
        expect((try? TranscriptionService.parseTranscript(Data("{}".utf8))) == nil, "missing text throws")
    }

    static func cleanupRequestBody() {
        let body = CleanupService.requestBody(model: "openai/gpt-oss-20b", rawTranscript: "um hi")
        expectEqual(body["reasoning_effort"] as? String, "low")
        expectEqual(body["include_reasoning"] as? Bool, false)
        let messages = body["messages"] as? [[String: String]]
        expectEqual(messages?.count, 2)
        expect(messages?.last?["content"]?.contains("um hi") == true, "transcript in user message")

        let other = CleanupService.requestBody(model: "llama-test", rawTranscript: "x")
        expect(other["reasoning_effort"] == nil, "no reasoning options for other models")
    }

    static func cleanupResponseParsing() {
        let json = #"{"choices":[{"message":{"role":"assistant","content":"Hi."}}]}"#
        expectEqual(try? CleanupService.parseContent(Data(json.utf8)), "Hi.")
        expect((try? CleanupService.parseContent(Data(#"{"choices":[]}"#.utf8))) == nil, "no choices throws")
    }

    static func friendlyErrors() {
        expect(APIClient.friendlyHTTPMessage(status: 401, host: "api.example.test").contains("API key"), "401")
        expect(APIClient.friendlyHTTPMessage(status: 429, host: nil).contains("rate-limiting"), "429")
    }
}
