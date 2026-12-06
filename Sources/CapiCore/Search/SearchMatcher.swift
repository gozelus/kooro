import Foundation

/// Categorizes how a search query matched an item, ordered from highest to lowest confidence.
public enum SearchMatchKind: Int, Comparable, Sendable, Codable {
    case fuzzy = 1
    case alternateName = 2
    case acronym = 3
    case pinyin = 4
    case substring = 5
    case exactPrefix = 6

    public static func < (lhs: SearchMatchKind, rhs: SearchMatchKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// The result of matching a query against a launcher item's display name, Pinyin index, or alternate names.
public struct SearchMatchResult: Equatable, Sendable {
    public let score: Double
    /// 0-based character indices into `displayName` to illuminate in Burnt Orange.
    public let matchedCharacterOffsets: IndexSet
    /// Phonetic query or alternate name explaining why the row matched (shown as muted proof subtitle).
    public let pinyinProof: String?
    public let kind: SearchMatchKind

    public init(
        score: Double,
        matchedCharacterOffsets: IndexSet,
        pinyinProof: String?,
        kind: SearchMatchKind
    ) {
        self.score = score
        self.matchedCharacterOffsets = matchedCharacterOffsets
        self.pinyinProof = pinyinProof
        self.kind = kind
    }
}

/// Pure, zero-debounce in-memory search matcher supporting direct prefix/substring, English acronyms,
/// contiguous Chinese Pinyin syllable/initial matching, alternate localized names, and fuzzy fallback.
public enum SearchMatcher {
    /// Matches `query` against `displayName`, optional `alternateNames`, and optional precomputed `PinyinIndex` tables.
    public static func match(
        query: String,
        displayName: String,
        alternateNames: [String] = [],
        pinyinIndex: PinyinIndex? = nil,
        alternatePinyinIndices: [PinyinIndex?]? = nil,
        allowFuzzy: Bool = true
    ) -> SearchMatchResult? {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return nil }

        let index = pinyinIndex ?? PinyinEngine.index(for: displayName)
        var best: SearchMatchResult?

        func consider(_ candidate: SearchMatchResult?) {
            guard let candidate else { return }
            if let current = best {
                if candidate.score > current.score
                    || (candidate.score == current.score && candidate.kind > current.kind)
                {
                    best = candidate
                }
            } else {
                best = candidate
            }
        }

        // 1. Direct prefix & contiguous substring match on displayName
        consider(matchDirectSubstring(query: trimmedQuery, in: displayName))

        // 2. Word-boundary / acronym match on displayName
        consider(matchAcronym(query: trimmedQuery, in: displayName))

        // 3. Contiguous Pinyin syllable / initial match on Han displayName
        consider(matchPinyin(query: trimmedQuery, pinyinIndex: index))

        // 4. Alternate names (e.g. "Lark" -> "飞书", "Music" -> "音乐", "WeChat" -> "微信")
        let loweredDisplay = displayName.lowercased()
        let hasPrecomputedAlternates = alternatePinyinIndices?.count == alternateNames.count
        for (idx, alt) in alternateNames.enumerated() {
            let trimmedAlt = alt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedAlt.isEmpty, trimmedAlt.lowercased() != loweredDisplay else { continue }
            let precomputedAltIndex: PinyinIndex?
            if hasPrecomputedAlternates {
                precomputedAltIndex = alternatePinyinIndices?[idx]
            } else {
                let computed = PinyinEngine.index(for: trimmedAlt)
                precomputedAltIndex = computed.hasHanCharacters ? computed : nil
            }
            if let altMatch = matchSingleTextWithoutAlternates(
                query: trimmedQuery,
                text: trimmedAlt,
                pinyinIndex: precomputedAltIndex,
                allowFuzzy: allowFuzzy
            ) {
                let scaled = SearchMatchResult(
                    score: altMatch.score * 0.94,
                    matchedCharacterOffsets: IndexSet(),
                    pinyinProof: trimmedAlt,
                    kind: .alternateName
                )
                consider(scaled)
            }
        }

        // 5. Subsequence fuzzy fallback on displayName
        if allowFuzzy {
            consider(matchFuzzySubsequence(query: trimmedQuery, in: displayName))
        }

        return best
    }

    // MARK: - Internal Single-Text Matcher (used for alternate names)

    private static func matchSingleTextWithoutAlternates(
        query: String,
        text: String,
        pinyinIndex: PinyinIndex?,
        allowFuzzy: Bool
    ) -> SearchMatchResult? {
        var best: SearchMatchResult?
        func consider(_ candidate: SearchMatchResult?) {
            guard let candidate else { return }
            if best == nil || candidate.score > best!.score {
                best = candidate
            }
        }
        consider(matchDirectSubstring(query: query, in: text))
        consider(matchAcronym(query: query, in: text))
        if let pinyinIndex, pinyinIndex.hasHanCharacters {
            consider(matchPinyin(query: query, pinyinIndex: pinyinIndex))
        }
        if allowFuzzy {
            consider(matchFuzzySubsequence(query: query, in: text))
        }
        return best
    }

    // MARK: - 1. Exact Prefix & Contiguous Substring

    private static func matchDirectSubstring(query: String, in text: String) -> SearchMatchResult? {
        let foldedText = foldedCharacters(of: text)
        let queryChars = Array(query.lowercased())
        guard !queryChars.isEmpty, queryChars.count <= foldedText.count else { return nil }

        let totalChars = Array(text).count
        let boundarySet = wordBoundaryOffsets(of: text)

        var bestMatch: SearchMatchResult?

        for start in 0...(foldedText.count - queryChars.count) {
            var matched = true
            for offset in 0..<queryChars.count {
                if foldedText[start + offset].char != queryChars[offset] {
                    matched = false
                    break
                }
            }
            guard matched else { continue }

            var offsets = IndexSet()
            for offset in 0..<queryChars.count {
                offsets.insert(foldedText[start + offset].originalIndex)
            }

            let coverage = Double(offsets.count) / Double(max(1, totalChars))
            let origStart = foldedText[start].originalIndex
            let score: Double
            let kind: SearchMatchKind

            if origStart == 0 {
                kind = .exactPrefix
                if offsets.count == totalChars {
                    score = 1200.0
                } else {
                    score = 1000.0 + 180.0 * coverage
                }
            } else if boundarySet.contains(origStart) {
                kind = .substring
                score = 860.0 + 100.0 * coverage - Double(origStart) * 1.5
            } else {
                kind = .substring
                score = 760.0 + 80.0 * coverage - Double(origStart) * 1.5
            }

            let candidate = SearchMatchResult(
                score: score,
                matchedCharacterOffsets: offsets,
                pinyinProof: nil,
                kind: kind
            )
            if bestMatch == nil || candidate.score > bestMatch!.score {
                bestMatch = candidate
            }

            // Prefix at offset 0 is strictly optimal for direct substring
            if origStart == 0 {
                break
            }
        }

        return bestMatch
    }

    // MARK: - 2. Word-Boundary / Acronym Match

    private struct WordSpan {
        let chars: [(originalIndex: Int, char: Character)]
    }

    private static func matchAcronym(query: String, in text: String) -> SearchMatchResult? {
        let compactQuery = Array(query.lowercased().filter { !$0.isWhitespace })
        guard compactQuery.count >= 2 else { return nil }

        let words = extractWordSpans(from: text)
        guard words.count >= 2 else { return nil }

        let totalChars = Array(text).count
        var bestResult: SearchMatchResult?

        for startWord in 0..<words.count {
            var bestLocalOffsets: [Int]?
            var bestWordsUsed = 0
            var bestInitialOnlyCount = 0

            func search(
                wordIndex: Int,
                queryIndex: Int,
                currentOffsets: inout [Int],
                wordsUsed: Int,
                initialOnlyCount: Int
            ) {
                if queryIndex == compactQuery.count {
                    guard wordsUsed >= 2 else { return }
                    // Prefer matching more words (e.g. V-S-C over V-S-something), then shorter span
                    if bestLocalOffsets == nil
                        || wordsUsed > bestWordsUsed
                        || (wordsUsed == bestWordsUsed && initialOnlyCount > bestInitialOnlyCount)
                    {
                        bestLocalOffsets = currentOffsets
                        bestWordsUsed = wordsUsed
                        bestInitialOnlyCount = initialOnlyCount
                    }
                    return
                }

                guard wordIndex < words.count else { return }
                let word = words[wordIndex]
                let remainingQuery = compactQuery.count - queryIndex
                let maxTake = min(word.chars.count, remainingQuery)

                // Match a non-empty prefix of `word` (length 1...maxTake)
                var matchedLen = 0
                while matchedLen < maxTake
                    && word.chars[matchedLen].char == compactQuery[queryIndex + matchedLen]
                {
                    matchedLen += 1
                }
                guard matchedLen > 0 else { return }

                // Try initial-only (1 char) first to encourage multi-word acronym matches like "vsc",
                // then longer prefixes like "vscode".
                for take in 1...matchedLen {
                    for k in 0..<take {
                        currentOffsets.append(word.chars[k].originalIndex)
                    }
                    search(
                        wordIndex: wordIndex + 1,
                        queryIndex: queryIndex + take,
                        currentOffsets: &currentOffsets,
                        wordsUsed: wordsUsed + 1,
                        initialOnlyCount: initialOnlyCount + (take == 1 ? 1 : 0)
                    )
                    currentOffsets.removeLast(take)
                }
            }

            var scratch: [Int] = []
            scratch.reserveCapacity(compactQuery.count)
            search(
                wordIndex: startWord,
                queryIndex: 0,
                currentOffsets: &scratch,
                wordsUsed: 0,
                initialOnlyCount: 0
            )

            if let offsetsArray = bestLocalOffsets {
                let offsets = IndexSet(offsetsArray)
                let wordCoverage = Double(bestWordsUsed) / Double(words.count)
                let charCoverage = Double(offsets.count) / Double(max(1, totalChars))
                let base = startWord == 0 ? 840.0 : max(680.0, 730.0 - Double(startWord) * 15.0)
                let fullWordSpanBonus = (startWord == 0 && bestWordsUsed == words.count) ? 45.0 : 0.0
                let score = base + fullWordSpanBonus + 60.0 * wordCoverage + 25.0 * charCoverage

                let candidate = SearchMatchResult(
                    score: score,
                    matchedCharacterOffsets: offsets,
                    pinyinProof: nil,
                    kind: .acronym
                )
                if bestResult == nil || candidate.score > bestResult!.score {
                    bestResult = candidate
                }
            }
        }

        return bestResult
    }

    // MARK: - 3. Contiguous Pinyin Syllable & Initial Match

    private static func matchPinyin(
        query: String,
        pinyinIndex: PinyinIndex
    ) -> SearchMatchResult? {
        guard pinyinIndex.hasHanCharacters else { return nil }

        let compact = query.lowercased().filter { !$0.isWhitespace }
        guard !compact.isEmpty, compact.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return nil
        }

        let queryChars = Array(compact)
        let tokens = pinyinIndex.tokens
        guard !tokens.isEmpty else { return nil }

        var bestResult: SearchMatchResult?

        for startIdx in 0..<tokens.count {
            var bestTokenRange: Range<Int>?
            var bestFullSyllableCount = -1
            var bestMatchedSyllableChars = 0

            func dfs(
                tokenIdx: Int,
                queryIdx: Int,
                fullSyllables: Int,
                matchedSyllableChars: Int,
                hasMatchedHan: Bool
            ) {
                if queryIdx == queryChars.count {
                    guard hasMatchedHan else { return }
                    let range = startIdx..<tokenIdx
                    let isBetter: Bool
                    if let existing = bestTokenRange {
                        if fullSyllables != bestFullSyllableCount {
                            isBetter = fullSyllables > bestFullSyllableCount
                        } else {
                            isBetter = range.count > existing.count
                        }
                    } else {
                        isBetter = true
                    }
                    if isBetter {
                        bestTokenRange = range
                        bestFullSyllableCount = fullSyllables
                        bestMatchedSyllableChars = matchedSyllableChars
                    }
                    return
                }

                guard tokenIdx < tokens.count else { return }
                let token = tokens[tokenIdx]
                let syllableChars = Array(token.syllable)
                let remaining = queryChars.count - queryIdx

                // Check longest prefix match between remaining query and this token's syllable
                // (supporting 'v' <-> 'u' equivalence in "lv"/"lu" and "nv"/"nu" syllables).
                var prefixLen = 0
                let maxCheck = min(remaining, syllableChars.count)
                while prefixLen < maxCheck {
                    let qc = queryChars[queryIdx + prefixLen]
                    let sc = syllableChars[prefixLen]
                    let uvAlias = prefixLen == 1
                        && (syllableChars[0] == "l" || syllableChars[0] == "n")
                        && ((qc == "v" && sc == "u") || (qc == "u" && sc == "v"))
                    if qc == sc || uvAlias {
                        prefixLen += 1
                    } else {
                        break
                    }
                }

                guard prefixLen > 0 else { return }
                let nextHasHan = hasMatchedHan || token.isHan

                // Option A: Consume entire syllable (can continue to next token or finish)
                if prefixLen == syllableChars.count {
                    dfs(
                        tokenIdx: tokenIdx + 1,
                        queryIdx: queryIdx + syllableChars.count,
                        fullSyllables: fullSyllables + 1,
                        matchedSyllableChars: matchedSyllableChars + syllableChars.count,
                        hasMatchedHan: nextHasHan
                    )
                }

                // Option B: Consume entire remaining query as a partial prefix on the LAST matched token
                if remaining < syllableChars.count && prefixLen == remaining {
                    dfs(
                        tokenIdx: tokenIdx + 1,
                        queryIdx: queryChars.count,
                        fullSyllables: fullSyllables,
                        matchedSyllableChars: matchedSyllableChars + syllableChars.count,
                        hasMatchedHan: nextHasHan
                    )
                }

                // Option C: Consume just the 1-character initial and continue to next token
                if syllableChars.count > 1 && remaining > 1 {
                    dfs(
                        tokenIdx: tokenIdx + 1,
                        queryIdx: queryIdx + 1,
                        fullSyllables: fullSyllables,
                        matchedSyllableChars: matchedSyllableChars + syllableChars.count,
                        hasMatchedHan: nextHasHan
                    )
                }
            }

            dfs(
                tokenIdx: startIdx,
                queryIdx: 0,
                fullSyllables: 0,
                matchedSyllableChars: 0,
                hasMatchedHan: false
            )

            if let range = bestTokenRange {
                var offsets = IndexSet()
                for idx in range {
                    offsets.insert(tokens[idx].characterOffset)
                }

                let tokenCoverage = Double(range.count) / Double(tokens.count)
                let phoneticDensity = Double(queryChars.count) / Double(max(1, bestMatchedSyllableChars))
                let fullRatio = Double(bestFullSyllableCount) / Double(max(1, range.count))

                let base: Double = startIdx == 0 ? 910.0 : max(700.0, 780.0 - Double(startIdx) * 12.0)
                let score = base + 80.0 * tokenCoverage + 50.0 * fullRatio + 30.0 * phoneticDensity

                let candidate = SearchMatchResult(
                    score: score,
                    matchedCharacterOffsets: offsets,
                    pinyinProof: query,
                    kind: .pinyin
                )
                if bestResult == nil || candidate.score > bestResult!.score {
                    bestResult = candidate
                }
            }
        }

        return bestResult
    }

    // MARK: - 4. Subsequence Fuzzy Fallback (DP)

    private static func matchFuzzySubsequence(query: String, in text: String) -> SearchMatchResult? {
        let queryChars = Array(query.lowercased().filter { !$0.isWhitespace })
        let foldedText = foldedCharacters(of: text)
        let m = queryChars.count
        let n = foldedText.count

        guard m > 0, m <= n else { return nil }
        // Guard against extremely long strings for DP allocation
        guard m <= 64, n <= 256 else {
            return matchFuzzyGreedy(queryChars: queryChars, foldedText: foldedText)
        }

        let boundaries = wordBoundaryOffsets(of: text)
        let negInf = -1_000_000.0

        // dp[i][j] = best alignment score matching query[0...i] ending exactly at foldedText[j]
        var dp = Array(repeating: Array(repeating: negInf, count: n), count: m)
        var prev = Array(repeating: Array(repeating: -1, count: n), count: m)

        for j in 0..<n where foldedText[j].char == queryChars[0] {
            let orig = foldedText[j].originalIndex
            var s = 0.0
            if orig == 0 { s += 20.0 }
            if boundaries.contains(orig) { s += 16.0 }
            s -= Double(j) * 1.5
            dp[0][j] = s
        }

        if m > 1 {
            for i in 1..<m {
                for j in i..<n where foldedText[j].char == queryChars[i] {
                    let orig = foldedText[j].originalIndex
                    let boundaryBonus = boundaries.contains(orig) ? 16.0 : 0.0

                    var bestScore = negInf
                    var bestK = -1
                    for k in (i - 1)..<j {
                        let prevScore = dp[i - 1][k]
                        guard prevScore > negInf / 2 else { continue }
                        let gap = j - k - 1
                        let transition: Double
                        if gap == 0 {
                            transition = 24.0 + boundaryBonus
                        } else {
                            transition = boundaryBonus - min(20.0, Double(gap) * 3.0)
                        }
                        let candidate = prevScore + transition
                        if candidate > bestScore {
                            bestScore = candidate
                            bestK = k
                        }
                    }

                    if bestK >= 0 {
                        dp[i][j] = bestScore
                        prev[i][j] = bestK
                    }
                }
            }
        }

        var bestEnd = -1
        var bestAlignment = negInf
        for j in (m - 1)..<n where dp[m - 1][j] > bestAlignment {
            bestAlignment = dp[m - 1][j]
            bestEnd = j
        }

        guard bestEnd >= 0 else { return nil }

        var offsets = IndexSet()
        var cursor = bestEnd
        for i in stride(from: m - 1, through: 0, by: -1) {
            offsets.insert(foldedText[cursor].originalIndex)
            cursor = prev[i][cursor]
        }

        let coverage = Double(m) / Double(max(1, n))
        let maxPossibleAlignment = 36.0 + Double(max(0, m - 1)) * 40.0
        let normalizedAlignment = max(0.0, min(1.0, (bestAlignment + 40.0) / (maxPossibleAlignment + 40.0)))
        let score = 400.0 + 220.0 * normalizedAlignment + 60.0 * coverage

        return SearchMatchResult(
            score: score,
            matchedCharacterOffsets: offsets,
            pinyinProof: nil,
            kind: .fuzzy
        )
    }

    private static func matchFuzzyGreedy(
        queryChars: [Character],
        foldedText: [(originalIndex: Int, char: Character)]
    ) -> SearchMatchResult? {
        var offsets = IndexSet()
        var qi = 0
        for item in foldedText {
            if item.char == queryChars[qi] {
                offsets.insert(item.originalIndex)
                qi += 1
                if qi == queryChars.count { break }
            }
        }
        guard qi == queryChars.count else { return nil }
        return SearchMatchResult(
            score: 420.0,
            matchedCharacterOffsets: offsets,
            pinyinProof: nil,
            kind: .fuzzy
        )
    }

    // MARK: - Character & Word Boundary Helpers

    private static func foldedCharacters(of text: String) -> [(originalIndex: Int, char: Character)] {
        var result: [(Int, Character)] = []
        let chars = Array(text)
        result.reserveCapacity(chars.count)
        for (idx, ch) in chars.enumerated() {
            for lower in String(ch).lowercased() {
                result.append((idx, lower))
            }
        }
        return result
    }

    private static func wordBoundaryOffsets(of text: String) -> Set<Int> {
        let chars = Array(text)
        var boundaries: Set<Int> = []
        for idx in 0..<chars.count {
            let ch = chars[idx]
            if idx == 0 {
                if !isWordSeparator(ch) {
                    boundaries.insert(0)
                }
                continue
            }
            let prev = chars[idx - 1]
            if isWordSeparator(prev) && !isWordSeparator(ch) {
                boundaries.insert(idx)
            } else if (prev.isLowercase || prev.isNumber) && ch.isUppercase {
                boundaries.insert(idx)
            }
        }
        return boundaries
    }

    private static func extractWordSpans(from text: String) -> [WordSpan] {
        let chars = Array(text)
        let boundaries = wordBoundaryOffsets(of: text)
        var spans: [WordSpan] = []
        var current: [(Int, Character)] = []

        for (idx, ch) in chars.enumerated() {
            if isWordSeparator(ch) {
                if !current.isEmpty {
                    spans.append(WordSpan(chars: current))
                    current.removeAll(keepingCapacity: true)
                }
                continue
            }
            if boundaries.contains(idx) && !current.isEmpty {
                spans.append(WordSpan(chars: current))
                current.removeAll(keepingCapacity: true)
            }
            for lower in String(ch).lowercased() {
                current.append((idx, lower))
            }
        }
        if !current.isEmpty {
            spans.append(WordSpan(chars: current))
        }
        return spans
    }

    private static func isWordSeparator(_ ch: Character) -> Bool {
        ch.isWhitespace || ch == "-" || ch == "_" || ch == "." || ch == "/" || ch == "(" || ch == ")"
    }
}
