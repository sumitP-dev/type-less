import Foundation

/// A language you can dictate in. Pure data and rules, so it is unit-tested.
///
/// `code` is what's saved in settings ("" = auto-detect). `whisperCode` is what's sent to the
/// speech-to-text model (ISO-639-1), and `writingRule` tells the cleanup step which script to use.
struct SpeechLanguage: Hashable, Identifiable {
    let code: String
    let englishName: String
    /// Sent as Whisper's `language` field. nil lets Whisper detect it.
    let whisperCode: String?
    /// Extra guidance for the cleanup step, e.g. " in Devanagari script".
    let writingRule: String?
    /// Whisper is reliably accurate in this language (OpenAI's published list, error rate under 50%).
    let wellSupported: Bool

    var id: String { code }
    var isAuto: Bool { code.isEmpty }

    /// The language's name in its own language, e.g. "हिन्दी" for Hindi. Comes from macOS, so it's
    /// always spelled correctly; falls back to the English name.
    var nativeName: String {
        guard let identifier = whisperCode, !isMixed else { return englishName }
        let fullIdentifier = code.contains("-") ? code : identifier
        let locale = Locale(identifier: fullIdentifier)
        guard let name = locale.localizedString(forIdentifier: fullIdentifier), !name.isEmpty else { return englishName }
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    /// "Hindi · हिन्दी", or just "English" when both names are the same.
    var displayName: String {
        if isAuto { return englishName }
        let native = nativeName
        return native.caseInsensitiveCompare(englishName) == .orderedSame ? englishName : "\(englishName) · \(native)"
    }

    /// Mixed-language styles (Hinglish) are detected by Whisper and shaped by the cleanup step.
    var isMixed: Bool { code == SpeechLanguage.hinglish.code }

    // MARK: - The list

    static let auto = SpeechLanguage(
        code: "", englishName: "Auto-detect", whisperCode: nil, writingRule: nil, wellSupported: true)

    static let hinglish = SpeechLanguage(
        code: "hi-Latn", englishName: "Hinglish (Hindi + English, Roman letters)", whisperCode: nil,
        writingRule: nil, wellSupported: true)

    /// Every specific language, sorted by English name.
    static let languages: [SpeechLanguage] = {
        func lang(_ code: String, _ name: String, _ good: Bool = true, script: String? = nil) -> SpeechLanguage {
            SpeechLanguage(code: code, englishName: name, whisperCode: String(code.prefix(2)),
                           writingRule: script.map { " in \($0) script" }, wellSupported: good)
        }
        return [
            lang("af", "Afrikaans"), lang("ar", "Arabic", script: "Arabic"), lang("hy", "Armenian"),
            lang("as", "Assamese", false, script: "Bengali-Assamese"), lang("az", "Azerbaijani"),
            lang("be", "Belarusian"), lang("bn", "Bengali", false, script: "Bengali"), lang("bs", "Bosnian"),
            lang("bg", "Bulgarian"), lang("ca", "Catalan"),
            lang("zh", "Chinese (Simplified)", script: "Simplified Chinese"),
            lang("zh-Hant", "Chinese (Traditional)", script: "Traditional Chinese"),
            lang("hr", "Croatian"), lang("cs", "Czech"), lang("da", "Danish"), lang("nl", "Dutch"),
            lang("en", "English"), lang("et", "Estonian"), lang("fi", "Finnish"), lang("fr", "French"),
            lang("gl", "Galician"), lang("de", "German"), lang("el", "Greek", script: "Greek"),
            lang("gu", "Gujarati", false, script: "Gujarati"), lang("he", "Hebrew", script: "Hebrew"),
            lang("hi", "Hindi", script: "Devanagari"), lang("hu", "Hungarian"), lang("is", "Icelandic"),
            lang("id", "Indonesian"), lang("it", "Italian"), lang("ja", "Japanese"),
            lang("kn", "Kannada", script: "Kannada"), lang("kk", "Kazakh"), lang("ko", "Korean", script: "Hangul"),
            lang("lv", "Latvian"), lang("lt", "Lithuanian"), lang("mk", "Macedonian"), lang("ms", "Malay"),
            lang("ml", "Malayalam", false, script: "Malayalam"), lang("mi", "Māori"),
            lang("mr", "Marathi", script: "Devanagari"), lang("ne", "Nepali", script: "Devanagari"),
            lang("no", "Norwegian"), lang("fa", "Persian", script: "Persian"), lang("pl", "Polish"),
            lang("pt", "Portuguese"), lang("pa", "Punjabi", false, script: "Gurmukhi"), lang("ro", "Romanian"),
            lang("ru", "Russian"), lang("sr", "Serbian"), lang("sk", "Slovak"), lang("sl", "Slovenian"),
            lang("es", "Spanish"), lang("sw", "Swahili"), lang("sv", "Swedish"), lang("tl", "Tagalog"),
            lang("ta", "Tamil", script: "Tamil"), lang("te", "Telugu", false, script: "Telugu"),
            lang("th", "Thai", script: "Thai"), lang("tr", "Turkish"), lang("uk", "Ukrainian"),
            lang("ur", "Urdu", script: "Urdu (Perso-Arabic)"), lang("vi", "Vietnamese"), lang("cy", "Welsh")
        ].sorted { $0.englishName < $1.englishName }
    }()

    /// Everything the pickers show: Auto-detect, Hinglish, then every language.
    static let all: [SpeechLanguage] = [auto, hinglish] + languages

    /// The saved code as a language. Unknown but valid ISO codes (set with `defaults write`)
    /// are passed straight to Whisper; anything else falls back to auto-detect.
    static func resolve(_ code: String) -> SpeechLanguage {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        if let known = all.first(where: { $0.code.caseInsensitiveCompare(trimmed) == .orderedSame }) { return known }
        guard isValidCode(trimmed) else { return auto }
        let lower = trimmed.lowercased()
        let name = Locale(identifier: "en").localizedString(forLanguageCode: lower) ?? lower
        return SpeechLanguage(code: lower, englishName: name, whisperCode: lower, writingRule: nil, wellSupported: false)
    }

    /// Two or three lowercase-able letters, like "en" or "haw".
    static func isValidCode(_ code: String) -> Bool {
        (2...3).contains(code.count) && code.allSatisfy { $0.isASCII && $0.isLetter }
    }

    // MARK: - Prompts

    /// A short sample in the target style for Whisper's `prompt`. Whisper copies the style of its
    /// prompt, so a Roman-letter Hinglish sample nudges it to write Hinglish the same way.
    var whisperStyleSample: String? {
        isMixed ? "Haan, kal ki meeting 5 baje hai. Please time pe join karna, okay?" : nil
    }

    /// Extra lines for the cleanup system prompt. Empty for auto-detect.
    var cleanupInstructions: String {
        if isAuto { return "" }
        if isMixed {
            return """

            Language: the speaker mixes Hindi and English (Hinglish). Write the whole result in Roman (Latin) \
            letters, the way Hinglish is typed in chats, for example: "Kal ki meeting 5 baje hai, please join karna." \
            If the transcript contains Devanagari or Urdu script, transliterate it into Roman letters. \
            Keep English words in English. Do not translate.
            """
        }
        return """

        Language: the speaker is speaking \(englishName). Write the result in \(englishName)\(writingRule ?? ""). \
        Keep words the speaker said in another language (such as English terms or names) as they were said. \
        Do not translate.
        """
    }
}
