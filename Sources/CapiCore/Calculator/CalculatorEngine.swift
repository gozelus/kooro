import Foundation

/// Structured evaluation result returned by ``CalculatorEngine``.
public struct CalculatorResult: Equatable, Sendable {
    public let formattedValue: String
    public let copyValue: String
    public let normalizedExpression: String
    public let categoryBadge: String
    public let subtitle: String

    public init(
        formattedValue: String,
        copyValue: String,
        normalizedExpression: String,
        categoryBadge: String,
        subtitle: String
    ) {
        self.formattedValue = formattedValue
        self.copyValue = copyValue
        self.normalizedExpression = normalizedExpression
        self.categoryBadge = categoryBadge
        self.subtitle = subtitle
    }
}

/// Offline expression evaluator supporting math, percentages, programmer radix
/// conversions, unit conversions, Unix timestamps, world timezones, and relative dates.
///
/// Digital storage unit conversions use binary base-1024 increments
/// (`1 KB = 1024 B`, `1 MB = 1024 KB`, `1 GB = 1024 MB`, `1 TB = 1024 GB`).
public enum CalculatorEngine {
    public static func evaluate(_ rawQuery: String, now: Date = Date()) -> CalculatorResult? {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }

        // 1. Bare 10-digit (seconds) or 13-digit (milliseconds) Unix timestamps
        if let timestamp = TimestampEvaluator.evaluate(query) {
            return timestamp
        }

        // 2. Timezone queries ("now in tokyo", "now in nyc", ...)
        if let timezone = TimeAndDateEvaluator.evaluateTimezone(query, now: now) {
            return timezone
        }

        // 3. Relative date arithmetic ("now + 14d", "today + 3w", "now - 6h", ...)
        if let relativeDate = TimeAndDateEvaluator.evaluateRelativeDate(query, now: now) {
            return relativeDate
        }

        // 4. Programmer radix conversions ("0xff20 to dec", "255 to hex", "42 in bin", ...)
        if let radix = RadixEvaluator.evaluate(query) {
            return radix
        }

        // 5. Offline unit conversions ("100 c to f", "1 gb to mb", "25摄氏度 to 华氏度", ...)
        if let unit = UnitEvaluator.evaluate(query) {
            return unit
        }

        // 6. Mathematical & percentage expressions
        if let math = MathEvaluator.evaluate(query) {
            return math
        }

        return nil
    }
}

// MARK: - Number Formatting

private enum NumberFormat {
    private static let maxExactDoubleInteger: Double = 9_007_199_254_740_992 // 2^53

    struct FormattedPair: Sendable {
        let formatted: String
        let copy: String
    }

    static func format(_ value: Double) -> FormattedPair? {
        guard value.isFinite else { return nil }

        if value == 0 {
            return FormattedPair(formatted: "0", copy: "0")
        }

        // Fast path for exact / near-exact integers within 53-bit Double precision
        if abs(value) <= maxExactDoubleInteger {
            let rounded = value.rounded()
            let tolerance = 1e-13 * max(1.0, abs(value))
            if abs(value - rounded) <= tolerance {
                let intValue = Int64(rounded)
                if intValue == 0 {
                    return FormattedPair(formatted: "0", copy: "0")
                }
                let copy = String(intValue)
                let formatted = insertThousandsSeparators(copy)
                return FormattedPair(formatted: formatted, copy: copy)
            }
        }

        // Scientific notation for very large or very small magnitudes
        if abs(value) >= 1e15 || abs(value) < 1e-9 {
            let sci = formatScientific(value)
            return FormattedPair(formatted: sci, copy: sci)
        }

        // Fixed-decimal expansion from 12 significant digits to eliminate IEEE-754 noise
        let copy = expandFixedDecimal(value)
        let formatted = insertThousandsSeparators(copy)
        return FormattedPair(formatted: formatted, copy: copy)
    }

    static func formatUnsignedInteger(_ value: UInt64) -> FormattedPair {
        let copy = String(value)
        return FormattedPair(formatted: insertThousandsSeparators(copy), copy: copy)
    }

    private static func formatScientific(_ value: Double) -> String {
        let raw = String(format: "%.10e", locale: Locale(identifier: "en_US_POSIX"), value)
        guard let eIdx = raw.firstIndex(where: { $0 == "e" || $0 == "E" }) else { return raw }
        var mantissa = String(raw[..<eIdx])
        let exponentPart = String(raw[raw.index(after: eIdx)...])

        if mantissa.contains(".") {
            while mantissa.last == "0" {
                mantissa.removeLast()
            }
            if mantissa.last == "." {
                mantissa.removeLast()
            }
        }

        let expInt = Int(exponentPart) ?? 0
        let expSign = expInt >= 0 ? "+" : ""
        return "\(mantissa)e\(expSign)\(expInt)"
    }

    private static func expandFixedDecimal(_ value: Double) -> String {
        let isNegative = value < 0
        let raw = String(format: "%.11e", locale: Locale(identifier: "en_US_POSIX"), abs(value))
        guard let eIdx = raw.firstIndex(where: { $0 == "e" || $0 == "E" }) else { return raw }

        let mantissaStr = String(raw[..<eIdx])
        let exp = Int(raw[raw.index(after: eIdx)...]) ?? 0

        // Strip decimal point from mantissa ("1.23456000000" -> "123456000000")
        let digits = mantissaStr.filter { $0 != "." }
        let decimalPosition = 1 + exp

        var result: String
        if decimalPosition <= 0 {
            result = "0." + String(repeating: "0", count: -decimalPosition) + digits
        } else if decimalPosition >= digits.count {
            result = digits + String(repeating: "0", count: decimalPosition - digits.count)
        } else {
            let splitIndex = digits.index(digits.startIndex, offsetBy: decimalPosition)
            result = String(digits[..<splitIndex]) + "." + String(digits[splitIndex...])
        }

        if result.contains(".") {
            while result.last == "0" {
                result.removeLast()
            }
            if result.last == "." {
                result.removeLast()
            }
        }

        if result == "0" {
            return "0"
        }
        return isNegative ? "-\(result)" : result
    }

    private static func insertThousandsSeparators(_ plain: String) -> String {
        let isNegative = plain.hasPrefix("-")
        let body = isNegative ? String(plain.dropFirst()) : plain

        let parts = body.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let intPart = String(parts[0])
        let fracPart = parts.count > 1 ? String(parts[1]) : nil

        guard intPart.count > 3 else {
            return plain
        }

        var grouped = ""
        grouped.reserveCapacity(intPart.count + intPart.count / 3)
        let chars = Array(intPart)
        for (index, ch) in chars.enumerated() {
            let remaining = chars.count - index
            if index > 0 && remaining % 3 == 0 {
                grouped.append(",")
            }
            grouped.append(ch)
        }

        let sign = isNegative ? "-" : ""
        if let fracPart {
            return "\(sign)\(grouped).\(fracPart)"
        }
        return "\(sign)\(grouped)"
    }
}

// MARK: - 1. Unix Timestamps

private enum TimestampEvaluator {
    private static let secondsRange: ClosedRange<Int64> = 1_000_000_000...4_102_444_800
    private static let millisecondsRange: ClosedRange<Int64> = 1_000_000_000_000...4_102_444_800_000

    static func evaluate(_ query: String) -> CalculatorResult? {
        let count = query.count
        guard count == 10 || count == 13 else { return nil }
        guard query.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
        guard let rawValue = Int64(query) else { return nil }

        let date: Date
        let isMilliseconds: Bool
        let hasSubsecond: Bool

        if count == 10 {
            guard secondsRange.contains(rawValue) else { return nil }
            date = Date(timeIntervalSince1970: TimeInterval(rawValue))
            isMilliseconds = false
            hasSubsecond = false
        } else {
            guard millisecondsRange.contains(rawValue) else { return nil }
            date = Date(timeIntervalSince1970: TimeInterval(rawValue) / 1_000.0)
            isMilliseconds = true
            hasSubsecond = (rawValue % 1_000) != 0
        }

        let pattern = hasSubsecond ? "yyyy-MM-dd HH:mm:ss.SSS" : "yyyy-MM-dd HH:mm:ss"
        let isoPattern = hasSubsecond ? "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'" : "yyyy-MM-dd'T'HH:mm:ss'Z'"

        let localFormatter = DateFormatter()
        localFormatter.locale = Locale(identifier: "en_US_POSIX")
        localFormatter.timeZone = TimeZone.current
        localFormatter.dateFormat = pattern

        let utcFormatter = DateFormatter()
        utcFormatter.locale = Locale(identifier: "en_US_POSIX")
        utcFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        utcFormatter.dateFormat = pattern

        let isoFormatter = DateFormatter()
        isoFormatter.locale = Locale(identifier: "en_US_POSIX")
        isoFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        isoFormatter.dateFormat = isoPattern

        let localString = localFormatter.string(from: date)
        let utcString = utcFormatter.string(from: date)
        let isoString = isoFormatter.string(from: date)

        let unitLabel = isMilliseconds ? "Unix 毫秒时间戳" : "Unix 秒级时间戳"
        let shortUnit = isMilliseconds ? "Unix ms" : "Unix s"

        return CalculatorResult(
            formattedValue: localString,
            copyValue: isoString,
            normalizedExpression: "\(query) (\(shortUnit))",
            categoryBadge: "时间戳",
            subtitle: "UTC \(utcString) · \(unitLabel)"
        )
    }
}

// MARK: - 2. Timezone & Relative Date

private enum TimeAndDateEvaluator {
    private struct CityZone: Sendable {
        let displayName: String
        let identifier: String
    }

    private static let cityZones: [String: CityZone] = [
        // Asia
        "tokyo": CityZone(displayName: "Tokyo", identifier: "Asia/Tokyo"),
        "东京": CityZone(displayName: "Tokyo", identifier: "Asia/Tokyo"),
        "japan": CityZone(displayName: "Tokyo", identifier: "Asia/Tokyo"),
        "jst": CityZone(displayName: "Tokyo", identifier: "Asia/Tokyo"),
        "beijing": CityZone(displayName: "Beijing", identifier: "Asia/Shanghai"),
        "bj": CityZone(displayName: "Beijing", identifier: "Asia/Shanghai"),
        "北京": CityZone(displayName: "Beijing", identifier: "Asia/Shanghai"),
        "shanghai": CityZone(displayName: "Shanghai", identifier: "Asia/Shanghai"),
        "sh": CityZone(displayName: "Shanghai", identifier: "Asia/Shanghai"),
        "上海": CityZone(displayName: "Shanghai", identifier: "Asia/Shanghai"),
        "shenzhen": CityZone(displayName: "Shenzhen", identifier: "Asia/Shanghai"),
        "sz": CityZone(displayName: "Shenzhen", identifier: "Asia/Shanghai"),
        "深圳": CityZone(displayName: "Shenzhen", identifier: "Asia/Shanghai"),
        "hangzhou": CityZone(displayName: "Hangzhou", identifier: "Asia/Shanghai"),
        "杭州": CityZone(displayName: "Hangzhou", identifier: "Asia/Shanghai"),
        "guangzhou": CityZone(displayName: "Guangzhou", identifier: "Asia/Shanghai"),
        "广州": CityZone(displayName: "Guangzhou", identifier: "Asia/Shanghai"),
        "china": CityZone(displayName: "Beijing", identifier: "Asia/Shanghai"),
        "hong kong": CityZone(displayName: "Hong Kong", identifier: "Asia/Hong_Kong"),
        "hongkong": CityZone(displayName: "Hong Kong", identifier: "Asia/Hong_Kong"),
        "hk": CityZone(displayName: "Hong Kong", identifier: "Asia/Hong_Kong"),
        "香港": CityZone(displayName: "Hong Kong", identifier: "Asia/Hong_Kong"),
        "taipei": CityZone(displayName: "Taipei", identifier: "Asia/Taipei"),
        "台北": CityZone(displayName: "Taipei", identifier: "Asia/Taipei"),
        "singapore": CityZone(displayName: "Singapore", identifier: "Asia/Singapore"),
        "sg": CityZone(displayName: "Singapore", identifier: "Asia/Singapore"),
        "sgt": CityZone(displayName: "Singapore", identifier: "Asia/Singapore"),
        "新加坡": CityZone(displayName: "Singapore", identifier: "Asia/Singapore"),
        "seoul": CityZone(displayName: "Seoul", identifier: "Asia/Seoul"),
        "kst": CityZone(displayName: "Seoul", identifier: "Asia/Seoul"),
        "首尔": CityZone(displayName: "Seoul", identifier: "Asia/Seoul"),
        "dubai": CityZone(displayName: "Dubai", identifier: "Asia/Dubai"),
        "迪拜": CityZone(displayName: "Dubai", identifier: "Asia/Dubai"),
        "mumbai": CityZone(displayName: "Mumbai", identifier: "Asia/Kolkata"),
        "india": CityZone(displayName: "India", identifier: "Asia/Kolkata"),
        "ist": CityZone(displayName: "India", identifier: "Asia/Kolkata"),
        "bangkok": CityZone(displayName: "Bangkok", identifier: "Asia/Bangkok"),

        // Europe & UTC
        "utc": CityZone(displayName: "UTC", identifier: "UTC"),
        "gmt": CityZone(displayName: "GMT", identifier: "GMT"),
        "london": CityZone(displayName: "London", identifier: "Europe/London"),
        "uk": CityZone(displayName: "London", identifier: "Europe/London"),
        "伦敦": CityZone(displayName: "London", identifier: "Europe/London"),
        "paris": CityZone(displayName: "Paris", identifier: "Europe/Paris"),
        "巴黎": CityZone(displayName: "Paris", identifier: "Europe/Paris"),
        "berlin": CityZone(displayName: "Berlin", identifier: "Europe/Berlin"),
        "柏林": CityZone(displayName: "Berlin", identifier: "Europe/Berlin"),
        "amsterdam": CityZone(displayName: "Amsterdam", identifier: "Europe/Amsterdam"),
        "zurich": CityZone(displayName: "Zurich", identifier: "Europe/Zurich"),
        "moscow": CityZone(displayName: "Moscow", identifier: "Europe/Moscow"),

        // Americas
        "nyc": CityZone(displayName: "New York", identifier: "America/New_York"),
        "ny": CityZone(displayName: "New York", identifier: "America/New_York"),
        "new york": CityZone(displayName: "New York", identifier: "America/New_York"),
        "newyork": CityZone(displayName: "New York", identifier: "America/New_York"),
        "纽约": CityZone(displayName: "New York", identifier: "America/New_York"),
        "est": CityZone(displayName: "New York", identifier: "America/New_York"),
        "edt": CityZone(displayName: "New York", identifier: "America/New_York"),
        "et": CityZone(displayName: "New York", identifier: "America/New_York"),
        "sf": CityZone(displayName: "San Francisco", identifier: "America/Los_Angeles"),
        "san francisco": CityZone(displayName: "San Francisco", identifier: "America/Los_Angeles"),
        "sanfrancisco": CityZone(displayName: "San Francisco", identifier: "America/Los_Angeles"),
        "旧金山": CityZone(displayName: "San Francisco", identifier: "America/Los_Angeles"),
        "la": CityZone(displayName: "Los Angeles", identifier: "America/Los_Angeles"),
        "los angeles": CityZone(displayName: "Los Angeles", identifier: "America/Los_Angeles"),
        "seattle": CityZone(displayName: "Seattle", identifier: "America/Los_Angeles"),
        "pst": CityZone(displayName: "Los Angeles", identifier: "America/Los_Angeles"),
        "pdt": CityZone(displayName: "Los Angeles", identifier: "America/Los_Angeles"),
        "pt": CityZone(displayName: "Los Angeles", identifier: "America/Los_Angeles"),
        "chicago": CityZone(displayName: "Chicago", identifier: "America/Chicago"),
        "denver": CityZone(displayName: "Denver", identifier: "America/Denver"),
        "toronto": CityZone(displayName: "Toronto", identifier: "America/Toronto"),
        "vancouver": CityZone(displayName: "Vancouver", identifier: "America/Vancouver"),

        // Oceania
        "sydney": CityZone(displayName: "Sydney", identifier: "Australia/Sydney"),
        "悉尼": CityZone(displayName: "Sydney", identifier: "Australia/Sydney"),
        "melbourne": CityZone(displayName: "Melbourne", identifier: "Australia/Melbourne"),
        "auckland": CityZone(displayName: "Auckland", identifier: "Pacific/Auckland"),
    ]

    static func evaluateTimezone(_ query: String, now: Date) -> CalculatorResult? {
        let collapsed = query
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .joined(separator: " ")
        let lower = collapsed.lowercased()

        let prefixes = ["now in ", "time in ", "now @ ", "now to "]
        var placeQuery: String?
        for prefix in prefixes {
            if lower.hasPrefix(prefix) {
                placeQuery = String(collapsed.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }
        guard let rawPlace = placeQuery, !rawPlace.isEmpty else { return nil }

        let placeKey = rawPlace.lowercased()
        let resolvedZone: TimeZone
        let displayName: String

        if let mapped = cityZones[placeKey], let tz = TimeZone(identifier: mapped.identifier) {
            resolvedZone = tz
            displayName = mapped.displayName
        } else if let direct = TimeZone(identifier: rawPlace) {
            resolvedZone = direct
            displayName = direct.identifier
        } else if let matchedId = TimeZone.knownTimeZoneIdentifiers.first(where: { $0.lowercased() == placeKey }),
                  let tz = TimeZone(identifier: matchedId) {
            resolvedZone = tz
            displayName = matchedId
        } else {
            return nil
        }

        let displayFormatter = DateFormatter()
        displayFormatter.locale = Locale(identifier: "en_US_POSIX")
        displayFormatter.timeZone = resolvedZone
        displayFormatter.dateFormat = "yyyy-MM-dd HH:mm"

        let copyFormatter = DateFormatter()
        copyFormatter.locale = Locale(identifier: "en_US_POSIX")
        copyFormatter.timeZone = resolvedZone
        copyFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"

        let weekdayFormatter = DateFormatter()
        weekdayFormatter.locale = Locale(identifier: "en_US_POSIX")
        weekdayFormatter.timeZone = resolvedZone
        weekdayFormatter.dateFormat = "EEE"

        let formatted = displayFormatter.string(from: now)
        let copyVal = copyFormatter.string(from: now)
        let weekday = weekdayFormatter.string(from: now)
        let offsetText = formatUTCOffset(seconds: resolvedZone.secondsFromGMT(for: now))

        return CalculatorResult(
            formattedValue: formatted,
            copyValue: copyVal,
            normalizedExpression: "now in \(displayName)",
            categoryBadge: "时区",
            subtitle: "\(displayName) · \(resolvedZone.identifier) (\(offsetText)) · \(weekday)"
        )
    }

    private static func formatUTCOffset(seconds: Int) -> String {
        if seconds == 0 { return "UTC" }
        let sign = seconds > 0 ? "+" : "-"
        let absSeconds = abs(seconds)
        let hours = absSeconds / 3600
        let minutes = (absSeconds % 3600) / 60
        if minutes == 0 {
            return "UTC\(sign)\(hours)"
        }
        return String(format: "UTC%@%d:%02d", sign, hours, minutes)
    }

    private enum DateOffsetUnit {
        case year, month, week, day, hour, minute, second

        var isTimeUnit: Bool {
            switch self {
            case .hour, .minute, .second: return true
            case .year, .month, .week, .day: return false
            }
        }

        var canonicalSymbol: String {
            switch self {
            case .year: return "y"
            case .month: return "mo"
            case .week: return "w"
            case .day: return "d"
            case .hour: return "h"
            case .minute: return "min"
            case .second: return "s"
            }
        }

        static func parse(_ token: String) -> DateOffsetUnit? {
            switch token.lowercased() {
            case "y", "yr", "yrs", "year", "years": return .year
            case "mo", "mon", "month", "months": return .month
            case "w", "wk", "wks", "week", "weeks": return .week
            case "d", "day", "days": return .day
            case "h", "hr", "hrs", "hour", "hours": return .hour
            case "m", "min", "mins", "minute", "minutes": return .minute
            case "s", "sec", "secs", "second", "seconds": return .second
            default: return nil
            }
        }
    }

    static func evaluateRelativeDate(_ query: String, now: Date) -> CalculatorResult? {
        let lower = query.lowercased()
        let anchor: String
        let remainderStart: String.Index

        if lower.hasPrefix("tomorrow") {
            anchor = "tomorrow"
            remainderStart = lower.index(lower.startIndex, offsetBy: 8)
        } else if lower.hasPrefix("yesterday") {
            anchor = "yesterday"
            remainderStart = lower.index(lower.startIndex, offsetBy: 9)
        } else if lower.hasPrefix("today") {
            anchor = "today"
            remainderStart = lower.index(lower.startIndex, offsetBy: 5)
        } else if lower.hasPrefix("now") {
            anchor = "now"
            remainderStart = lower.index(lower.startIndex, offsetBy: 3)
        } else {
            return nil
        }

        let remainder = String(lower[remainderStart...]).trimmingCharacters(in: .whitespaces)
        guard !remainder.isEmpty else { return nil }
        guard remainder.first == "+" || remainder.first == "-" else { return nil }

        // Parse one or more (+/- <int> <unit>) segments
        var index = remainder.startIndex
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current

        var currentDate = now
        if anchor == "tomorrow" {
            guard let next = calendar.date(byAdding: .day, value: 1, to: currentDate) else { return nil }
            currentDate = next
        } else if anchor == "yesterday" {
            guard let prev = calendar.date(byAdding: .day, value: -1, to: currentDate) else { return nil }
            currentDate = prev
        }

        var normalizedParts: [String] = [anchor]
        var includesTimeUnit = false
        var includesSecondUnit = false
        var parsedTermCount = 0

        while index < remainder.endIndex {
            while index < remainder.endIndex && remainder[index].isWhitespace {
                index = remainder.index(after: index)
            }
            guard index < remainder.endIndex else { break }

            let opChar = remainder[index]
            guard opChar == "+" || opChar == "-" else { return nil }
            let sign = opChar == "+" ? 1 : -1
            index = remainder.index(after: index)

            while index < remainder.endIndex && remainder[index].isWhitespace {
                index = remainder.index(after: index)
            }

            let numStart = index
            while index < remainder.endIndex && remainder[index] >= "0" && remainder[index] <= "9" {
                index = remainder.index(after: index)
            }
            guard index > numStart, let magnitude = Int(remainder[numStart..<index]) else { return nil }

            while index < remainder.endIndex && remainder[index].isWhitespace {
                index = remainder.index(after: index)
            }

            let unitStart = index
            while index < remainder.endIndex && remainder[index].isLetter {
                index = remainder.index(after: index)
            }
            guard index > unitStart else { return nil }
            let unitText = String(remainder[unitStart..<index])
            guard let unit = DateOffsetUnit.parse(unitText) else { return nil }

            let signedDelta = sign * magnitude
            let updated: Date?
            switch unit {
            case .year:
                updated = calendar.date(byAdding: .year, value: signedDelta, to: currentDate)
            case .month:
                updated = calendar.date(byAdding: .month, value: signedDelta, to: currentDate)
            case .week:
                updated = calendar.date(byAdding: .day, value: signedDelta * 7, to: currentDate)
            case .day:
                updated = calendar.date(byAdding: .day, value: signedDelta, to: currentDate)
            case .hour:
                updated = calendar.date(byAdding: .hour, value: signedDelta, to: currentDate)
            case .minute:
                updated = calendar.date(byAdding: .minute, value: signedDelta, to: currentDate)
            case .second:
                updated = calendar.date(byAdding: .second, value: signedDelta, to: currentDate)
            }

            guard let nextDate = updated else { return nil }
            currentDate = nextDate
            if unit.isTimeUnit { includesTimeUnit = true }
            if unit == .second { includesSecondUnit = true }
            normalizedParts.append("\(opChar) \(magnitude)\(unit.canonicalSymbol)")
            parsedTermCount += 1
        }

        guard parsedTermCount > 0 else { return nil }

        let dateFormat: String
        if anchor == "now" || includesTimeUnit {
            dateFormat = includesSecondUnit ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd HH:mm"
        } else {
            dateFormat = "yyyy-MM-dd"
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = dateFormat

        let weekdayFormatter = DateFormatter()
        weekdayFormatter.locale = Locale(identifier: "en_US_POSIX")
        weekdayFormatter.timeZone = TimeZone.current
        weekdayFormatter.dateFormat = "EEEE"

        let formatted = formatter.string(from: currentDate)
        let weekday = weekdayFormatter.string(from: currentDate)
        let normalized = normalizedParts.joined(separator: " ")

        return CalculatorResult(
            formattedValue: formatted,
            copyValue: formatted,
            normalizedExpression: normalized,
            categoryBadge: "日期",
            subtitle: "\(weekday) · \(normalized)"
        )
    }
}

// MARK: - 3. Programmer Radix Conversions

private enum RadixEvaluator {
    private enum Radix: Int, Sendable {
        case dec = 10
        case hex = 16
        case bin = 2
        case oct = 8

        var label: String {
            switch self {
            case .dec: return "DEC"
            case .hex: return "HEX"
            case .bin: return "BIN"
            case .oct: return "OCT"
            }
        }

        static func parseTarget(_ raw: String) -> Radix? {
            switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
            case "dec", "decimal": return .dec
            case "hex", "hexadecimal": return .hex
            case "bin", "binary": return .bin
            case "oct", "octal": return .oct
            default: return nil
            }
        }
    }

    static func evaluate(_ query: String) -> CalculatorResult? {
        for (lhsRaw, rhsRaw) in ConversionSplitter.splitCandidates(query) {
            guard let targetRadix = Radix.parseTarget(rhsRaw) else { continue }
            guard let parsed = parseIntegerLiteral(lhsRaw) else { continue }

            let formatted: String
            let copy: String
            switch targetRadix {
            case .dec:
                let pair = NumberFormat.formatUnsignedInteger(parsed.magnitude)
                if parsed.isNegative && parsed.magnitude > 0 {
                    formatted = "-\(pair.formatted)"
                    copy = "-\(pair.copy)"
                } else {
                    formatted = pair.formatted
                    copy = pair.copy
                }
            case .hex:
                let repr = formatSignedBase(
                    magnitude: parsed.magnitude,
                    isNegative: parsed.isNegative,
                    radix: 16,
                    prefix: "0x",
                    uppercase: true
                )
                formatted = repr
                copy = repr
            case .bin:
                let repr = formatSignedBase(
                    magnitude: parsed.magnitude,
                    isNegative: parsed.isNegative,
                    radix: 2,
                    prefix: "0b",
                    uppercase: false
                )
                formatted = repr
                copy = repr
            case .oct:
                let repr = formatSignedBase(
                    magnitude: parsed.magnitude,
                    isNegative: parsed.isNegative,
                    radix: 8,
                    prefix: "0o",
                    uppercase: false
                )
                formatted = repr
                copy = repr
            }

            let normalizedSource: String
            switch parsed.sourceRadix {
            case .dec:
                normalizedSource = (parsed.isNegative && parsed.magnitude > 0)
                    ? "-\(parsed.magnitude)"
                    : "\(parsed.magnitude)"
            case .hex:
                normalizedSource = formatSignedBase(
                    magnitude: parsed.magnitude,
                    isNegative: parsed.isNegative,
                    radix: 16,
                    prefix: "0x",
                    uppercase: true
                )
            case .bin:
                normalizedSource = formatSignedBase(
                    magnitude: parsed.magnitude,
                    isNegative: parsed.isNegative,
                    radix: 2,
                    prefix: "0b",
                    uppercase: false
                )
            case .oct:
                normalizedSource = formatSignedBase(
                    magnitude: parsed.magnitude,
                    isNegative: parsed.isNegative,
                    radix: 8,
                    prefix: "0o",
                    uppercase: false
                )
            }

            return CalculatorResult(
                formattedValue: formatted,
                copyValue: copy,
                normalizedExpression: "\(normalizedSource) → \(targetRadix.label)",
                categoryBadge: "进制转换",
                subtitle: "\(parsed.sourceRadix.label) → \(targetRadix.label) · \(normalizedSource) = \(copy)"
            )
        }
        return nil
    }

    private struct ParsedInteger {
        let magnitude: UInt64
        let isNegative: Bool
        let sourceRadix: Radix
    }

    private static func parseIntegerLiteral(_ raw: String) -> ParsedInteger? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }

        var isNegative = false
        if text.hasPrefix("-") {
            isNegative = true
            text.removeFirst()
        } else if text.hasPrefix("+") {
            text.removeFirst()
        }

        let cleaned = text.replacingOccurrences(of: "_", with: "")
        guard !cleaned.isEmpty else { return nil }
        let lower = cleaned.lowercased()

        let radix: Radix
        let digits: String
        if lower.hasPrefix("0x") {
            radix = .hex
            digits = String(lower.dropFirst(2))
        } else if lower.hasPrefix("0b") {
            radix = .bin
            digits = String(lower.dropFirst(2))
        } else if lower.hasPrefix("0o") {
            radix = .oct
            digits = String(lower.dropFirst(2))
        } else {
            radix = .dec
            digits = lower
        }

        guard !digits.isEmpty else { return nil }
        guard let unsigned = UInt64(digits, radix: radix.rawValue) else { return nil }
        return ParsedInteger(magnitude: unsigned, isNegative: isNegative && unsigned > 0, sourceRadix: radix)
    }

    private static func formatSignedBase(
        magnitude: UInt64,
        isNegative: Bool,
        radix: Int,
        prefix: String,
        uppercase: Bool
    ) -> String {
        let body = String(magnitude, radix: radix, uppercase: uppercase)
        return (isNegative && magnitude > 0) ? "-\(prefix)\(body)" : "\(prefix)\(body)"
    }
}

// MARK: - Conversion Connector Splitter

private enum ConversionSplitter {
    /// Returns candidate `(lhs, rhs)` splits for connectors `->`, `=`, `to`, `in`, `as`.
    /// Multiple candidates are returned when `in` appears more than once (e.g. `"10 ft in in"` or `"12 in in ft"`).
    static func splitCandidates(_ query: String) -> [(String, String)] {
        var candidates: [(String, String)] = []

        // 1. Symbolic connectors: "->" and "="
        for symbol in ["->", "="] {
            if let range = query.range(of: symbol) {
                let lhs = String(query[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let rhs = String(query[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !lhs.isEmpty && !rhs.isEmpty {
                    candidates.append((lhs, rhs))
                }
            }
        }

        // 2. Word connectors: "to", "as", "in" (must be bounded by whitespace)
        let tokens = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if tokens.count >= 3 {
            for connector in ["to", "as", "in"] {
                for idx in 1..<(tokens.count - 1) where tokens[idx].lowercased() == connector {
                    let lhs = tokens[..<idx].joined(separator: " ")
                    let rhs = tokens[(idx + 1)...].joined(separator: " ")
                    if !lhs.isEmpty && !rhs.isEmpty {
                        candidates.append((lhs, rhs))
                    }
                }
            }
        }

        return candidates
    }
}

// MARK: - 4. Offline Unit Conversions

private enum UnitEvaluator {
    private enum Dimension: String, Equatable, Sendable {
        case length = "长度换算"
        case weight = "重量换算"
        case storage = "存储换算 (1024 进制)"
        case temperature = "温度换算"
        case duration = "时间换算"
    }

    private enum TemperatureScale: Sendable {
        case celsius
        case fahrenheit
        case kelvin

        func toCelsius(_ value: Double) -> Double {
            switch self {
            case .celsius: return value
            case .fahrenheit: return (value - 32.0) * 5.0 / 9.0
            case .kelvin: return value - 273.15
            }
        }

        func fromCelsius(_ celsius: Double) -> Double {
            switch self {
            case .celsius: return celsius
            case .fahrenheit: return celsius * 9.0 / 5.0 + 32.0
            case .kelvin: return celsius + 273.15
            }
        }
    }

    private struct UnitDef: Sendable {
        let dimension: Dimension
        let symbol: String
        let factorToBase: Double
        let temperatureScale: TemperatureScale?

        init(dimension: Dimension, symbol: String, factorToBase: Double) {
            self.dimension = dimension
            self.symbol = symbol
            self.factorToBase = factorToBase
            self.temperatureScale = nil
        }

        init(temperatureScale: TemperatureScale, symbol: String) {
            self.dimension = .temperature
            self.symbol = symbol
            self.factorToBase = 1.0
            self.temperatureScale = temperatureScale
        }
    }

    private static let lengthUnits: [(aliases: [String], def: UnitDef)] = [
        (["km", "kilometer", "kilometers", "kilometre", "kilometres", "公里", "千米"],
         UnitDef(dimension: .length, symbol: "km", factorToBase: 1_000.0)),
        (["m", "meter", "meters", "metre", "metres", "米"],
         UnitDef(dimension: .length, symbol: "m", factorToBase: 1.0)),
        (["cm", "centimeter", "centimeters", "centimetre", "centimetres", "厘米"],
         UnitDef(dimension: .length, symbol: "cm", factorToBase: 0.01)),
        (["mm", "millimeter", "millimeters", "millimetre", "millimetres", "毫米"],
         UnitDef(dimension: .length, symbol: "mm", factorToBase: 0.001)),
        (["mi", "mile", "miles", "英里"],
         UnitDef(dimension: .length, symbol: "mi", factorToBase: 1_609.344)),
        (["yd", "yard", "yards", "码"],
         UnitDef(dimension: .length, symbol: "yd", factorToBase: 0.9144)),
        (["ft", "foot", "feet", "英尺"],
         UnitDef(dimension: .length, symbol: "ft", factorToBase: 0.3048)),
        (["in", "inch", "inches", "英寸"],
         UnitDef(dimension: .length, symbol: "in", factorToBase: 0.0254)),
    ]

    private static let weightUnits: [(aliases: [String], def: UnitDef)] = [
        (["t", "ton", "tons", "tonne", "tonnes", "吨"],
         UnitDef(dimension: .weight, symbol: "t", factorToBase: 1_000_000.0)),
        (["kg", "kilogram", "kilograms", "公斤", "千克"],
         UnitDef(dimension: .weight, symbol: "kg", factorToBase: 1_000.0)),
        (["g", "gram", "grams", "克"],
         UnitDef(dimension: .weight, symbol: "g", factorToBase: 1.0)),
        (["mg", "milligram", "milligrams", "毫克"],
         UnitDef(dimension: .weight, symbol: "mg", factorToBase: 0.001)),
        (["lb", "lbs", "pound", "pounds", "磅"],
         UnitDef(dimension: .weight, symbol: "lb", factorToBase: 453.59237)),
        (["oz", "ounce", "ounces", "盎司"],
         UnitDef(dimension: .weight, symbol: "oz", factorToBase: 28.349523125)),
    ]

    // Binary base-1024 digital storage units
    private static let storageUnits: [(aliases: [String], def: UnitDef)] = [
        (["pb", "pib", "petabyte", "petabytes"],
         UnitDef(dimension: .storage, symbol: "PB", factorToBase: pow(1024.0, 5))),
        (["tb", "tib", "terabyte", "terabytes"],
         UnitDef(dimension: .storage, symbol: "TB", factorToBase: pow(1024.0, 4))),
        (["gb", "gib", "gigabyte", "gigabytes"],
         UnitDef(dimension: .storage, symbol: "GB", factorToBase: pow(1024.0, 3))),
        (["mb", "mib", "megabyte", "megabytes"],
         UnitDef(dimension: .storage, symbol: "MB", factorToBase: pow(1024.0, 2))),
        (["kb", "kib", "kilobyte", "kilobytes"],
         UnitDef(dimension: .storage, symbol: "KB", factorToBase: 1024.0)),
        (["b", "byte", "bytes", "字节"],
         UnitDef(dimension: .storage, symbol: "B", factorToBase: 1.0)),
    ]

    private static let temperatureUnits: [(aliases: [String], def: UnitDef)] = [
        (["c", "°c", "℃", "celsius", "centigrade", "摄氏度", "摄氏"],
         UnitDef(temperatureScale: .celsius, symbol: "°C")),
        (["f", "°f", "℉", "fahrenheit", "华氏度", "华氏"],
         UnitDef(temperatureScale: .fahrenheit, symbol: "°F")),
        (["k", "kelvin", "开尔文"],
         UnitDef(temperatureScale: .kelvin, symbol: "K")),
    ]

    private static let durationUnits: [(aliases: [String], def: UnitDef)] = [
        (["w", "wk", "wks", "week", "weeks", "周"],
         UnitDef(dimension: .duration, symbol: "w", factorToBase: 604_800.0)),
        (["d", "day", "days", "天"],
         UnitDef(dimension: .duration, symbol: "d", factorToBase: 86_400.0)),
        (["h", "hr", "hrs", "hour", "hours", "小时"],
         UnitDef(dimension: .duration, symbol: "h", factorToBase: 3_600.0)),
        (["min", "mins", "minute", "minutes", "分钟"],
         UnitDef(dimension: .duration, symbol: "min", factorToBase: 60.0)),
        (["s", "sec", "secs", "second", "seconds", "秒"],
         UnitDef(dimension: .duration, symbol: "s", factorToBase: 1.0)),
        (["ms", "millisecond", "milliseconds", "毫秒"],
         UnitDef(dimension: .duration, symbol: "ms", factorToBase: 0.001)),
    ]

    private static func lookupUnits(_ rawToken: String) -> [UnitDef] {
        let key = rawToken.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return [] }
        var matches: [UnitDef] = []
        let allGroups = lengthUnits + weightUnits + storageUnits + temperatureUnits + durationUnits
        for entry in allGroups {
            if entry.aliases.contains(key) {
                matches.append(entry.def)
            }
        }
        // Also allow "m" as minutes when paired with another duration unit (e.g. "2 h to m")
        if key == "m" {
            matches.append(UnitDef(dimension: .duration, symbol: "min", factorToBase: 60.0))
        }
        return matches
    }

    static func evaluate(_ query: String) -> CalculatorResult? {
        for (lhsRaw, rhsRaw) in ConversionSplitter.splitCandidates(query) {
            let targetCandidates = lookupUnits(rhsRaw)
            guard !targetCandidates.isEmpty else { continue }

            guard let (inputValue, sourceUnitToken) = splitValueAndUnit(lhsRaw) else { continue }
            let sourceCandidates = lookupUnits(sourceUnitToken)
            guard !sourceCandidates.isEmpty else { continue }

            // Find matching dimension pair
            guard let (sourceUnit, targetUnit) = matchPair(source: sourceCandidates, target: targetCandidates) else {
                continue
            }

            let converted: Double
            if let fromScale = sourceUnit.temperatureScale, let toScale = targetUnit.temperatureScale {
                converted = toScale.fromCelsius(fromScale.toCelsius(inputValue))
            } else {
                converted = inputValue * sourceUnit.factorToBase / targetUnit.factorToBase
            }

            guard let inputFormatted = NumberFormat.format(inputValue),
                  let outputFormatted = NumberFormat.format(converted) else {
                continue
            }

            let formattedValue = "\(outputFormatted.formatted) \(targetUnit.symbol)"
            let normalized = "\(inputFormatted.formatted) \(sourceUnit.symbol) → \(targetUnit.symbol)"

            return CalculatorResult(
                formattedValue: formattedValue,
                copyValue: outputFormatted.copy,
                normalizedExpression: normalized,
                categoryBadge: "单位换算",
                subtitle: "\(sourceUnit.dimension.rawValue) · \(inputFormatted.formatted) \(sourceUnit.symbol) = \(formattedValue)"
            )
        }

        return nil
    }

    private static func matchPair(source: [UnitDef], target: [UnitDef]) -> (UnitDef, UnitDef)? {
        for s in source {
            for t in target where s.dimension == t.dimension {
                return (s, t)
            }
        }
        return nil
    }

    /// Parses `<number><optional space><unit>` such as `"100 c"`, `"100c"`, `"-40°C"`, `"25摄氏度"`, `"1.5 gb"`.
    private static func splitValueAndUnit(_ raw: String) -> (Double, String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // Scan leading signed decimal number
        var idx = trimmed.startIndex
        if trimmed[idx] == "+" || trimmed[idx] == "-" {
            idx = trimmed.index(after: idx)
        }

        var hasDigit = false
        var hasDot = false
        while idx < trimmed.endIndex {
            let ch = trimmed[idx]
            if ch >= "0" && ch <= "9" {
                hasDigit = true
                idx = trimmed.index(after: idx)
            } else if ch == "." && !hasDot {
                hasDot = true
                idx = trimmed.index(after: idx)
            } else {
                break
            }
        }

        if hasDigit && idx < trimmed.endIndex {
            let numberPart = String(trimmed[..<idx])
            let unitPart = String(trimmed[idx...]).trimmingCharacters(in: .whitespaces)
            if !unitPart.isEmpty, let value = Double(numberPart), value.isFinite {
                return (value, unitPart)
            }
        }

        // Fallback: `<math expression> <unit>` (e.g. "(10 + 5) km")
        if let lastSpace = trimmed.lastIndex(where: { $0.isWhitespace }) {
            let exprPart = String(trimmed[..<lastSpace]).trimmingCharacters(in: .whitespaces)
            let unitPart = String(trimmed[trimmed.index(after: lastSpace)...]).trimmingCharacters(in: .whitespaces)
            if !exprPart.isEmpty && !unitPart.isEmpty && !lookupUnits(unitPart).isEmpty,
               let evaluated = MathEvaluator.evaluateValue(exprPart, allowBareLiteral: true) {
                return (evaluated, unitPart)
            }
        }

        return nil
    }
}

// MARK: - 5. Mathematical & Percentage Expression Evaluator

private enum MathEvaluator {
    private enum TokenKind: Equatable {
        case number(Double)
        case identifier(String)
        case plus
        case minus
        case multiply
        case divide
        case percent
        case power
        case leftParen
        case rightParen
    }

    private struct Token {
        let kind: TokenKind
        let hadLeadingWhitespace: Bool
    }

    static func evaluate(_ query: String) -> CalculatorResult? {
        guard let tokens = tokenize(query), !tokens.isEmpty else { return nil }

        var parser = Parser(tokens: tokens)
        guard let result = parser.parseExpression(), parser.isAtEnd else { return nil }
        guard parser.hasComputation else { return nil }
        guard let formatted = NumberFormat.format(result.value) else { return nil }

        let normalized = normalizeDisplayExpression(query)
        let subtitle = parser.usedPercentage
            ? "百分比计算 · \(normalized) = \(formatted.formatted)"
            : "数学计算 · \(normalized) = \(formatted.formatted)"

        return CalculatorResult(
            formattedValue: formatted.formatted,
            copyValue: formatted.copy,
            normalizedExpression: normalized,
            categoryBadge: "计算",
            subtitle: subtitle
        )
    }

    static func evaluateValue(_ query: String, allowBareLiteral: Bool) -> Double? {
        guard let tokens = tokenize(query), !tokens.isEmpty else { return nil }
        var parser = Parser(tokens: tokens)
        guard let result = parser.parseExpression(), parser.isAtEnd else { return nil }
        if !allowBareLiteral && !parser.hasComputation {
            return nil
        }
        return result.value.isFinite ? result.value : nil
    }

    private static func normalizeDisplayExpression(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "＋", with: "+")
            .replacingOccurrences(of: "－", with: "-")
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: "＊", with: "*")
            .replacingOccurrences(of: "／", with: "/")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .joined(separator: " ")
    }

    // MARK: Lexer

    private static let allowedIdentifiers: Set<String> = [
        "pi", "e", "of",
        "sqrt", "abs", "sin", "cos", "tan",
        "log", "log10", "log2", "ln",
        "round", "floor", "ceil"
    ]

    private static func tokenize(_ input: String) -> [Token]? {
        var tokens: [Token] = []
        var idx = input.startIndex

        while idx < input.endIndex {
            var sawSpace = false
            while idx < input.endIndex && input[idx].isWhitespace {
                sawSpace = true
                idx = input.index(after: idx)
            }
            guard idx < input.endIndex else { break }

            let ch = input[idx]

            // Prefixed integer literals: 0x..., 0b..., 0o...
            if ch == "0", let nextIdx = input.index(idx, offsetBy: 1, limitedBy: input.endIndex), nextIdx < input.endIndex {
                let prefixChar = input[nextIdx].lowercased()
                let radix: Int? = switch prefixChar {
                case "x": 16
                case "b": 2
                case "o": 8
                default: nil
                }
                if let radix {
                    var scan = input.index(after: nextIdx)
                    let digitStart = scan
                    while scan < input.endIndex && isValidDigit(input[scan], radix: radix) {
                        scan = input.index(after: scan)
                    }
                    guard scan > digitStart,
                          let intVal = UInt64(String(input[digitStart..<scan]), radix: radix) else {
                        return nil
                    }
                    tokens.append(Token(kind: .number(Double(intVal)), hadLeadingWhitespace: sawSpace))
                    idx = scan
                    continue
                }
            }

            // Decimal number (including scientific notation like 1e5 or 2.5e-3)
            if (ch >= "0" && ch <= "9") || ch == "." {
                let start = idx
                var hasDot = false
                var hasDigits = false

                while idx < input.endIndex {
                    let c = input[idx]
                    if c >= "0" && c <= "9" {
                        hasDigits = true
                        idx = input.index(after: idx)
                    } else if c == "." && !hasDot {
                        hasDot = true
                        idx = input.index(after: idx)
                    } else {
                        break
                    }
                }
                guard hasDigits else { return nil }

                // Optional scientific exponent (only when followed by digits or +/- digits, so "2e" remains implicit 2 * e)
                if idx < input.endIndex && (input[idx] == "e" || input[idx] == "E") {
                    let afterE = input.index(after: idx)
                    var expScan = afterE
                    if expScan < input.endIndex && (input[expScan] == "+" || input[expScan] == "-") {
                        expScan = input.index(after: expScan)
                    }
                    let expDigitsStart = expScan
                    while expScan < input.endIndex && input[expScan] >= "0" && input[expScan] <= "9" {
                        expScan = input.index(after: expScan)
                    }
                    if expScan > expDigitsStart {
                        idx = expScan
                    }
                }

                guard let val = Double(String(input[start..<idx])), val.isFinite else { return nil }
                tokens.append(Token(kind: .number(val), hadLeadingWhitespace: sawSpace))
                continue
            }

            // Unicode pi constant
            if ch == "π" {
                tokens.append(Token(kind: .identifier("pi"), hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
                continue
            }

            // Identifiers (constants, functions, "of")
            if ch.isASCII && ch.isLetter {
                let start = idx
                while idx < input.endIndex && (input[idx].isASCII && (input[idx].isLetter || input[idx].isNumber)) {
                    idx = input.index(after: idx)
                }
                let word = String(input[start..<idx]).lowercased()
                guard allowedIdentifiers.contains(word) else { return nil }
                tokens.append(Token(kind: .identifier(word), hadLeadingWhitespace: sawSpace))
                continue
            }

            // Operators & delimiters
            switch ch {
            case "+", "＋":
                tokens.append(Token(kind: .plus, hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
            case "-", "－", "−":
                tokens.append(Token(kind: .minus, hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
            case "*", "＊":
                let next = input.index(after: idx)
                if ch == "*" && next < input.endIndex && input[next] == "*" {
                    tokens.append(Token(kind: .power, hadLeadingWhitespace: sawSpace))
                    idx = input.index(after: next)
                } else {
                    tokens.append(Token(kind: .multiply, hadLeadingWhitespace: sawSpace))
                    idx = next
                }
            case "×":
                tokens.append(Token(kind: .multiply, hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
            case "/", "／", "÷":
                tokens.append(Token(kind: .divide, hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
            case "%":
                tokens.append(Token(kind: .percent, hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
            case "^":
                tokens.append(Token(kind: .power, hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
            case "(", "（":
                tokens.append(Token(kind: .leftParen, hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
            case ")", "）":
                tokens.append(Token(kind: .rightParen, hadLeadingWhitespace: sawSpace))
                idx = input.index(after: idx)
            default:
                return nil
            }
        }

        return tokens
    }

    private static func isValidDigit(_ ch: Character, radix: Int) -> Bool {
        switch radix {
        case 2:
            return ch == "0" || ch == "1"
        case 8:
            return ch >= "0" && ch <= "7"
        case 16:
            return (ch >= "0" && ch <= "9") || (ch >= "a" && ch <= "f") || (ch >= "A" && ch <= "F")
        default:
            return false
        }
    }

    // MARK: Recursive-Descent Parser

    private struct EvalValue {
        let value: Double
        /// True when this term came from a postfix percentage (e.g. `15%`),
        /// enabling `120 + 15%` -> `120 * 1.15` and `200 - 10%` -> `200 * 0.90`.
        let isRelativePercent: Bool
        /// Original percentage factor before dividing by 100 (e.g. 15 for `15%`).
        let percentRatio: Double
    }

    private struct Parser {
        let tokens: [Token]
        var position: Int = 0
        var hasComputation: Bool = false
        var usedPercentage: Bool = false

        var isAtEnd: Bool { position >= tokens.count }

        private func peek(_ offset: Int = 0) -> Token? {
            let idx = position + offset
            return idx < tokens.count ? tokens[idx] : nil
        }

        @discardableResult
        private mutating func advance() -> Token {
            let token = tokens[position]
            position += 1
            return token
        }

        mutating func parseExpression() -> EvalValue? {
            parseAdditive()
        }

        private mutating func parseAdditive() -> EvalValue? {
            guard var left = parseMultiplicative() else { return nil }

            while let token = peek() {
                switch token.kind {
                case .plus:
                    advance()
                    guard let right = parseMultiplicative() else { return nil }
                    hasComputation = true
                    if right.isRelativePercent {
                        usedPercentage = true
                        let updated = left.value + left.value * right.percentRatio
                        left = EvalValue(value: updated, isRelativePercent: false, percentRatio: 0)
                    } else {
                        left = EvalValue(value: left.value + right.value, isRelativePercent: false, percentRatio: 0)
                    }
                case .minus:
                    advance()
                    guard let right = parseMultiplicative() else { return nil }
                    hasComputation = true
                    if right.isRelativePercent {
                        usedPercentage = true
                        let updated = left.value - left.value * right.percentRatio
                        left = EvalValue(value: updated, isRelativePercent: false, percentRatio: 0)
                    } else {
                        left = EvalValue(value: left.value - right.value, isRelativePercent: false, percentRatio: 0)
                    }
                default:
                    return left
                }
            }

            return left
        }

        private mutating func parseMultiplicative() -> EvalValue? {
            guard var left = parseUnary() else { return nil }

            while let token = peek() {
                switch token.kind {
                case .multiply:
                    advance()
                    guard let right = parseUnary() else { return nil }
                    hasComputation = true
                    left = EvalValue(value: left.value * right.value, isRelativePercent: false, percentRatio: 0)

                case .divide:
                    advance()
                    guard let right = parseUnary(), right.value != 0 else { return nil }
                    hasComputation = true
                    left = EvalValue(value: left.value / right.value, isRelativePercent: false, percentRatio: 0)

                case .percent:
                    // Binary modulo (`10 % 3`) when `%` is followed by a right-hand operand
                    if isBinaryModuloAtCurrentPosition() {
                        advance()
                        guard let right = parseUnary(), right.value != 0 else { return nil }
                        hasComputation = true
                        let rem = left.value.truncatingRemainder(dividingBy: right.value)
                        left = EvalValue(value: rem, isRelativePercent: false, percentRatio: 0)
                    } else {
                        return left
                    }

                case .identifier(let word) where word == "of":
                    // "20% of 350"
                    guard left.isRelativePercent else { return nil }
                    advance()
                    guard let right = parseUnary() else { return nil }
                    hasComputation = true
                    usedPercentage = true
                    left = EvalValue(
                        value: left.percentRatio * right.value,
                        isRelativePercent: false,
                        percentRatio: 0
                    )

                case .leftParen, .identifier:
                    // Implicit multiplication: e.g. `2(3+4)`, `(2+3)(4+5)`, `2pi`, `2sqrt(4)`
                    guard isImplicitMultiplicationAllowed(next: token) else { return left }
                    guard let right = parsePower() else { return nil }
                    hasComputation = true
                    left = EvalValue(value: left.value * right.value, isRelativePercent: false, percentRatio: 0)

                default:
                    return left
                }
            }

            return left
        }

        private func isImplicitMultiplicationAllowed(next: Token) -> Bool {
            switch next.kind {
            case .leftParen:
                return true
            case .identifier(let name):
                return name != "of"
            default:
                return false
            }
        }

        private func isBinaryModuloAtCurrentPosition() -> Bool {
            guard let percentToken = peek(0), percentToken.kind == .percent else { return false }
            guard let next = peek(1) else { return false }

            switch next.kind {
            case .number, .leftParen:
                return true
            case .identifier(let word):
                return word != "of"
            case .plus, .minus:
                // Only treat `% -3` as modulo when `%` was separated by whitespace and `-` attaches directly to operand
                if percentToken.hadLeadingWhitespace, let afterSign = peek(2), !afterSign.hadLeadingWhitespace {
                    switch afterSign.kind {
                    case .number, .leftParen, .identifier:
                        return true
                    default:
                        return false
                    }
                }
                return false
            default:
                return false
            }
        }

        private mutating func parseUnary() -> EvalValue? {
            guard let token = peek() else { return nil }
            switch token.kind {
            case .plus:
                advance()
                guard let operand = parseUnary() else { return nil }
                return operand
            case .minus:
                advance()
                guard let operand = parseUnary() else { return nil }
                return EvalValue(
                    value: -operand.value,
                    isRelativePercent: operand.isRelativePercent,
                    percentRatio: -operand.percentRatio
                )
            default:
                return parsePower()
            }
        }

        /// Right-associative exponentiation (`2 ^ 3 ^ 2 == 2 ^ 9 == 512`),
        /// with unary minus applying to the power (`-2 ^ 2 == -4`, `2 ^ -3 == 0.125`).
        private mutating func parsePower() -> EvalValue? {
            guard let base = parsePostfix() else { return nil }

            if let token = peek(), token.kind == .power {
                advance()
                guard let exponent = parseUnary() else { return nil }
                hasComputation = true
                let powered = pow(base.value, exponent.value)
                guard powered.isFinite else { return nil }
                return EvalValue(value: powered, isRelativePercent: false, percentRatio: 0)
            }

            return base
        }

        private mutating func parsePostfix() -> EvalValue? {
            guard var primary = parsePrimary() else { return nil }

            if let token = peek(), token.kind == .percent, !isBinaryModuloAtCurrentPosition() {
                advance()
                hasComputation = true
                usedPercentage = true
                let ratio = primary.value / 100.0
                primary = EvalValue(value: ratio, isRelativePercent: true, percentRatio: ratio)
            }

            return primary
        }

        private mutating func parsePrimary() -> EvalValue? {
            guard let token = peek() else { return nil }

            switch token.kind {
            case .number(let num):
                advance()
                return EvalValue(value: num, isRelativePercent: false, percentRatio: 0)

            case .leftParen:
                advance()
                guard let inner = parseExpression() else { return nil }
                guard let closing = peek(), closing.kind == .rightParen else { return nil }
                advance()
                return EvalValue(value: inner.value, isRelativePercent: false, percentRatio: 0)

            case .identifier(let name):
                advance()
                if name == "pi" {
                    return EvalValue(value: Double.pi, isRelativePercent: false, percentRatio: 0)
                }
                if name == "e" {
                    return EvalValue(value: M_E, isRelativePercent: false, percentRatio: 0)
                }
                if name == "of" {
                    return nil
                }

                // Function call: `func(expr)`
                guard let open = peek(), open.kind == .leftParen else { return nil }
                advance()
                guard let arg = parseExpression() else { return nil }
                guard let close = peek(), close.kind == .rightParen else { return nil }
                advance()

                guard let result = evaluateFunction(name, argument: arg.value) else { return nil }
                hasComputation = true
                return EvalValue(value: result, isRelativePercent: false, percentRatio: 0)

            default:
                return nil
            }
        }

        private func evaluateFunction(_ name: String, argument x: Double) -> Double? {
            let value: Double
            switch name {
            case "sqrt":
                guard x >= 0 else { return nil }
                value = Foundation.sqrt(x)
            case "abs":
                value = Swift.abs(x)
            case "sin":
                let raw = Foundation.sin(x)
                value = (Swift.abs(x) >= 1e-9 && Swift.abs(raw) < 1e-15) ? 0.0 : raw
            case "cos":
                let raw = Foundation.cos(x)
                value = (Swift.abs(x) >= 1e-9 && Swift.abs(raw) < 1e-15) ? 0.0 : raw
            case "tan":
                let cosVal = Foundation.cos(x)
                guard !(Swift.abs(x) >= 1e-9 && Swift.abs(cosVal) < 1e-15) else { return nil }
                let raw = Foundation.tan(x)
                value = (Swift.abs(x) >= 1e-9 && Swift.abs(raw) < 1e-15) ? 0.0 : raw
            case "log", "log10":
                guard x > 0 else { return nil }
                value = Foundation.log10(x)
            case "log2":
                guard x > 0 else { return nil }
                value = Foundation.log2(x)
            case "ln":
                guard x > 0 else { return nil }
                value = Foundation.log(x)
            case "round":
                value = Foundation.round(x)
            case "floor":
                value = Foundation.floor(x)
            case "ceil":
                value = Foundation.ceil(x)
            default:
                return nil
            }
            return value.isFinite ? value : nil
        }
    }
}
