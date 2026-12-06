import CoreFoundation
import Foundation
import os

/// A single searchable phonetic token mapped back to its 0-based character offset in the original string.
public struct PinyinToken: Equatable, Hashable, Sendable, Codable {
    public let characterOffset: Int
    public let syllable: String
    public let isHan: Bool

    public var initial: Character {
        syllable.first ?? " "
    }

    public init(characterOffset: Int, syllable: String, isHan: Bool) {
        self.characterOffset = characterOffset
        self.syllable = syllable
        self.isHan = isHan
    }
}

/// Precomputed phonetic index for a display string, enabling zero-latency Pinyin syllable and initial search.
public struct PinyinIndex: Equatable, Hashable, Sendable, Codable {
    public let source: String
    public let tokens: [PinyinToken]
    public let syllables: [String]
    public let initials: String
    public let fullPinyin: String
    public let hasHanCharacters: Bool

    public init(source: String, tokens: [PinyinToken]) {
        self.source = source
        self.tokens = tokens
        self.syllables = tokens.map(\.syllable)
        self.initials = String(tokens.map(\.initial))
        self.fullPinyin = tokens.map(\.syllable).joined()
        self.hasHanCharacters = tokens.contains { $0.isHan }
    }
}

/// Converts Chinese and mixed strings into accurate per-character Pinyin syllables using CoreFoundation's
/// word-level tokenizer paired with a compact phonetic backtracking splitter.
public enum PinyinEngine {
    /// Standard Mandarin initials (sorted longest-first for greedy prefix checks where needed).
    private static let compoundInitials: [String] = ["zh", "ch", "sh"]
    private static let singleInitials: Set<Character> = Set("bpmfdtnlgkhjqxrzcsyw")

    /// Valid finals per initial group, keeping syllable validation compact and accurate.
    private static let emptyInitialFinals: Set<String> = [
        "a", "o", "e", "ai", "ei", "ao", "ou", "an", "en", "ang", "eng", "er"
    ]
    private static let yFinals: Set<String> = [
        "a", "e", "i", "o", "u", "ao", "ou", "an", "in", "un", "ang", "ing", "ong", "ue", "uan"
    ]
    private static let wFinals: Set<String> = [
        "a", "o", "u", "ai", "ei", "an", "en", "ang", "eng"
    ]
    private static let jqxFinals: Set<String> = [
        "i", "u", "ia", "ie", "iao", "iu", "ian", "in", "iang", "ing", "iong", "ue", "uan", "un"
    ]
    private static let bpmFinals: Set<String> = [
        "a", "o", "e", "i", "u", "ai", "ei", "ao", "ou", "an", "en", "ang", "eng",
        "ie", "iao", "iu", "ian", "in", "ing"
    ]
    private static let fFinals: Set<String> = [
        "a", "o", "u", "ei", "ou", "an", "en", "ang", "eng", "iao"
    ]
    private static let dtnlFinals: Set<String> = [
        "a", "e", "i", "o", "u", "v", "ai", "ei", "ao", "ou", "an", "en", "ang", "eng", "ong",
        "ia", "ie", "iao", "iu", "ian", "in", "iang", "ing",
        "uo", "ui", "uan", "un", "ue", "ve"
    ]
    private static let gkhFinals: Set<String> = [
        "a", "e", "u", "ai", "ei", "ao", "ou", "an", "en", "ang", "eng", "ong",
        "ua", "uo", "uai", "ui", "uan", "un", "uang"
    ]
    private static let zhchshrFinals: Set<String> = [
        "a", "e", "i", "u", "ai", "ei", "ao", "ou", "an", "en", "ang", "eng", "ong",
        "ua", "uo", "uai", "ui", "uan", "un", "uang"
    ]
    private static let zcsFinals: Set<String> = [
        "a", "e", "i", "u", "ai", "ei", "ao", "ou", "an", "en", "ang", "eng", "ong",
        "uo", "ui", "uan", "un"
    ]

    private static let indexCache = OSAllocatedUnfairLock<[String: PinyinIndex]>(initialState: [:])

    /// Builds (or returns cached) `PinyinIndex` for `text`.
    public static func index(for text: String) -> PinyinIndex {
        if let cached = indexCache.withLock({ $0[text] }) {
            return cached
        }
        let chars = Array(text)
        var tokens: [PinyinToken] = []
        tokens.reserveCapacity(chars.count)

        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if isHanCharacter(ch) {
                let runStart = i
                while i < chars.count && isHanCharacter(chars[i]) {
                    i += 1
                }
                let runChars = Array(chars[runStart..<i])
                let runSyllables = transcribeHanRun(runChars)
                for (offsetInRun, syllable) in runSyllables.enumerated() where !syllable.isEmpty {
                    tokens.append(
                        PinyinToken(
                            characterOffset: runStart + offsetInRun,
                            syllable: syllable,
                            isHan: true
                        )
                    )
                }
            } else {
                let lowered = String(ch).lowercased()
                if lowered.count == 1, let scalar = lowered.unicodeScalars.first,
                   CharacterSet.alphanumerics.contains(scalar) {
                    tokens.append(
                        PinyinToken(
                            characterOffset: i,
                            syllable: lowered,
                            isHan: false
                        )
                    )
                }
                i += 1
            }
        }

        let built = PinyinIndex(source: text, tokens: tokens)
        indexCache.withLock { cache in
            if cache.count >= 4096 {
                cache.removeAll(keepingCapacity: true)
            }
            cache[text] = built
        }
        return built
    }

    /// Convenience helper returning all extracted syllables for `text`.
    public static func syllables(for text: String) -> [String] {
        index(for: text).syllables
    }

    /// Convenience helper returning the joined syllable initials for `text`.
    public static func initials(for text: String) -> String {
        index(for: text).initials
    }

    /// Returns true if `character` is a CJK Unified Ideograph (Han script).
    public static func isHanCharacter(_ character: Character) -> Bool {
        for scalar in character.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0xF900...0xFAFF).contains(v)
                || (0x20000...0x2EBEF).contains(v)
                || (0x30000...0x323AF).contains(v)
            {
                return true
            }
        }
        return false
    }

    /// Validates whether a lowercased ASCII string is a valid Mandarin Pinyin syllable.
    internal static func isValidSyllable(_ syllable: String) -> Bool {
        guard !syllable.isEmpty && syllable.count <= 6 else { return false }

        for prefix in compoundInitials where syllable.hasPrefix(prefix) {
            let finalPart = String(syllable.dropFirst(prefix.count))
            return zhchshrFinals.contains(finalPart)
        }

        guard let first = syllable.first else { return false }

        if emptyInitialFinals.contains(syllable) {
            return true
        }

        guard singleInitials.contains(first) else { return false }
        let finalPart = String(syllable.dropFirst())
        guard !finalPart.isEmpty else { return false }

        switch first {
        case "y":
            return yFinals.contains(finalPart)
        case "w":
            return wFinals.contains(finalPart)
        case "j", "q", "x":
            return jqxFinals.contains(finalPart)
        case "b", "p", "m":
            return bpmFinals.contains(finalPart)
        case "f":
            return fFinals.contains(finalPart)
        case "d", "t", "n", "l":
            return dtnlFinals.contains(finalPart)
        case "g", "k", "h":
            return gkhFinals.contains(finalPart)
        case "r":
            return zhchshrFinals.contains(finalPart)
        case "z", "c", "s":
            return zcsFinals.contains(finalPart)
        default:
            return false
        }
    }

    /// Splits a stripped Latin transcription of a multi-character Chinese word into exactly `hanCount` syllables.
    internal static func splitWordTranscription(
        _ transcription: String,
        hanCount: Int,
        hanCharacters: [Character]
    ) -> [String]? {
        guard hanCount > 0 else { return [] }

        let cleaned = stripDiacriticsAndNormalize(transcription)
        let rawSegments = cleaned.split { ch in
            ch.isWhitespace || ch == "'" || ch == "’" || ch == "-"
        }.map { segment in
            String(segment.filter { $0.isASCII && $0.isLetter })
        }.filter { !$0.isEmpty }

        guard !rawSegments.isEmpty else { return nil }

        if rawSegments.count == hanCount {
            return rawSegments
        }

        var solutions: [[String]] = []
        var current: [String] = []
        current.reserveCapacity(hanCount)

        func backtrack(segmentIndex: Int, offsetInSegment: Int, remaining: Int) {
            // Bound solution search to avoid pathological blowup on long strings
            if solutions.count >= 8 { return }

            if segmentIndex == rawSegments.count {
                if remaining == 0 {
                    solutions.append(current)
                }
                return
            }

            let segment = rawSegments[segmentIndex]
            let chars = Array(segment)

            if offsetInSegment == chars.count {
                backtrack(segmentIndex: segmentIndex + 1, offsetInSegment: 0, remaining: remaining)
                return
            }

            if remaining <= 0 { return }

            // Remaining segments each need at least 1 syllable
            let remainingSegmentsAfterCurrent = rawSegments.count - segmentIndex - 1
            let maxSyllablesFromCurrent = remaining - remainingSegmentsAfterCurrent
            if maxSyllablesFromCurrent <= 0 { return }

            let charsLeftInSegment = chars.count - offsetInSegment
            // Minimum 1 char per syllable, max 6 chars per Mandarin syllable
            let maxEnd = min(chars.count, offsetInSegment + 6)
            // Must leave enough characters if this is the last segment
            if remainingSegmentsAfterCurrent == 0 {
                if charsLeftInSegment < remaining || charsLeftInSegment > remaining * 6 {
                    return
                }
            }

            // Try longer valid syllables first (natural Pinyin tendency: e.g. "chong"+"qing", "yin"+"yue")
            for end in stride(from: maxEnd, through: offsetInSegment + 1, by: -1) {
                let candidate = String(chars[offsetInSegment..<end])
                guard isValidSyllable(candidate) else { continue }

                current.append(candidate)
                if end == chars.count {
                    backtrack(segmentIndex: segmentIndex + 1, offsetInSegment: 0, remaining: remaining - 1)
                } else {
                    backtrack(segmentIndex: segmentIndex, offsetInSegment: end, remaining: remaining - 1)
                }
                current.removeLast()
            }
        }

        backtrack(segmentIndex: 0, offsetInSegment: 0, remaining: hanCount)

        guard !solutions.isEmpty else { return nil }
        if solutions.count == 1 {
            return solutions[0]
        }

        // Disambiguate rare ambiguous words (e.g. "方案" fang+an vs "反感" fan+gan)
        // by comparing against per-character readings.
        let perCharReadings = hanCharacters.map { fallbackSyllable(for: $0) }
        var bestSolution = solutions[0]
        var bestMatches = -1
        for candidate in solutions {
            var matches = 0
            for (syl, fallback) in zip(candidate, perCharReadings) where syl == fallback {
                matches += 1
            }
            if matches > bestMatches {
                bestMatches = matches
                bestSolution = candidate
            }
        }
        return bestSolution
    }

    // MARK: - CoreFoundation Word-Level Transcription

    private static func transcribeHanRun(_ runChars: [Character]) -> [String] {
        let runString = String(runChars)
        let cfString = runString as CFString
        let cfLength = CFStringGetLength(cfString)
        let locale = Locale(identifier: "zh-Hans") as CFLocale

        guard let tokenizer = CFStringTokenizerCreate(
            kCFAllocatorDefault,
            cfString,
            CFRangeMake(0, cfLength),
            kCFStringTokenizerUnitWord,
            locale
        ) else {
            return runChars.map { fallbackSyllable(for: $0) }
        }

        // Map UTF-16 offsets in `runString` to 0-based Character indices in `runChars`.
        var utf16ToCharIndex: [Int: Int] = [:]
        utf16ToCharIndex.reserveCapacity(runChars.count + 1)
        var utf16Cursor = 0
        for (charIndex, ch) in runChars.enumerated() {
            utf16ToCharIndex[utf16Cursor] = charIndex
            utf16Cursor += ch.utf16.count
        }
        utf16ToCharIndex[utf16Cursor] = runChars.count

        var result = Array(repeating: "", count: runChars.count)

        while true {
            let tokenType = CFStringTokenizerAdvanceToNextToken(tokenizer)
            if tokenType.isEmpty {
                break
            }

            let tokenRange = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            guard let startChar = utf16ToCharIndex[tokenRange.location],
                  let endChar = utf16ToCharIndex[tokenRange.location + tokenRange.length],
                  endChar > startChar
            else {
                continue
            }

            let wordChars = Array(runChars[startChar..<endChar])
            let wordCount = wordChars.count

            if let attr = CFStringTokenizerCopyCurrentTokenAttribute(
                tokenizer,
                kCFStringTokenizerAttributeLatinTranscription
            ), let latin = attr as? String {
                if let split = splitWordTranscription(
                    latin,
                    hanCount: wordCount,
                    hanCharacters: wordChars
                ), split.count == wordCount {
                    for idx in 0..<wordCount {
                        result[startChar + idx] = split[idx]
                    }
                    continue
                }
            }

            // Fallback per-character only if word transcription was unavailable or could not be split.
            for idx in 0..<wordCount {
                result[startChar + idx] = fallbackSyllable(for: wordChars[idx])
            }
        }

        // Fill any untouched character positions (defensive fallback).
        for idx in 0..<runChars.count where result[idx].isEmpty {
            result[idx] = fallbackSyllable(for: runChars[idx])
        }

        return result
    }

    private static func fallbackSyllable(for character: Character) -> String {
        let mutable = NSMutableString(string: String(character)) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let normalized = stripDiacriticsAndNormalize(mutable as String)
        let letters = String(normalized.filter { $0.isASCII && $0.isLetter })
        return letters.isEmpty ? String(character).lowercased() : letters
    }

    private static func stripDiacriticsAndNormalize(_ input: String) -> String {
        let mutable = NSMutableString(string: input) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let raw = (mutable as String).lowercased()
        // Normalize any residual ü/ǖ/ǘ/ǚ/ǜ into ASCII "u"
        return raw.replacingOccurrences(of: "ü", with: "u")
    }
}
