import Foundation

public struct TextPostProcessor {
    public init() {}

    public func process(
        _ rawText: String,
        removeFillerWords: Bool,
        smartCapitalization: Bool,
        snippets: [VoiceSnippet],
        spokenCommands: Bool = true,
        characterBeforeCursor: Character? = nil
    ) -> String {
        var text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        // 1. Handle inline spoken editing / formatting commands ("scratch that", "new line", "new paragraph")
        if spokenCommands {
            text = applySpokenCommands(text)
        }

        // 2. Remove verbal filler words ("um", "uh", "er", "ah", "hmm")
        if removeFillerWords {
            text = stripFillers(from: text)
            text = deduplicateStutters(from: text)
        }

        // 3. Apply user-defined snippets / voice expansions (case-insensitive whole-phrase match)
        for snippet in snippets {
            let trigger = snippet.trigger.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trigger.isEmpty else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: trigger)
            let pattern = "(?i)(?<![\\p{L}\\p{N}])\(escaped)(?![\\p{L}\\p{N}])"
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(text.startIndex..., in: text)
                let template = NSRegularExpression.escapedTemplate(for: snippet.expansion)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
            }
        }

        // 4. Clean up whitespace and stray punctuation spacing
        text = normalizeSpacingAndPunctuation(text)

        // 5. Smart capitalization (respects mid-sentence cursor position!)
        if smartCapitalization {
            let shouldCapitalize = shouldCapitalizeStart(characterBeforeCursor: characterBeforeCursor)
            if shouldCapitalize, let first = text.first, first.isLowercase {
                text = first.uppercased() + text.dropFirst()
            }
        }

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Computes whether a leading space should be prepended before inserting at the current cursor.
    /// Eliminates glued consecutive dictations like "hello.How are you?" -> "hello. How are you?".
    public func applySmartLeadingSpace(
        to text: String,
        characterBeforeCursor: Character?,
        assumeFollowingPreviousWord: Bool
    ) -> String {
        guard !text.isEmpty else { return text }
        guard let firstChar = text.first else { return text }

        // Never prepend a space before newlines or closing/trailing punctuation
        let noSpaceBefore: Set<Character> = ["\n", "\r", " ", "\t", ".", ",", "!", "?", ";", ":", ")", "]", "}"]
        if noSpaceBefore.contains(firstChar) {
            return text
        }

        if let prev = characterBeforeCursor {
            let noSpaceAfter: Set<Character> = [" ", "\t", "\n", "\r", "(", "[", "{", "\"", "'", "`", "/", "@", "#"]
            if !noSpaceAfter.contains(prev) {
                return " " + text
            }
            return text
        }

        // For terminals (like Ghostty) where AXValue isn't readable, prepend a space
        // if the user just dictated into the same app moments ago.
        if assumeFollowingPreviousWord {
            return " " + text
        }
        return text
    }

    private func shouldCapitalizeStart(characterBeforeCursor: Character?) -> Bool {
        guard let prev = characterBeforeCursor else { return true }
        // Capitalize after sentence enders or newlines; keep natural casing mid-sentence after comma/word
        let sentenceEnders: Set<Character> = [".", "!", "?", "\n", "\r"]
        if sentenceEnders.contains(prev) { return true }
        if prev == " " || prev == "\t" {
            // Unknown preceding word before the space: default to capitalizing unless caller passed non-space
            return true
        }
        return false
    }

    private func applySpokenCommands(_ input: String) -> String {
        var s = input

        // "scratch that" / "never mind" removes the immediately preceding clause/sentence
        if let scratch = try? NSRegularExpression(pattern: "(?i)[^\\.!?\\n]*\\bscratch that\\b[\\.,!?]*\\s*") {
            s = scratch.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }

        // "new paragraph" -> double newline
        if let newPara = try? NSRegularExpression(pattern: "(?i)\\s*\\bnew paragraph\\b[\\.,]?\\s*") {
            s = newPara.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\n\n")
        }

        // "new line" -> single newline
        if let newLine = try? NSRegularExpression(pattern: "(?i)\\s*\\bnew line\\b[\\.,]?\\s*") {
            s = newLine.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\n")
        }

        return s
    }

    private func stripFillers(from input: String) -> String {
        let pattern = "(?i)(?:^|(?<=\\s))(?:u+m+|u+h+|e+r+m*|a+h+|h+m+)(?:[,\\.]+)?(?=\\s|$|[\\.,!?;:])"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let range = NSRange(input.startIndex..., in: input)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: "")
    }

    /// Removes accidental immediate word stutters like "I I think" or "the the app".
    private func deduplicateStutters(from input: String) -> String {
        let pattern = "(?i)\\b(i|the|a|an|to|we|you|it|that|this|in|on|for|is|are|and|or|but|so|just|like)\\s+\\1\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let range = NSRange(input.startIndex..., in: input)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: "$1")
    }

    private func normalizeSpacingAndPunctuation(_ input: String) -> String {
        var s = input

        if let multiSpace = try? NSRegularExpression(pattern: "[ \\t]{2,}") {
            s = multiSpace.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: " ")
        }

        if let spaceBeforePunct = try? NSRegularExpression(pattern: "[ \\t]+([,\\.;:!\\?])") {
            s = spaceBeforePunct.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1")
        }

        if let leadingPunct = try? NSRegularExpression(pattern: "^[,\\s]+") {
            s = leadingPunct.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }

        if let doubleComma = try? NSRegularExpression(pattern: ",\\s*,+") {
            s = doubleComma.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: ",")
        }

        return s
    }
}
