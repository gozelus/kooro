import Foundation

/// Root cause classification when a finished meeting still has zero transcript segments.
public enum EmptyTranscriptReason: Equatable, Sendable {
    /// macOS Speech Recognition TCC permission is not `.authorized`.
    case speechPermissionDenied
    /// Local `.m4a` recording has audible audio energy (`peak > -48 dBFS`),
    /// but both live STT and offline rescue failed to produce text.
    case audioDetectedButTranscriptionFailed(peakDecibels: Float, errorDetail: String?)
    /// Local recording is silent (`peak <= -48 dBFS`) or missing.
    case noAudibleSpeech(peakDecibels: Float?)
}

/// Structured outcome produced when finalizing a meeting with zero transcript segments.
public struct EmptyTranscriptOutcome: Equatable, Sendable {
    public let reason: EmptyTranscriptReason
    public let timelineEntry: TimelineEntry
    public let bannerMessage: String
    public let notificationTitle: String
    public let notificationBody: String

    public init(
        reason: EmptyTranscriptReason,
        timelineEntry: TimelineEntry,
        bannerMessage: String,
        notificationTitle: String,
        notificationBody: String
    ) {
        self.reason = reason
        self.timelineEntry = timelineEntry
        self.bannerMessage = bannerMessage
        self.notificationTitle = notificationTitle
        self.notificationBody = notificationBody
    }
}

/// Post-meeting empty-transcript guard and diagnostic builder.
///
/// Prevents meetings with zero transcript segments from invoking an LLM, writing hallucinated
/// `summary.md` files, indexing junk into `FileMemoryVault`, or emitting misleading `已吸纳` footprints.
public enum MeetingPostProcessor {
    /// Minimum peak dBFS required to treat a recorded `.m4a` file as containing audible voice energy.
    public static let audibleSpeechPeakThresholdDecibels: Float = -48.0

    /// Returns `true` when an empty-transcript meeting has an audible `.m4a` file and Speech permission
    /// is granted, making chunked offline `.m4a` rescue transcription worthwhile.
    public static func shouldAttemptOfflineRescue(
        segments: [TranscriptSegment],
        hasAudioFile: Bool,
        speechAuthorized: Bool,
        peakDecibels: Float?
    ) -> Bool {
        guard segments.isEmpty, hasAudioFile, speechAuthorized, let peak = peakDecibels else {
            return false
        }
        return peak > audibleSpeechPeakThresholdDecibels
    }

    /// Classifies why a finished meeting produced zero transcript segments.
    public static func classifyEmptyTranscript(
        speechAuthorized: Bool,
        hasAudioFile: Bool,
        peakDecibels: Float?,
        recorderError: String?
    ) -> EmptyTranscriptReason {
        if !speechAuthorized {
            return .speechPermissionDenied
        }
        if hasAudioFile, let peak = peakDecibels, peak > audibleSpeechPeakThresholdDecibels {
            let trimmedError = recorderError?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .audioDetectedButTranscriptionFailed(
                peakDecibels: peak,
                errorDetail: (trimmedError?.isEmpty == false) ? trimmedError : nil
            )
        }
        return .noAudibleSpeech(peakDecibels: peakDecibels)
    }

    /// Records an honest, actionable diagnostic card into `timeline` when a meeting finishes with
    /// zero transcript segments (even after any offline rescue attempt).
    ///
    /// Strictly guarantees:
    /// - Does NOT call any LLM.
    /// - Does NOT create `summary.md`.
    /// - Does NOT index or assimilate anything into `FileMemoryVault`.
    /// - Attaches `memoryFootprints: []` and points `sourceFilePath` to `layout.audioFileURL.path`
    ///   so the user can click once to open/play the preserved recording.
    @discardableResult
    public static func recordEmptyTranscriptDiagnostic(
        record: MeetingRecord,
        layout: MeetingDirectoryLayout,
        endedAt: Date,
        speechAuthorized: Bool,
        peakDecibels: Float?,
        recorderError: String?,
        timeline: PersonalTimelineStore,
        now: Date = Date()
    ) -> EmptyTranscriptOutcome {
        let audioExists = record.hasAudioFile || FileManager.default.fileExists(atPath: layout.audioFileURL.path)
        let reason = classifyEmptyTranscript(
            speechAuthorized: speechAuthorized,
            hasAudioFile: audioExists,
            peakDecibels: peakDecibels,
            recorderError: recorderError
        )

        let audioSizeText = formattedFileSize(at: layout.audioFileURL)
        let durationLabel = formatDuration(seconds: Int(max(0, record.durationSeconds).rounded()))

        let timeFmt = DateFormatter()
        timeFmt.locale = Locale(identifier: "en_US_POSIX")
        timeFmt.dateFormat = "HH:mm"
        let timeRange = "\(timeFmt.string(from: record.startedAt)) – \(timeFmt.string(from: endedAt))"

        var lines: [String] = []
        lines.append("### 会议未生成纪要：\(record.title)（\(timeRange)）")
        lines.append("")

        if audioExists {
            let sizeSuffix = audioSizeText.map { "（\($0)）" } ?? ""
            lines.append("- **已保留本地录音**：时长 \(durationLabel)\(sizeSuffix)")
            lines.append("- **录音路径**：`\(layout.audioFileURL.path)`")
        } else {
            lines.append("- **录制时长**：\(durationLabel)（未检测到有效本地音频文件）")
        }

        let bannerMessage: String
        let notificationBody: String

        switch reason {
        case .speechPermissionDenied:
            lines.append("- **未转写原因**：系统未授予 Capi 语音识别权限，请前往 **系统设置 → 隐私与安全性 → 语音识别** 开启。")
            if let peak = peakDecibels, peak > audibleSpeechPeakThresholdDecibels {
                lines.append(String(format: "- **音频检测**：录音包含清晰声音（峰值 %.1f dBFS），音频已完整保留。", peak))
            }
            bannerMessage = "⚠ 缺少语音识别权限：已保留本地录音，未生成纪要"
            notificationBody = "已保留 \(durationLabel) 本地录音；请前往系统设置 → 隐私与安全性 → 语音识别开启权限"

        case .audioDetectedButTranscriptionFailed(let peak, let errorDetail):
            lines.append(
                String(
                    format: "- **未转写原因**：本地录音包含有效声音（峰值 %.1f dBFS），但实时与离线补录转写均未能提取出文字。",
                    peak
                )
            )
            if let errorDetail {
                lines.append("- **识别诊断**：\(errorDetail)")
            }
            lines.append("- **排查建议**：请检查 **系统设置 → 键盘 → 听写** 或中文离线语音模型状态，亦可直接打开本地录音复听。")
            bannerMessage = "⚠ 音频有声但未能完成转写：已保留本地录音，未生成纪要"
            notificationBody = "已保留 \(durationLabel) 本地录音，实时与离线转写均未产出文字，点击打开录音文件"

        case .noAudibleSpeech(let peak):
            if let peak {
                lines.append(
                    String(
                        format: "- **未转写原因**：音频能量过低（峰值 %.1f dBFS），未检测到有效人声，未能完成转写。",
                        peak
                    )
                )
            } else {
                lines.append("- **未转写原因**：音频能量过低或音频文件为空，未检测到有效人声。")
            }
            lines.append("- **排查建议**：请检查麦克风输入设备与静音状态。")
            bannerMessage = "⚠ 音频能量过低，未检测到有效人声，已跳过纪要生成"
            notificationBody = "录音时长 \(durationLabel) 未检测到有效人声，已跳过纪要生成与记忆库写入"
        }

        lines.append("- **记忆库保护**：本次空转写已跳过大模型总结，未生成 `summary.md`，也未写入本地记忆库。")

        let diagnosticMarkdown = lines.joined(separator: "\n")
        let entry = TimelineEntry(
            kind: .systemNotice,
            text: diagnosticMarkdown,
            viaLauncher: false,
            engineBadge: "会议录音诊断",
            memoryFootprints: [],
            sourceFilePath: audioExists ? layout.audioFileURL.path : layout.directoryURL.path,
            createdAt: now
        )
        timeline.append(entry)

        return EmptyTranscriptOutcome(
            reason: reason,
            timelineEntry: entry,
            bannerMessage: bannerMessage,
            notificationTitle: "会议未生成纪要：\(record.title)",
            notificationBody: notificationBody
        )
    }

    // MARK: - Formatting Helpers

    private static func formatDuration(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    private static func formattedFileSize(at url: URL) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let sizeNumber = attrs[.size] as? NSNumber,
              sizeNumber.int64Value > 0
        else {
            return nil
        }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: sizeNumber.int64Value)
    }
}
