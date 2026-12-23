import Foundation

enum LanguageTests {
    static func run() {
        let all = SpeechLanguage.all
        expect(SpeechLanguage.languages.count >= 60, "60+ languages")
        expectEqual(Set(all.map(\.code)).count, all.count, "codes unique")
        expect(SpeechLanguage.languages.allSatisfy { $0.whisperCode?.count == 2 }, "Whisper gets ISO-639-1 codes")
        expect(all.allSatisfy { !$0.displayName.isEmpty && !$0.nativeName.isEmpty }, "every language has a name")
        let names = SpeechLanguage.languages.map(\.englishName)
        expectEqual(names, names.sorted(), "sorted by English name")
        for code in ["hi", "bn", "ta", "te", "mr", "gu", "kn", "ml", "pa", "ur", "ne", "as"] {
            expect(SpeechLanguage.languages.contains { $0.code == code }, "Indian language \(code) included")
        }

        // Resolving saved codes
        expect(SpeechLanguage.resolve("").isAuto, "blank is auto")
        expectEqual(SpeechLanguage.resolve("hi").englishName, "Hindi")
        expectEqual(SpeechLanguage.resolve(" HI ").code, "hi", "trimmed, case-insensitive")
        expectEqual(SpeechLanguage.resolve("zh-Hant").whisperCode, "zh", "Traditional Chinese uses zh")
        expectEqual(SpeechLanguage.resolve("haw").whisperCode, "haw", "other valid codes pass through")
        expect(SpeechLanguage.resolve("english please").isAuto, "junk falls back to auto")
        expect(SpeechLanguage.resolve("e1").isAuto, "digits rejected")

        // Native names come from macOS
        expectEqual(SpeechLanguage.resolve("hi").nativeName, "हिन्दी")
        expect(SpeechLanguage.resolve("en").displayName == "English", "no duplicate name for English")
        expect(SpeechLanguage.resolve("ta").displayName.contains("·"), "shows both names")

        // Hinglish: auto-detected by Whisper, Roman letters enforced by cleanup
        let hinglish = SpeechLanguage.resolve("hi-Latn")
        expect(hinglish.isMixed && hinglish.whisperCode == nil, "Hinglish lets Whisper detect")
        expect(hinglish.whisperStyleSample != nil, "Hinglish style sample")
        expect(hinglish.cleanupInstructions.contains("Roman"), "Hinglish written in Roman letters")
        expect(SpeechLanguage.resolve("hi").whisperStyleSample == nil, "no sample for plain Hindi")

        // Cleanup prompts
        expectEqual(SpeechLanguage.auto.cleanupInstructions, "", "auto adds nothing")
        let hindi = SpeechLanguage.resolve("hi").cleanupInstructions
        expect(hindi.contains("Hindi") && hindi.contains("Devanagari") && hindi.contains("Do not translate"), "Hindi rules")
        expect(SpeechLanguage.resolve("pa").cleanupInstructions.contains("Gurmukhi"), "Punjabi script")
        expect(SpeechLanguage.resolve("ur").cleanupInstructions.contains("Urdu"), "Urdu script")

        let body = CleanupService.requestBody(model: "m", rawTranscript: "x", language: SpeechLanguage.resolve("hi"))
        let system = ((body["messages"] as? [[String: Any]])?.first?["content"] as? String) ?? ""
        expect(system.contains("Devanagari"), "language reaches the cleanup request")

        // Whisper form
        func formText(language: String, sample: String?, vocabulary: [String] = []) -> String {
            let form = TranscriptionService.makeForm(audio: Data(), fileName: "a.wav", model: "w",
                                                     language: language, vocabulary: vocabulary, styleSample: sample)
            return String(decoding: form.body, as: UTF8.self)
        }
        expect(formText(language: "hi", sample: nil).contains("name=\"language\"\r\n\r\nhi"), "language field sent")
        expect(!formText(language: "", sample: nil).contains("name=\"language\""), "auto sends no language")
        let mixed = formText(language: "", sample: hinglish.whisperStyleSample, vocabulary: ["Zara"])
        expect(mixed.contains("Haan, kal") && mixed.contains("Zara."), "style sample and vocabulary both in prompt")
    }
}
