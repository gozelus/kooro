import Foundation

/// Built-in Capi commands surfaced directly in the launcher alongside macOS applications.
public enum BuiltInCommand: String, CaseIterable, Codable, Hashable, Sendable {
    case clipboardHistory = "capi.builtin.clipboard-history"
    case windowManagement = "capi.builtin.window-management"
    case toggleMeeting = "capi.builtin.toggle-meeting"
    case openCockpit = "capi.builtin.open-cockpit"
    case settings = "capi.builtin.settings"

    public var displayName: String {
        switch self {
        case .clipboardHistory:
            return "剪贴板历史"
        case .windowManagement:
            return "窗口管理"
        case .toggleMeeting:
            return "开始/结束会议录音"
        case .openCockpit:
            return "私人助理驾驶舱"
        case .settings:
            return "Kooro 设置"
        }
    }

    public var alternateNames: [String] {
        switch self {
        case .clipboardHistory:
            return ["Clipboard History", "Clipboard", "Pasteboard", "剪贴板"]
        case .windowManagement:
            return ["Window Management", "Window Snap", "分屏", "窗口贴靠", "平铺窗口", "ckgl", "fp"]
        case .toggleMeeting:
            return ["记会", "会议录音", "开始记会", "结束记会", "Meeting Recorder"]
        case .openCockpit:
            return ["私人助理", "驾驶舱", "待办", "Agents", "Cockpit"]
        case .settings:
            return ["Kooro Settings", "Capi Settings", "Settings", "Preferences", "设置", "偏好设置"]
        }
    }

    public var symbolName: String {
        switch self {
        case .clipboardHistory:
            return "doc.on.clipboard.fill"
        case .windowManagement:
            return "macwindow.on.rectangle"
        case .toggleMeeting:
            return "waveform"
        case .openCockpit:
            return "sparkles"
        case .settings:
            return "gearshape.fill"
        }
    }
}

/// Discriminates between a discovered macOS `.app` bundle and a built-in Capi command.
public enum LauncherItemKind: Equatable, Hashable, Sendable, Codable {
    case application(bundleIdentifier: String?, bundleURL: URL)
    case builtIn(BuiltInCommand)
}

/// A searchable, launchable entry in Capi's Root Launcher.
public struct LauncherItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let kind: LauncherItemKind
    public let displayName: String
    public let alternateNames: [String]
    public let pinyinIndex: PinyinIndex
    /// Precomputed Pinyin indices aligned 1:1 with `alternateNames` (`nil` when an alternate name has no Han characters).
    public let alternatePinyinIndices: [PinyinIndex?]
    public var isRunning: Bool

    public init(
        id: String? = nil,
        kind: LauncherItemKind,
        displayName: String,
        alternateNames: [String] = [],
        pinyinIndex: PinyinIndex? = nil,
        alternatePinyinIndices: [PinyinIndex?]? = nil,
        isRunning: Bool = false
    ) {
        switch kind {
        case .application(let bundleIdentifier, let bundleURL):
            if let explicitID = id, !explicitID.isEmpty {
                self.id = explicitID
            } else if let bundleID = bundleIdentifier, !bundleID.isEmpty {
                self.id = bundleID
            } else {
                self.id = bundleURL.standardizedFileURL.path
            }
        case .builtIn(let command):
            self.id = id ?? command.rawValue
        }

        self.kind = kind
        self.displayName = displayName
        self.alternateNames = alternateNames
        self.pinyinIndex = pinyinIndex ?? PinyinEngine.index(for: displayName)
        if let provided = alternatePinyinIndices, provided.count == alternateNames.count {
            self.alternatePinyinIndices = provided
        } else {
            self.alternatePinyinIndices = alternateNames.map { alt in
                let idx = PinyinEngine.index(for: alt)
                return idx.hasHanCharacters ? idx : nil
            }
        }
        self.isRunning = isRunning
    }

    public var bundleIdentifier: String? {
        if case .application(let bundleID, _) = kind {
            return bundleID
        }
        return nil
    }

    public var bundleURL: URL? {
        if case .application(_, let url) = kind {
            return url
        }
        return nil
    }

    public var builtInCommand: BuiltInCommand? {
        if case .builtIn(let command) = kind {
            return command
        }
        return nil
    }

    public var isBuiltIn: Bool {
        if case .builtIn = kind { return true }
        return false
    }

    public var categoryLabel: String {
        isBuiltIn ? "内建" : "应用"
    }

    /// Standard built-in Capi launcher items (`剪贴板历史`, `开始/结束会议录音`, `私人助理驾驶舱`, and `Capi 设置`).
    public static var builtInItems: [LauncherItem] {
        BuiltInCommand.allCases.map { command in
            LauncherItem(
                id: command.rawValue,
                kind: .builtIn(command),
                displayName: command.displayName,
                alternateNames: command.alternateNames,
                isRunning: false
            )
        }
    }
}

/// Alias matching design/module naming.
public typealias AppItem = LauncherItem

/// A launcher item paired with its search match metadata and combined ranking score.
public struct RankedLauncherItem: Identifiable, Equatable, Sendable {
    public var id: String { item.id }
    public let item: LauncherItem
    public let match: SearchMatchResult?
    public let totalScore: Double

    public init(item: LauncherItem, match: SearchMatchResult?, totalScore: Double) {
        self.item = item
        self.match = match
        self.totalScore = totalScore
    }
}

public extension SearchMatcher {
    /// Matches a single `LauncherItem` using its precomputed `PinyinIndex`, `alternateNames`, and `alternatePinyinIndices`.
    static func match(query: String, item: LauncherItem) -> SearchMatchResult? {
        match(
            query: query,
            displayName: item.displayName,
            alternateNames: item.alternateNames,
            pinyinIndex: item.pinyinIndex,
            alternatePinyinIndices: item.alternatePinyinIndices,
            allowFuzzy: !item.isBuiltIn
        )
    }

    /// Ranks `items` for `query` incorporating half-life decayed frecency boosts.
    ///
    /// - For an empty query: sorts by frecency score descending (for `常用`), then running status, then built-in/name.
    /// - For a non-empty query: filters to matching items and orders by `match.score + frecencyBoost`.
    static func rank(
        items: [LauncherItem],
        query: String,
        frecencyStore: FrecencyStore? = nil,
        at now: Date = Date()
    ) -> [RankedLauncherItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            let scores = frecencyStore?.allScores(at: now) ?? [:]
            return items
                .map { item in
                    let frecency = scores[item.id] ?? 0.0
                    let runningBoost = item.isRunning ? 0.01 : 0.0
                    return RankedLauncherItem(
                        item: item,
                        match: nil,
                        totalScore: frecency + runningBoost
                    )
                }
                .sorted { lhs, rhs in
                    if lhs.totalScore != rhs.totalScore {
                        return lhs.totalScore > rhs.totalScore
                    }
                    if lhs.item.isBuiltIn != rhs.item.isBuiltIn {
                        return !lhs.item.isBuiltIn
                    }
                    return lhs.item.displayName.localizedCaseInsensitiveCompare(rhs.item.displayName) == .orderedAscending
                }
        }

        var ranked: [RankedLauncherItem] = []
        ranked.reserveCapacity(items.count)

        for item in items {
            guard let result = match(query: trimmed, item: item) else { continue }
            let boost = frecencyStore?.searchBoost(for: item.id, at: now) ?? 0.0
            let runningTieBreaker = item.isRunning ? 2.0 : 0.0
            ranked.append(
                RankedLauncherItem(
                    item: item,
                    match: result,
                    totalScore: result.score + boost + runningTieBreaker
                )
            )
        }

        return ranked.sorted { lhs, rhs in
            if lhs.totalScore != rhs.totalScore {
                return lhs.totalScore > rhs.totalScore
            }
            return lhs.item.displayName.localizedCaseInsensitiveCompare(rhs.item.displayName) == .orderedAscending
        }
    }
}
