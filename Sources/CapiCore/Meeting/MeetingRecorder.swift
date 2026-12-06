@preconcurrency import AVFoundation
import CoreAudio
import Foundation
@preconcurrency import Speech

/// Errors thrown by `MeetingRecorder` when local microphone capture cannot start.
public enum MeetingRecorderError: Error, LocalizedError, Sendable {
    case alreadyRecording
    case invalidInputFormat
    case audioFileCreationFailed(String)
    case audioEngineStartFailed(String)

    public var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            return "会议录音已在进行中。"
        case .invalidInputFormat:
            return "无法获取有效的麦克风音频格式。"
        case .audioFileCreationFailed(let detail):
            return "无法创建录音文件：\(detail)"
        case .audioEngineStartFailed(let detail):
            return "无法启动麦克风录音引擎：\(detail)"
        }
    }
}

/// Thread-safe, hardware-independent dual-stream audio mixer that converts both local microphone
/// and remote system audio streams into unified 16 kHz mono Float32 non-interleaved PCM, buffers
/// remote audio in a bounded ring queue (~2s capacity), blends both streams with soft saturation
/// (`mixed = tanh((mic + sys) * 0.9)`), and writes a single 48 kbps mono AAC `.m4a` recording.
///
/// Crash-safe & non-blocking:
/// - When system audio is absent or silent, missing samples are smoothly padded with `0` so the
///   microphone recording clock never stalls.
/// - When system audio arrives with no active microphone input (or leaves trailing samples at
///   session end), remaining system samples are flushed cleanly into the `.m4a` file.
public final class DualStreamAudioMixer: @unchecked Sendable {
    public static let targetSampleRate: Double = 16_000
    public static let targetChannelCount: AVAudioChannelCount = 1
    public static let targetBitRate: Int = 48_000
    public static let defaultSystemBufferDuration: TimeInterval = 2.0

    public let outputFileURL: URL
    public let targetPCMFormat: AVAudioFormat
    public let maxSystemBufferSamples: Int

    private let stateLock = NSLock()
    private let micConverterLock = NSLock()
    private let systemConverterLock = NSLock()

    private var audioFile: AVAudioFile?
    private var micConverter: AVAudioConverter?
    private var systemConverter: AVAudioConverter?
    private var systemRingBuffer: FloatRingBuffer
    private var hasReceivedMicAudio: Bool = false
    private var lastMicWriteUptime: TimeInterval = 0
    private var framesWrittenCount: Int64 = 0

    public init(
        outputFileURL: URL,
        micInputFormat: AVAudioFormat? = nil,
        systemBufferDuration: TimeInterval = DualStreamAudioMixer.defaultSystemBufferDuration,
        bitRate: Int = DualStreamAudioMixer.targetBitRate
    ) throws {
        guard let pcmFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Self.targetSampleRate,
            channels: Self.targetChannelCount,
            interleaved: false
        ) else {
            throw MeetingRecorderError.invalidInputFormat
        }

        self.outputFileURL = outputFileURL
        self.targetPCMFormat = pcmFormat
        let capacitySamples = max(
            1_600,
            Int((Self.targetSampleRate * max(0.25, systemBufferDuration)).rounded())
        )
        self.maxSystemBufferSamples = capacitySamples
        self.systemRingBuffer = FloatRingBuffer(capacity: capacitySamples)

        let aacSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: Self.targetSampleRate,
            AVNumberOfChannelsKey: Int(Self.targetChannelCount),
            AVEncoderBitRateKey: max(16_000, bitRate)
        ]

        do {
            self.audioFile = try AVAudioFile(
                forWriting: outputFileURL,
                settings: aacSettings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
        } catch {
            throw MeetingRecorderError.audioFileCreationFailed(error.localizedDescription)
        }

        if let micInputFormat, !Self.formatsMatch(micInputFormat, pcmFormat) {
            self.micConverter = AVAudioConverter(from: micInputFormat, to: pcmFormat)
        }
    }

    /// Constructs a clean, standardized 16 kHz mono non-interleaved Float32 `AVAudioPCMBuffer`
    /// suitable for feeding `SFSpeechAudioBufferRecognitionRequest` across both mic and system audio tracks.
    public static func makeMono16kPCMBuffer(from samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let format = AVAudioFormat(
                  commonFormat: .pcmFormatFloat32,
                  sampleRate: targetSampleRate,
                  channels: targetChannelCount,
                  interleaved: false
              ),
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: format,
                  frameCapacity: AVAudioFrameCount(samples.count)
              ),
              let dst = buffer.floatChannelData?[0]
        else {
            return nil
        }

        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            guard let baseAddress = src.baseAddress else { return }
            dst.update(from: baseAddress, count: samples.count)
        }
        return buffer
    }

    /// Number of unread 16 kHz mono system audio samples currently queued in the ring buffer.
    public var bufferedSystemSampleCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return systemRingBuffer.count
    }

    /// Total number of mixed 16 kHz mono frames written to the `.m4a` file so far.
    public var totalFramesWritten: Int64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        return framesWrittenCount
    }

    /// Converts an incoming system audio `AVAudioPCMBuffer` to 16 kHz mono Float32 PCM,
    /// enqueues it into the bounded system ring buffer, and returns the converted mono samples
    /// so callers (e.g., `SpeakerClusterer`) can reuse them without a second conversion.
    @discardableResult
    public func pushSystemBuffer(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let converted = convertToTargetMono(
            buffer: buffer,
            converterLock: systemConverterLock,
            converter: &systemConverter
        )
        if !converted.isEmpty {
            pushSystemSamples(converted)
        }
        return converted
    }

    /// Enqueues already-normalized 16 kHz mono Float32 system audio samples into the ring buffer.
    public func pushSystemSamples(_ samples: [Float]) {
        guard !samples.isEmpty else { return }

        stateLock.lock()
        defer { stateLock.unlock() }

        guard audioFile != nil else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let micInactive = !hasReceivedMicAudio || (now - lastMicWriteUptime > 0.75)

        if micInactive && (systemRingBuffer.count + samples.count > systemRingBuffer.capacity) {
            // Rare fallback: system audio is arriving without active microphone clock.
            // Drain older queued samples directly to the file (mixed with 0) so audio isn't dropped.
            let neededSpace = (systemRingBuffer.count + samples.count) - systemRingBuffer.capacity
            let drainCount = min(systemRingBuffer.count, max(neededSpace, 4096))
            if drainCount > 0 {
                let drained = systemRingBuffer.pop(count: drainCount)
                writeSystemOnlyLocked(drained)
            }
        }

        systemRingBuffer.push(samples)
    }

    /// Converts an incoming microphone `AVAudioPCMBuffer` to 16 kHz mono Float32 PCM,
    /// pulls equal-length samples from the system ring buffer (0-padding when silent),
    /// mixes both streams with `tanh((mic + sys) * 0.9)`, writes to `.m4a`, and returns
    /// the converted microphone mono samples.
    @discardableResult
    public func processMicBuffer(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let converted = convertToTargetMono(
            buffer: buffer,
            converterLock: micConverterLock,
            converter: &micConverter
        )
        if !converted.isEmpty {
            processMicSamples(converted)
        }
        return converted
    }

    /// Mixes already-normalized 16 kHz mono Float32 microphone samples with an equal-length
    /// slice popped from the system ring buffer (0-padded when empty) and writes to `.m4a`.
    public func processMicSamples(_ micSamples: [Float]) {
        guard !micSamples.isEmpty else { return }

        stateLock.lock()
        defer { stateLock.unlock() }

        guard let file = audioFile else { return }

        hasReceivedMicAudio = true
        lastMicWriteUptime = ProcessInfo.processInfo.systemUptime

        let frameCount = micSamples.count
        var sysSamples = [Float](repeating: 0, count: frameCount)
        _ = systemRingBuffer.pop(into: &sysSamples, count: frameCount)

        guard let outBuffer = AVAudioPCMBuffer(
            pcmFormat: targetPCMFormat,
            frameCapacity: AVAudioFrameCount(frameCount)
        ),
              let dst = outBuffer.floatChannelData?[0]
        else {
            return
        }

        outBuffer.frameLength = AVAudioFrameCount(frameCount)
        for i in 0..<frameCount {
            let sum = (micSamples[i] + sysSamples[i]) * 0.9
            dst[i] = tanhf(sum)
        }

        do {
            try file.write(from: outBuffer)
            framesWrittenCount += Int64(frameCount)
        } catch {
            // Avoid crashing the real-time audio callback on transient disk errors.
        }
    }

    /// Flushes any trailing unread system audio samples (mixed with silence) into the `.m4a` file.
    public func flushRemainingSystemAudio() {
        stateLock.lock()
        defer { stateLock.unlock() }
        flushRemainingSystemAudioLocked()
    }

    /// Flushes any remaining buffered system audio and closes/finalizes the `.m4a` file.
    public func close() {
        stateLock.lock()
        defer { stateLock.unlock() }
        flushRemainingSystemAudioLocked()
        audioFile = nil
    }

    // MARK: - Private Helpers

    private func flushRemainingSystemAudioLocked() {
        guard audioFile != nil else {
            systemRingBuffer.clear()
            return
        }
        let chunkSize = 4096
        while systemRingBuffer.count > 0 {
            let drained = systemRingBuffer.pop(count: min(chunkSize, systemRingBuffer.count))
            if drained.isEmpty { break }
            writeSystemOnlyLocked(drained)
        }
    }

    private func writeSystemOnlyLocked(_ sysSamples: [Float]) {
        guard let file = audioFile, !sysSamples.isEmpty else { return }
        let frameCount = sysSamples.count
        guard let outBuffer = AVAudioPCMBuffer(
            pcmFormat: targetPCMFormat,
            frameCapacity: AVAudioFrameCount(frameCount)
        ),
              let dst = outBuffer.floatChannelData?[0]
        else {
            return
        }

        outBuffer.frameLength = AVAudioFrameCount(frameCount)
        for i in 0..<frameCount {
            dst[i] = tanhf(sysSamples[i] * 0.9)
        }

        do {
            try file.write(from: outBuffer)
            framesWrittenCount += Int64(frameCount)
        } catch {
            // Avoid crashing on transient disk errors.
        }
    }

    private func convertToTargetMono(
        buffer: AVAudioPCMBuffer,
        converterLock: NSLock,
        converter: inout AVAudioConverter?
    ) -> [Float] {
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return [] }

        // Fast path: already in unified 16 kHz mono Float32 non-interleaved PCM.
        if Self.formatsMatch(buffer.format, targetPCMFormat),
           let channelData = buffer.floatChannelData?[0]
        {
            return Array(UnsafeBufferPointer(start: channelData, count: frameCount))
        }

        converterLock.lock()
        defer { converterLock.unlock() }

        let activeConverter: AVAudioConverter
        if let existing = converter, Self.formatsMatch(existing.inputFormat, buffer.format) {
            activeConverter = existing
        } else {
            guard let created = AVAudioConverter(from: buffer.format, to: targetPCMFormat) else {
                return []
            }
            converter = created
            activeConverter = created
        }

        let ratio = targetPCMFormat.sampleRate / max(1.0, buffer.format.sampleRate)
        let outputCapacity = max(64, AVAudioFrameCount(ceil(Double(frameCount) * ratio)) + 128)
        guard let convertedBuffer = AVAudioPCMBuffer(
            pcmFormat: targetPCMFormat,
            frameCapacity: outputCapacity
        ) else {
            return []
        }

        var conversionError: NSError?
        let inputBox = OneShotPCMBufferBox(buffer)
        let status = activeConverter.convert(to: convertedBuffer, error: &conversionError) { _, outStatus in
            guard let next = inputBox.take() else {
                outStatus.pointee = .noDataNow
                return nil
            }
            outStatus.pointee = .haveData
            return next
        }

        guard status != .error,
              conversionError == nil,
              convertedBuffer.frameLength > 0,
              let channelData = convertedBuffer.floatChannelData?[0]
        else {
            return []
        }

        return Array(UnsafeBufferPointer(start: channelData, count: Int(convertedBuffer.frameLength)))
    }

    private static func formatsMatch(_ lhs: AVAudioFormat, _ rhs: AVAudioFormat) -> Bool {
        lhs.sampleRate == rhs.sampleRate
            && lhs.channelCount == rhs.channelCount
            && lhs.commonFormat == rhs.commonFormat
            && lhs.isInterleaved == rhs.isInterleaved
    }
}

/// Bounded FIFO ring buffer of `Float` PCM samples. Caller synchronizes access via `NSLock`.
private struct FloatRingBuffer {
    private var storage: [Float]
    private var readIndex: Int = 0
    private var writeIndex: Int = 0
    private(set) var count: Int = 0

    let capacity: Int

    init(capacity: Int) {
        let validCapacity = max(1, capacity)
        self.capacity = validCapacity
        self.storage = Array(repeating: 0, count: validCapacity)
    }

    mutating func push(_ samples: [Float]) {
        guard !samples.isEmpty else { return }

        if samples.count >= capacity {
            let start = samples.count - capacity
            for i in 0..<capacity {
                storage[i] = samples[start + i]
            }
            readIndex = 0
            writeIndex = 0
            count = capacity
            return
        }

        let overflow = (count + samples.count) - capacity
        if overflow > 0 {
            readIndex = (readIndex + overflow) % capacity
            count -= overflow
        }

        var remaining = samples.count
        var srcOffset = 0
        while remaining > 0 {
            let chunk = min(remaining, capacity - writeIndex)
            for i in 0..<chunk {
                storage[writeIndex + i] = samples[srcOffset + i]
            }
            writeIndex = (writeIndex + chunk) % capacity
            count += chunk
            srcOffset += chunk
            remaining -= chunk
        }
    }

    /// Pops up to `requestedCount` samples into `destination[0..<actual]`, leaving any tail elements untouched (0-padded by caller).
    @discardableResult
    mutating func pop(into destination: inout [Float], count requestedCount: Int) -> Int {
        let toRead = min(min(requestedCount, destination.count), count)
        guard toRead > 0 else { return 0 }

        var remaining = toRead
        var dstOffset = 0
        while remaining > 0 {
            let chunk = min(remaining, capacity - readIndex)
            for i in 0..<chunk {
                destination[dstOffset + i] = storage[readIndex + i]
            }
            readIndex = (readIndex + chunk) % capacity
            count -= chunk
            dstOffset += chunk
            remaining -= chunk
        }
        return toRead
    }

    mutating func pop(count requestedCount: Int) -> [Float] {
        let toRead = min(requestedCount, count)
        guard toRead > 0 else { return [] }
        var out = [Float](repeating: 0, count: toRead)
        _ = pop(into: &out, count: toRead)
        return out
    }

    mutating func clear() {
        readIndex = 0
        writeIndex = 0
        count = 0
    }
}

/// Native dual-stream meeting recorder and on-device speech transcriber managing
/// `~/.capi/memory/meetings/<id>/` (`recording.m4a`, `transcript.md`, `metadata.json`).
///
/// - Unified recording: `DualStreamAudioMixer` mixes the local microphone track (`.me`) and
///   CoreAudio Process Tap system output track (`.counterpart`) into a single 48 kbps mono AAC `.m4a`
///   with soft saturation (`tanh((mic + sys) * 0.9)`).
/// - Multi-speaker diarization: `SpeakerClusterer` (pure `Accelerate`/`vDSP`) clusters remote
///   speakers into `参会人 A` ~ `参会人 F` using a rolling 2s PCM window; optional local speaker
///   clustering (`clusterLocalSpeakers`) is reserved for offline conference room setups.
/// - Graceful degradation: if system audio capture is unavailable or unauthorized, microphone
///   recording continues uninterrupted.
@MainActor
public final class MeetingRecorder: ObservableObject {
    public let meetingsBaseDirectory: URL
    public let locale: Locale
    public let audioRetentionInterval: TimeInterval
    public let transcriptRetentionInterval: TimeInterval
    public let clusterLocalSpeakers: Bool
    public let counterpartSpeakerClusterer: SpeakerClusterer

    @Published public private(set) var isRecording: Bool = false
    @Published public private(set) var isSystemAudioCaptured: Bool = false
    @Published public private(set) var currentRecord: MeetingRecord?
    @Published public private(set) var currentLayout: MeetingDirectoryLayout?
    @Published public private(set) var segments: [TranscriptSegment] = []
    @Published public private(set) var partialMeText: String = ""
    @Published public private(set) var partialCounterpartText: String = ""
    @Published public private(set) var lastErrorMessage: String?

    /// Optional hook invoked on the main actor whenever a finalized segment is flushed to disk.
    public var onSegmentFinalized: ((TranscriptSegment) -> Void)?

    /// Proactive task rotation interval (~50s) to avoid Apple's ~60s `SFSpeechRecognitionTask` timeout.
    public static let speechTaskRotationIntervalSeconds: TimeInterval = 50
    /// Chunk duration (~45s) for offline `.m4a` rescue transcription.
    public static let offlineTranscriptionChunkSeconds: TimeInterval = 45

    private let localSpeakerClusterer: SpeakerClusterer?
    private var audioEngine: AVAudioEngine?
    private var dualStreamMixer: DualStreamAudioMixer?
    private var micSpeechSink: SpeechBufferSink?
    private var counterpartSpeechSink: SpeechBufferSink?
    private var systemAudioTap: (any SystemAudioTapHandle)?

    private var onDeviceFailedSpeakers: Set<MeetingSpeaker> = []
    private var consecutiveEmptyFailures: [MeetingSpeaker: Int] = [:]
    private var lastErrorLogUptime: [MeetingSpeaker: TimeInterval] = [:]

    private var micRecognizer: SFSpeechRecognizer?
    private var micRecognitionTask: SFSpeechRecognitionTask?
    private var micTaskStartOffset: TimeInterval = 0
    private var micTaskGeneration: Int = 0
    private var micTaskUsedOnDevice: Bool = false
    private var micTaskReceivedText: Bool = false
    private var micRestartTask: Task<Void, Never>?
    private var micRotationTask: Task<Void, Never>?

    private var counterpartRecognizer: SFSpeechRecognizer?
    private var counterpartRecognitionTask: SFSpeechRecognitionTask?
    private var counterpartTaskStartOffset: TimeInterval = 0
    private var counterpartTaskGeneration: Int = 0
    private var counterpartTaskUsedOnDevice: Bool = false
    private var counterpartTaskReceivedText: Bool = false
    private var counterpartRestartTask: Task<Void, Never>?
    private var counterpartRotationTask: Task<Void, Never>?

    private var sessionStartDate: Date?

    public init(
        meetingsBaseDirectory: URL = MeetingDirectoryLayout.defaultMeetingsRootDirectory,
        locale: Locale = Locale(identifier: "zh-CN"),
        audioRetentionInterval: TimeInterval = MeetingRecord.defaultAudioRetentionInterval,
        transcriptRetentionInterval: TimeInterval = MeetingRecord.defaultTranscriptRetentionInterval,
        clusterLocalSpeakers: Bool = false
    ) {
        self.meetingsBaseDirectory = meetingsBaseDirectory
        self.locale = locale
        self.audioRetentionInterval = audioRetentionInterval
        self.transcriptRetentionInterval = transcriptRetentionInterval
        self.clusterLocalSpeakers = clusterLocalSpeakers
        self.counterpartSpeakerClusterer = SpeakerClusterer()
        self.localSpeakerClusterer = clusterLocalSpeakers
            ? SpeakerClusterer(speakerLabels: ["本地发言人 A", "本地发言人 B", "本地发言人 C", "本地发言人 D", "本地发言人 E", "本地发言人 F"])
            : nil
    }

    // MARK: - Permissions

    /// Returns whether macOS Speech Recognition TCC permission is currently `.authorized`.
    public static var isSpeechRecognitionAuthorized: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized
    }

    /// Requests microphone and speech recognition permissions asynchronously.
    public static func requestPermissions() async -> (microphone: Bool, speech: Bool) {
        let micGranted = await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
        let speechGranted = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        return (micGranted, speechGranted)
    }

    // MARK: - Session Lifecycle

    /// Initializes the on-disk meeting folder, `transcript.md` frontmatter header, and initial `metadata.json`.
    /// Separated from hardware capture so tests and headless flows can also drive crash-safe flushing directly.
    @discardableResult
    public func prepareSession(
        title: String,
        startedAt: Date = Date(),
        meetingID: String? = nil
    ) throws -> (record: MeetingRecord, layout: MeetingDirectoryLayout) {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmedTitle.isEmpty ? "未命名会议" : trimmedTitle
        let baseID = meetingID ?? MeetingRecord.makeID(title: resolvedTitle, startedAt: startedAt)
        let resolvedID: String = {
            if meetingID != nil {
                return baseID
            }
            let fm = FileManager.default
            var candidate = baseID
            var suffix = 2
            while fm.fileExists(
                atPath: meetingsBaseDirectory.appendingPathComponent(candidate, isDirectory: true).path
            ) {
                candidate = "\(baseID)-\(suffix)"
                suffix += 1
            }
            return candidate
        }()

        let layout = MeetingDirectoryLayout(baseDirectory: meetingsBaseDirectory, meetingID: resolvedID)
        try FileManager.default.createDirectory(at: layout.directoryURL, withIntermediateDirectories: true)

        let record = MeetingRecord(
            id: resolvedID,
            title: resolvedTitle,
            startedAt: startedAt,
            durationSeconds: 0,
            hasAudioFile: false,
            isPinned: false,
            audioExpiresAt: startedAt.addingTimeInterval(audioRetentionInterval),
            transcriptExpiresAt: startedAt.addingTimeInterval(transcriptRetentionInterval),
            summaryPreview: "",
            extractedTodoCount: 0
        )

        let header = MeetingTranscriptSerializer.renderHeader(for: record)
        if let headerData = header.data(using: .utf8) {
            try headerData.write(to: layout.transcriptFileURL, options: .atomic)
        }

        counterpartSpeakerClusterer.reset()
        localSpeakerClusterer?.reset()
        resetSpeechRetryState()

        self.currentRecord = record
        self.currentLayout = layout
        self.segments = []
        self.partialMeText = ""
        self.partialCounterpartText = ""
        self.sessionStartDate = startedAt
        self.lastErrorMessage = nil

        try persistMetadata(record, to: layout.metadataFileURL)
        return (record, layout)
    }

    /// Starts dual-stream audio capture (mixed mic + system `.m4a` + on-device `.me` STT,
    /// and optional system audio `.counterpart` STT + multi-speaker clustering).
    @discardableResult
    public func startRecording(
        title: String,
        startedAt: Date = Date(),
        enableSystemAudio: Bool = true
    ) throws -> MeetingRecord {
        guard !isRecording else {
            throw MeetingRecorderError.alreadyRecording
        }

        let (record, layout) = try prepareSession(title: title, startedAt: startedAt)

        do {
            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let inputFormat = inputNode.outputFormat(forBus: 0)
            guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
                throw MeetingRecorderError.invalidInputFormat
            }

            let mixer = try DualStreamAudioMixer(
                outputFileURL: layout.audioFileURL,
                micInputFormat: inputFormat
            )
            let micSink = SpeechBufferSink()
            self.dualStreamMixer = mixer
            self.micSpeechSink = micSink

            let localClusterer = self.localSpeakerClusterer
            inputNode.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { buffer, _ in
                let mono16k = mixer.processMicBuffer(buffer)
                if !mono16k.isEmpty {
                    if let cleanBuffer = DualStreamAudioMixer.makeMono16kPCMBuffer(from: mono16k) {
                        micSink.append(cleanBuffer)
                    }
                    if let localClusterer {
                        localClusterer.pushAudio(mono16k)
                    }
                }
            }

            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.isRecording = true

            // Start speech recognizer for the local mic channel (.me) after audio capture is live.
            startSpeechRecognition(for: .me)

            // Attempt CoreAudio system output tap (.counterpart) with graceful fallback.
            if enableSystemAudio {
                startSystemAudioCaptureIfAvailable()
            } else {
                self.isSystemAudioCaptured = false
            }

            return record
        } catch {
            tearDownAudioPipeline()
            self.isRecording = false
            self.isSystemAudioCaptured = false
            self.lastErrorMessage = error.localizedDescription
            if let recorderError = error as? MeetingRecorderError {
                throw recorderError
            }
            throw MeetingRecorderError.audioEngineStartFailed(error.localizedDescription)
        }
    }

    /// Stops recording, flushes any in-flight partial transcripts to `transcript.md`,
    /// closes `recording.m4a`, and writes final `metadata.json`.
    @discardableResult
    public func stopRecording(endedAt: Date = Date()) -> MeetingRecord? {
        flushPendingPartials(now: endedAt)
        tearDownAudioPipeline()

        isRecording = false
        isSystemAudioCaptured = false

        return finalizeSession(endedAt: endedAt)
    }

    /// Updates and persists final metadata for the active session (usable both after audio capture and in headless tests).
    @discardableResult
    public func finalizeSession(endedAt: Date = Date()) -> MeetingRecord? {
        guard var record = currentRecord, let layout = currentLayout else {
            return nil
        }

        let elapsed = max(0, endedAt.timeIntervalSince(record.startedAt))
        record.durationSeconds = elapsed
        if let attrs = try? FileManager.default.attributesOfItem(atPath: layout.audioFileURL.path),
           let size = attrs[.size] as? NSNumber
        {
            record.hasAudioFile = size.int64Value > 0
        } else {
            record.hasAudioFile = FileManager.default.fileExists(atPath: layout.audioFileURL.path)
        }

        self.currentRecord = record
        try? persistMetadata(record, to: layout.metadataFileURL)
        return record
    }

    // MARK: - Incremental Crash-Safe Flushing

    /// Appends a finalized transcript segment to memory, flushes it immediately to `transcript.md`,
    /// and updates `metadata.json` so a crash never loses already-transcribed utterances.
    public func appendFinalizedSegment(_ segment: TranscriptSegment, now: Date = Date()) {
        let trimmed = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let cleanedSegment = TranscriptSegment(
            id: segment.id,
            speaker: segment.speaker,
            offsetSeconds: segment.offsetSeconds,
            text: trimmed,
            speakerLabel: segment.speakerLabel
        )
        segments.append(cleanedSegment)
        onSegmentFinalized?(cleanedSegment)

        guard let layout = currentLayout else { return }

        let lineData = Data((cleanedSegment.markdownLine + "\n").utf8)
        do {
            if FileManager.default.fileExists(atPath: layout.transcriptFileURL.path) {
                let handle = try FileHandle(forWritingTo: layout.transcriptFileURL)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: lineData)
                try handle.synchronize()
            } else if let record = currentRecord {
                let full = MeetingTranscriptSerializer.renderMarkdown(record: record, segments: segments)
                try Data(full.utf8).write(to: layout.transcriptFileURL, options: .atomic)
            }
        } catch {
            lastErrorMessage = error.localizedDescription
        }

        if var record = currentRecord {
            record.durationSeconds = max(record.durationSeconds, max(0, now.timeIntervalSince(record.startedAt)))
            currentRecord = record
            try? persistMetadata(record, to: layout.metadataFileURL)
        }
    }

    // MARK: - System Audio Tap (.counterpart)

    private func startSystemAudioCaptureIfAvailable() {
        guard #available(macOS 14.2, *) else {
            self.isSystemAudioCaptured = false
            return
        }

        let sink = SpeechBufferSink()
        self.counterpartSpeechSink = sink

        do {
            let tapSession = try SystemAudioTapSession(
                sink: sink,
                mixer: dualStreamMixer,
                speakerClusterer: counterpartSpeakerClusterer
            )
            self.systemAudioTap = tapSession
            self.isSystemAudioCaptured = true
            startSpeechRecognition(for: .counterpart)
        } catch {
            // Graceful fallback: keep recording the local mic cleanly without failing the session.
            self.counterpartSpeechSink = nil
            self.systemAudioTap = nil
            self.isSystemAudioCaptured = false
            self.lastErrorMessage = error.localizedDescription
        }
    }

    // MARK: - Audio Peak Measurement & Offline Rescue Transcription

    /// Safely measures the peak audio amplitude in dBFS (`<= 0.0`, clamped at `-120.0` for digital silence)
    /// of a recorded `.m4a` / `.wav` file using bounded streaming `AVAudioFile` reads.
    /// Returns `nil` if the file is missing, unreadable, or contains zero audio frames.
    public nonisolated static func measureAudioPeakDecibels(at url: URL) -> Float? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }

        do {
            let audioFile = try AVAudioFile(forReading: url)
            guard audioFile.length > 0 else {
                return nil
            }

            let processingFormat = audioFile.processingFormat
            let chunkFrames: AVAudioFrameCount = 32_768
            guard let buffer = AVAudioPCMBuffer(pcmFormat: processingFormat, frameCapacity: chunkFrames) else {
                return nil
            }

            var peak: Float = 0
            var totalFramesRead: Int64 = 0

            while audioFile.framePosition < audioFile.length {
                let remaining = audioFile.length - audioFile.framePosition
                let toRead = AVAudioFrameCount(min(Int64(chunkFrames), remaining))
                if toRead == 0 { break }

                buffer.frameLength = 0
                try audioFile.read(into: buffer, frameCount: toRead)
                let framesRead = Int(buffer.frameLength)
                if framesRead == 0 { break }
                totalFramesRead += Int64(framesRead)

                if let channelData = buffer.floatChannelData {
                    let channelCount = Int(processingFormat.channelCount)
                    for ch in 0..<channelCount {
                        let samples = channelData[ch]
                        for i in 0..<framesRead {
                            let sample = samples[i]
                            if sample.isFinite {
                                let magnitude = abs(sample)
                                if magnitude > peak {
                                    peak = magnitude
                                }
                            }
                        }
                    }
                }
            }

            guard totalFramesRead > 0 else {
                return nil
            }
            if peak <= 1e-6 {
                return -120.0
            }
            return max(-120.0, 20.0 * log10f(peak))
        } catch {
            return nil
        }
    }

    /// Attempts chunked (~45s) offline transcription of `recording.m4a` when `segments.isEmpty`
    /// and macOS Speech Recognition permission is `.authorized`.
    /// Automatically falls back from `requiresOnDeviceRecognition = true` to `false` when on-device
    /// assets are missing or fail with empty results, and writes rescued segments back to `transcript.md`.
    @discardableResult
    public func transcribeRecordedFileIfNeeded(at url: URL) async -> [TranscriptSegment] {
        guard segments.isEmpty else {
            return segments
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return []
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return []
        }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            lastErrorMessage = "系统语音识别服务不可用，无法执行本地录音补录转写。"
            return []
        }

        let chunkDuration = Self.offlineTranscriptionChunkSeconds
        let readerTask = Task.detached(priority: .userInitiated) {
            try? Mono16kChunkReader(url: url, chunkDurationSeconds: chunkDuration)
        }
        guard let reader = await readerTask.value else {
            lastErrorMessage = "无法读取本地录音文件执行补录转写。"
            return []
        }

        var useOnDevice = recognizer.supportsOnDeviceRecognition
            && !onDeviceFailedSpeakers.contains(.me)
            && !onDeviceFailedSpeakers.contains(.counterpart)
        var rescuedSegments: [TranscriptSegment] = []

        while !Task.isCancelled {
            let nextChunkTask = Task.detached(priority: .userInitiated) {
                reader.nextChunk()
            }
            guard let chunk = await nextChunkTask.value else {
                break
            }

            // Skip near-silent chunks (< -54 dBFS) to avoid unnecessary recognizer errors.
            var chunkPeak: Float = 0
            for sample in chunk.samples where sample.isFinite {
                let mag = abs(sample)
                if mag > chunkPeak { chunkPeak = mag }
            }
            guard chunkPeak > 0.002 else {
                continue
            }

            var attempt = await recognizeOfflineChunk(
                samples: chunk.samples,
                recognizer: recognizer,
                requireOnDevice: useOnDevice
            )

            if useOnDevice && attempt.text == nil && attempt.errorDescription != nil {
                useOnDevice = false
                if let err = attempt.errorDescription {
                    lastErrorMessage = "离线补录转写失败（\(err)），已自动降级为系统识别重试。"
                }
                attempt = await recognizeOfflineChunk(
                    samples: chunk.samples,
                    recognizer: recognizer,
                    requireOnDevice: false
                )
            }

            if let text = attempt.text, !text.isEmpty {
                let offset = chunk.offsetSeconds + max(0, attempt.firstWordOffset ?? 0)
                let segment = TranscriptSegment(
                    speaker: .counterpart,
                    offsetSeconds: offset,
                    text: text,
                    speakerLabel: "录音转写"
                )
                rescuedSegments.append(segment)
                if currentLayout != nil {
                    appendFinalizedSegment(segment)
                }
            } else if let err = attempt.errorDescription, !err.isEmpty {
                lastErrorMessage = "离线补录转写未产出文本：\(err)"
            }
        }

        if currentLayout == nil && !rescuedSegments.isEmpty {
            segments = rescuedSegments
        } else if let layout = currentLayout, let record = currentRecord, !segments.isEmpty {
            let fullMarkdown = MeetingTranscriptSerializer.renderMarkdown(record: record, segments: segments)
            try? Data(fullMarkdown.utf8).write(to: layout.transcriptFileURL, options: .atomic)
        }

        return segments
    }

    private func recognizeOfflineChunk(
        samples: [Float],
        recognizer: SFSpeechRecognizer,
        requireOnDevice: Bool
    ) async -> (text: String?, firstWordOffset: TimeInterval?, errorDescription: String?) {
        await withCheckedContinuation { continuation in
            let coordinator = OfflineSpeechChunkCoordinator(continuation: continuation)
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = requireOnDevice

            let task = recognizer.recognitionTask(with: request) { result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let firstOffset = result?.bestTranscription.segments.first?.timestamp
                coordinator.handleCallback(
                    text: text,
                    isFinal: isFinal,
                    firstWordOffset: firstOffset,
                    errorDescription: error?.localizedDescription
                )
            }
            coordinator.attach(task: task, timeoutSeconds: 45)

            // Feed in 1-second 16 kHz mono slices to stay well within Speech buffer limits.
            let sliceFrames = Int(DualStreamAudioMixer.targetSampleRate)
            var index = 0
            while index < samples.count {
                let end = min(samples.count, index + sliceFrames)
                let slice = Array(samples[index..<end])
                if let buffer = DualStreamAudioMixer.makeMono16kPCMBuffer(from: slice) {
                    request.append(buffer)
                }
                index = end
            }
            request.endAudio()
        }
    }

    // MARK: - On-Device Speech Recognition

    private func startSpeechRecognition(for speaker: MeetingSpeaker) {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            recordThrottledError("系统语音识别服务当前不可用（\(locale.identifier)）。", for: speaker)
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        let useOnDevice = recognizer.supportsOnDeviceRecognition && !onDeviceFailedSpeakers.contains(speaker)
        request.requiresOnDeviceRecognition = useOnDevice

        let startOffset = currentElapsedSeconds()
        let generation: Int

        switch speaker {
        case .me:
            micRestartTask?.cancel()
            micRestartTask = nil
            micRotationTask?.cancel()
            micRotationTask = nil
            micTaskGeneration &+= 1
            generation = micTaskGeneration
            micTaskUsedOnDevice = useOnDevice
            micTaskReceivedText = false
            let previousTask = micRecognitionTask
            micRecognitionTask = nil
            micRecognizer = recognizer
            micTaskStartOffset = startOffset
            micSpeechSink?.setSpeechRequest(request)
            previousTask?.cancel()
        case .counterpart:
            counterpartRestartTask?.cancel()
            counterpartRestartTask = nil
            counterpartRotationTask?.cancel()
            counterpartRotationTask = nil
            counterpartTaskGeneration &+= 1
            generation = counterpartTaskGeneration
            counterpartTaskUsedOnDevice = useOnDevice
            counterpartTaskReceivedText = false
            let previousTask = counterpartRecognitionTask
            counterpartRecognitionTask = nil
            counterpartRecognizer = recognizer
            counterpartTaskStartOffset = startOffset
            counterpartSpeechSink?.setSpeechRequest(request)
            previousTask?.cancel()
        }

        let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let firstWordOffset = result?.bestTranscription.segments.first?.timestamp
            let hasError = error != nil
            let errorDescription = error?.localizedDescription

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleRecognitionUpdate(
                    speaker: speaker,
                    generation: generation,
                    text: text,
                    isFinal: isFinal,
                    firstWordOffset: firstWordOffset,
                    hasError: hasError,
                    errorDescription: errorDescription
                )
            }
        }

        let rotationInterval = Self.speechTaskRotationIntervalSeconds
        let rotationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(rotationInterval))
            guard !Task.isCancelled, let self, self.isRecording else { return }
            self.rotateSpeechRecognitionIfCurrent(for: speaker, expectedGeneration: generation)
        }

        switch speaker {
        case .me:
            micRecognitionTask = task
            micRotationTask = rotationTask
        case .counterpart:
            counterpartRecognitionTask = task
            counterpartRotationTask = rotationTask
        }
    }

    private func rotateSpeechRecognitionIfCurrent(for speaker: MeetingSpeaker, expectedGeneration: Int) {
        let currentGen = (speaker == .me) ? micTaskGeneration : counterpartTaskGeneration
        guard isRecording, currentGen == expectedGeneration else { return }
        flushPartialText(for: speaker, now: Date())
        startSpeechRecognition(for: speaker)
    }

    private func scheduleSpeechRestart(for speaker: MeetingSpeaker, delaySeconds: TimeInterval) {
        let clampedDelay = max(0.05, delaySeconds)
        switch speaker {
        case .me:
            micRotationTask?.cancel()
            micRotationTask = nil
            micRestartTask?.cancel()
            micTaskGeneration &+= 1
            let previousTask = micRecognitionTask
            micRecognitionTask = nil
            previousTask?.cancel()
            micRestartTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(clampedDelay))
                guard !Task.isCancelled, let self, self.isRecording else { return }
                self.startSpeechRecognition(for: .me)
            }
        case .counterpart:
            counterpartRotationTask?.cancel()
            counterpartRotationTask = nil
            counterpartRestartTask?.cancel()
            counterpartTaskGeneration &+= 1
            let previousTask = counterpartRecognitionTask
            counterpartRecognitionTask = nil
            previousTask?.cancel()
            counterpartRestartTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(clampedDelay))
                guard !Task.isCancelled, let self, self.isRecording else { return }
                self.startSpeechRecognition(for: .counterpart)
            }
        }
    }

    private func handleRecognitionUpdate(
        speaker: MeetingSpeaker,
        generation: Int,
        text: String?,
        isFinal: Bool,
        firstWordOffset: TimeInterval?,
        hasError: Bool,
        errorDescription: String?
    ) {
        let currentGen = (speaker == .me) ? micTaskGeneration : counterpartTaskGeneration
        guard generation == currentGen else { return }

        let baseOffset = (speaker == .me) ? micTaskStartOffset : counterpartTaskStartOffset

        if let text {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                setTaskReceivedText(true, for: speaker)
                consecutiveEmptyFailures[speaker] = 0
            }

            if isFinal {
                if !trimmed.isEmpty {
                    let offset = baseOffset + max(0, firstWordOffset ?? 0)
                    let resolvedLabel = resolveSpeakerLabel(for: speaker)
                    appendFinalizedSegment(
                        TranscriptSegment(
                            speaker: speaker,
                            offsetSeconds: offset,
                            text: trimmed,
                            speakerLabel: resolvedLabel
                        )
                    )
                }
                clearPartialText(for: speaker)
                if isRecording {
                    startSpeechRecognition(for: speaker)
                }
                return
            } else {
                setPartialText(trimmed, for: speaker)
                if !hasError {
                    return
                }
            }
        }

        if hasError {
            // Flush any partial text accumulated before recognizer reset/timeout.
            let pending = ((speaker == .me) ? partialMeText : partialCounterpartText)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let hadText = !pending.isEmpty || taskReceivedText(for: speaker)

            if !pending.isEmpty {
                let resolvedLabel = resolveSpeakerLabel(for: speaker)
                appendFinalizedSegment(
                    TranscriptSegment(
                        speaker: speaker,
                        offsetSeconds: baseOffset,
                        text: pending,
                        speakerLabel: resolvedLabel
                    )
                )
                clearPartialText(for: speaker)
            }

            guard isRecording else { return }

            if hadText {
                consecutiveEmptyFailures[speaker] = 0
                scheduleSpeechRestart(for: speaker, delaySeconds: 0.15)
                return
            }

            let detail = errorDescription?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let readableDetail = (detail?.isEmpty == false) ? detail! : "未知识别错误"

            if taskUsedOnDevice(for: speaker) && !onDeviceFailedSpeakers.contains(speaker) {
                onDeviceFailedSpeakers.insert(speaker)
                consecutiveEmptyFailures[speaker] = 1
                recordThrottledError(
                    "离线语音识别失败（\(speaker.defaultLabel)：\(readableDetail)），已自动切换系统识别重试。",
                    for: speaker
                )
                scheduleSpeechRestart(for: speaker, delaySeconds: 0.3)
                return
            }

            let failureCount = (consecutiveEmptyFailures[speaker] ?? 0) + 1
            consecutiveEmptyFailures[speaker] = failureCount
            recordThrottledError(
                "语音识别暂未产出文本（\(speaker.defaultLabel)：\(readableDetail)）",
                for: speaker
            )

            // Bounded exponential backoff (0.3s -> 0.6s -> 1.2s -> 2.4s -> 5.0s) avoids tight spin loops.
            let exponent = min(failureCount - 1, 4)
            let delaySeconds = min(5.0, 0.3 * pow(2.0, Double(exponent)))
            scheduleSpeechRestart(for: speaker, delaySeconds: delaySeconds)
        }
    }

    private func flushPendingPartials(now: Date) {
        flushPartialText(for: .me, now: now)
        flushPartialText(for: .counterpart, now: now)
    }

    private func flushPartialText(for speaker: MeetingSpeaker, now: Date) {
        let rawPending = (speaker == .me) ? partialMeText : partialCounterpartText
        let pending = rawPending.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pending.isEmpty else { return }

        let baseOffset = (speaker == .me) ? micTaskStartOffset : counterpartTaskStartOffset
        let label = resolveSpeakerLabel(for: speaker)
        appendFinalizedSegment(
            TranscriptSegment(
                speaker: speaker,
                offsetSeconds: baseOffset,
                text: pending,
                speakerLabel: label
            ),
            now: now
        )
        clearPartialText(for: speaker)
    }

    private func taskUsedOnDevice(for speaker: MeetingSpeaker) -> Bool {
        speaker == .me ? micTaskUsedOnDevice : counterpartTaskUsedOnDevice
    }

    private func taskReceivedText(for speaker: MeetingSpeaker) -> Bool {
        speaker == .me ? micTaskReceivedText : counterpartTaskReceivedText
    }

    private func setTaskReceivedText(_ value: Bool, for speaker: MeetingSpeaker) {
        switch speaker {
        case .me:
            micTaskReceivedText = value
        case .counterpart:
            counterpartTaskReceivedText = value
        }
    }

    private func recordThrottledError(_ message: String, for speaker: MeetingSpeaker) {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastErrorLogUptime[speaker], now - last < 5.0, lastErrorMessage != nil {
            return
        }
        lastErrorLogUptime[speaker] = now
        lastErrorMessage = message
    }

    private func resetSpeechRetryState() {
        onDeviceFailedSpeakers.removeAll()
        consecutiveEmptyFailures.removeAll()
        lastErrorLogUptime.removeAll()
        micRestartTask?.cancel()
        micRestartTask = nil
        micRotationTask?.cancel()
        micRotationTask = nil
        counterpartRestartTask?.cancel()
        counterpartRestartTask = nil
        counterpartRotationTask?.cancel()
        counterpartRotationTask = nil
        micTaskUsedOnDevice = false
        micTaskReceivedText = false
        counterpartTaskUsedOnDevice = false
        counterpartTaskReceivedText = false
    }

    private func resolveSpeakerLabel(for speaker: MeetingSpeaker) -> String {
        switch speaker {
        case .me:
            if clusterLocalSpeakers, let localSpeakerClusterer {
                return localSpeakerClusterer.identifyCurrentSpeaker(consumeWindow: true)
            }
            return MeetingSpeaker.me.defaultLabel
        case .counterpart:
            return counterpartSpeakerClusterer.identifyCurrentSpeaker(consumeWindow: true)
        }
    }

    private func setPartialText(_ text: String, for speaker: MeetingSpeaker) {
        switch speaker {
        case .me:
            partialMeText = text
        case .counterpart:
            partialCounterpartText = text
        }
    }

    private func clearPartialText(for speaker: MeetingSpeaker) {
        setPartialText("", for: speaker)
    }

    private func currentElapsedSeconds() -> TimeInterval {
        guard let start = sessionStartDate else { return 0 }
        return max(0, Date().timeIntervalSince(start))
    }

    // MARK: - Teardown & Metadata

    private func tearDownAudioPipeline() {
        micRestartTask?.cancel()
        micRestartTask = nil
        micRotationTask?.cancel()
        micRotationTask = nil
        counterpartRestartTask?.cancel()
        counterpartRestartTask = nil
        counterpartRotationTask?.cancel()
        counterpartRotationTask = nil

        micTaskGeneration &+= 1
        counterpartTaskGeneration &+= 1

        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }

        systemAudioTap?.stop()
        systemAudioTap = nil

        dualStreamMixer?.close()
        dualStreamMixer = nil

        micSpeechSink?.endAudio()
        micSpeechSink = nil

        counterpartSpeechSink?.endAudio()
        counterpartSpeechSink = nil

        micRecognitionTask?.finish()
        micRecognitionTask = nil
        micRecognizer = nil

        counterpartRecognitionTask?.finish()
        counterpartRecognitionTask = nil
        counterpartRecognizer = nil
    }

    private func persistMetadata(_ record: MeetingRecord, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
        try data.write(to: url, options: .atomic)
    }
}

// MARK: - Thread-Safe Audio Sinks

/// Lock-protected sink for routing PCM buffers to an `SFSpeechAudioBufferRecognitionRequest`.
private final class SpeechBufferSink: @unchecked Sendable {
    private let lock = NSLock()
    private var speechRequest: SFSpeechAudioBufferRecognitionRequest?

    func setSpeechRequest(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let previous = speechRequest
        speechRequest = request
        lock.unlock()
        previous?.endAudio()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let request = speechRequest
        lock.unlock()
        request?.append(buffer)
    }

    func endAudio() {
        lock.lock()
        let request = speechRequest
        speechRequest = nil
        lock.unlock()
        request?.endAudio()
    }
}

// MARK: - CoreAudio System Output Tap (macOS 14.2+)

private protocol SystemAudioTapHandle: AnyObject, Sendable {
    func stop()
}

@available(macOS 14.2, *)
private final class SystemAudioTapSession: SystemAudioTapHandle, @unchecked Sendable {
    private enum TapError: Error, LocalizedError {
        case createTapFailed(OSStatus)
        case createAggregateDeviceFailed(OSStatus)
        case streamFormatUnavailable(OSStatus)
        case createIOProcFailed(OSStatus)
        case startDeviceFailed(OSStatus)

        var errorDescription: String? {
            switch self {
            case .createTapFailed(let status):
                return "系统音频 Tap 创建失败（OSStatus \(status)），已回退到仅麦克风录音。"
            case .createAggregateDeviceFailed(let status):
                return "私有聚合音频设备创建失败（OSStatus \(status)），已回退到仅麦克风录音。"
            case .streamFormatUnavailable(let status):
                return "无法读取系统音频流格式（OSStatus \(status)），已回退到仅麦克风录音。"
            case .createIOProcFailed(let status):
                return "无法注册系统音频 IOProc（OSStatus \(status)），已回退到仅麦克风录音。"
            case .startDeviceFailed(let status):
                return "系统音频设备启动失败（OSStatus \(status)），已回退到仅麦克风录音。"
            }
        }
    }

    private let ioQueue = DispatchQueue(label: "com.capi.meeting.system-audio-io", qos: .userInitiated)
    private let lock = NSLock()
    private var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var isStopped: Bool = false

    init(
        sink: SpeechBufferSink,
        mixer: DualStreamAudioMixer?,
        speakerClusterer: SpeakerClusterer
    ) throws {
        let tapDescription = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        tapDescription.uuid = UUID()
        tapDescription.isPrivate = true
        tapDescription.muteBehavior = .unmuted

        var createdTapID = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(tapDescription, &createdTapID)
        guard tapStatus == noErr, createdTapID != AudioObjectID(kAudioObjectUnknown) else {
            throw TapError.createTapFailed(tapStatus)
        }
        self.tapID = createdTapID

        let aggregateUID = "com.capi.meeting.tap.\(UUID().uuidString)"
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Capi System Audio Tap",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapDescription.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]

        var createdAggregateID = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(
            aggregateDescription as CFDictionary,
            &createdAggregateID
        )
        guard aggStatus == noErr, createdAggregateID != AudioObjectID(kAudioObjectUnknown) else {
            stop()
            throw TapError.createAggregateDeviceFailed(aggStatus)
        }
        self.aggregateDeviceID = createdAggregateID

        var streamFormat = AudioStreamBasicDescription()
        let formatStatus = Self.readStreamFormat(
            tapID: createdTapID,
            aggregateDeviceID: createdAggregateID,
            outFormat: &streamFormat
        )
        guard formatStatus == noErr,
              streamFormat.mSampleRate > 0,
              streamFormat.mChannelsPerFrame > 0,
              let avFormat = AVAudioFormat(streamDescription: &streamFormat)
        else {
            stop()
            throw TapError.streamFormatUnavailable(formatStatus)
        }

        let capturedASBD = streamFormat
        var createdIOProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(
            &createdIOProcID,
            createdAggregateID,
            ioQueue
        ) { _, inInputData, _, _, _ in
            guard let pcmBuffer = Self.makePCMBuffer(
                from: inInputData,
                asbd: capturedASBD,
                format: avFormat
            ) else {
                return
            }
            if let mixer {
                let mono16k = mixer.pushSystemBuffer(pcmBuffer)
                if !mono16k.isEmpty {
                    if let cleanBuffer = DualStreamAudioMixer.makeMono16kPCMBuffer(from: mono16k) {
                        sink.append(cleanBuffer)
                    }
                    speakerClusterer.pushAudio(mono16k)
                }
            } else {
                sink.append(pcmBuffer)
            }
        }
        guard ioStatus == noErr, let validIOProcID = createdIOProcID else {
            stop()
            throw TapError.createIOProcFailed(ioStatus)
        }
        self.ioProcID = validIOProcID

        let startStatus = AudioDeviceStart(createdAggregateID, validIOProcID)
        guard startStatus == noErr else {
            stop()
            throw TapError.startDeviceFailed(startStatus)
        }
    }

    func stop() {
        lock.lock()
        if isStopped {
            lock.unlock()
            return
        }
        isStopped = true
        let aggID = aggregateDeviceID
        let procID = ioProcID
        let currentTapID = tapID
        aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
        ioProcID = nil
        tapID = AudioObjectID(kAudioObjectUnknown)
        lock.unlock()

        if aggID != AudioObjectID(kAudioObjectUnknown), let procID {
            _ = AudioDeviceStop(aggID, procID)
            _ = AudioDeviceDestroyIOProcID(aggID, procID)
        }
        if aggID != AudioObjectID(kAudioObjectUnknown) {
            _ = AudioHardwareDestroyAggregateDevice(aggID)
        }
        if currentTapID != AudioObjectID(kAudioObjectUnknown) {
            _ = AudioHardwareDestroyProcessTap(currentTapID)
        }
    }

    deinit {
        stop()
    }

    private static func readStreamFormat(
        tapID: AudioObjectID,
        aggregateDeviceID: AudioObjectID,
        outFormat: inout AudioStreamBasicDescription
    ) -> OSStatus {
        var propertySize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var tapFormatAddress = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let tapStatus = AudioObjectGetPropertyData(
            tapID,
            &tapFormatAddress,
            0,
            nil,
            &propertySize,
            &outFormat
        )
        if tapStatus == noErr, outFormat.mSampleRate > 0 {
            return noErr
        }

        propertySize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var deviceFormatAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamFormat,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectGetPropertyData(
            aggregateDeviceID,
            &deviceFormatAddress,
            0,
            nil,
            &propertySize,
            &outFormat
        )
    }

    private static func makePCMBuffer(
        from inputData: UnsafePointer<AudioBufferList>,
        asbd: AudioStreamBasicDescription,
        format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let srcList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
        guard let firstBuffer = srcList.first, firstBuffer.mDataByteSize > 0 else {
            return nil
        }

        let bytesPerFrame = max(1, Int(asbd.mBytesPerFrame))
        let frameCount = AVAudioFrameCount(Int(firstBuffer.mDataByteSize) / bytesPerFrame)
        guard frameCount > 0,
              let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)
        else {
            return nil
        }

        pcmBuffer.frameLength = frameCount
        let dstList = UnsafeMutableAudioBufferListPointer(pcmBuffer.mutableAudioBufferList)
        let bufferCount = min(srcList.count, dstList.count)
        for idx in 0..<bufferCount {
            guard let srcData = srcList[idx].mData, let dstData = dstList[idx].mData else {
                continue
            }
            let bytesToCopy = min(Int(srcList[idx].mDataByteSize), Int(dstList[idx].mDataByteSize))
            if bytesToCopy > 0 {
                memcpy(dstData, srcData, bytesToCopy)
                dstList[idx].mDataByteSize = UInt32(bytesToCopy)
            }
        }
        return pcmBuffer
    }
}

// MARK: - Offline Rescue Helpers

/// Streaming reader that decodes an audio file (`.m4a` / `.wav`) into bounded chunks of
/// standardized 16 kHz mono Float32 PCM samples (~45s each) without loading long meetings into RAM.
private final class Mono16kChunkReader: @unchecked Sendable {
    private let audioFile: AVAudioFile
    private let targetFormat: AVAudioFormat
    private let converter: AVAudioConverter?
    private let targetChunkSamples: Int
    private var emittedSamples: Int64 = 0
    private var pendingSamples: [Float] = []

    init(url: URL, chunkDurationSeconds: TimeInterval) throws {
        let file = try AVAudioFile(forReading: url)
        guard let target = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: DualStreamAudioMixer.targetSampleRate,
            channels: DualStreamAudioMixer.targetChannelCount,
            interleaved: false
        ) else {
            throw MeetingRecorderError.invalidInputFormat
        }
        self.audioFile = file
        self.targetFormat = target
        self.targetChunkSamples = max(
            Int(DualStreamAudioMixer.targetSampleRate),
            Int((DualStreamAudioMixer.targetSampleRate * max(1.0, chunkDurationSeconds)).rounded())
        )

        let src = file.processingFormat
        let alreadyTarget = src.sampleRate == target.sampleRate
            && src.channelCount == target.channelCount
            && src.commonFormat == target.commonFormat
            && src.isInterleaved == target.isInterleaved
        if alreadyTarget {
            self.converter = nil
        } else {
            self.converter = AVAudioConverter(from: src, to: target)
        }
    }

    func nextChunk() -> (offsetSeconds: TimeInterval, samples: [Float])? {
        let readBlockFrames: AVAudioFrameCount = 8_192
        let srcFormat = audioFile.processingFormat

        while pendingSamples.count < targetChunkSamples && audioFile.framePosition < audioFile.length {
            let remaining = audioFile.length - audioFile.framePosition
            let toRead = AVAudioFrameCount(min(Int64(readBlockFrames), remaining))
            guard toRead > 0,
                  let inputBuffer = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: toRead)
            else {
                break
            }

            do {
                try audioFile.read(into: inputBuffer, frameCount: toRead)
            } catch {
                break
            }
            guard inputBuffer.frameLength > 0 else { break }

            if let converter {
                let ratio = targetFormat.sampleRate / max(1.0, srcFormat.sampleRate)
                let outCap = max(64, AVAudioFrameCount(ceil(Double(inputBuffer.frameLength) * ratio)) + 128)
                guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCap) else {
                    break
                }
                var error: NSError?
                let inputBox = OneShotPCMBufferBox(inputBuffer)
                let status = converter.convert(to: converted, error: &error) { _, outStatus in
                    guard let next = inputBox.take() else {
                        outStatus.pointee = .noDataNow
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return next
                }
                if status != .error, error == nil, converted.frameLength > 0,
                   let data = converted.floatChannelData?[0]
                {
                    pendingSamples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(converted.frameLength)))
                }
            } else if let data = inputBuffer.floatChannelData?[0] {
                pendingSamples.append(contentsOf: UnsafeBufferPointer(start: data, count: Int(inputBuffer.frameLength)))
            }
        }

        guard !pendingSamples.isEmpty else {
            return nil
        }

        let takeCount = min(targetChunkSamples, pendingSamples.count)
        let chunkSamples = Array(pendingSamples.prefix(takeCount))
        pendingSamples.removeFirst(takeCount)

        let offsetSeconds = Double(emittedSamples) / DualStreamAudioMixer.targetSampleRate
        emittedSamples += Int64(chunkSamples.count)
        return (offsetSeconds: offsetSeconds, samples: chunkSamples)
    }
}

/// Lock-protected one-shot coordinator bridging `SFSpeechRecognitionTask` callbacks and a safety timeout
/// into a Swift `CheckedContinuation` guaranteed to resume strictly once.
private final class OfflineSpeechChunkCoordinator: @unchecked Sendable {
    typealias ChunkResult = (text: String?, firstWordOffset: TimeInterval?, errorDescription: String?)

    private let lock = NSLock()
    private var continuation: CheckedContinuation<ChunkResult, Never>?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var timeoutWorkItem: DispatchWorkItem?
    private var latestText: String?
    private var latestFirstOffset: TimeInterval?

    init(continuation: CheckedContinuation<ChunkResult, Never>) {
        self.continuation = continuation
    }

    func attach(task: SFSpeechRecognitionTask, timeoutSeconds: TimeInterval) {
        let item = DispatchWorkItem { [weak self] in
            self?.finish(errorDescription: "离线补录转写超时")
        }

        lock.lock()
        if continuation == nil {
            lock.unlock()
            task.cancel()
            return
        }
        self.recognitionTask = task
        self.timeoutWorkItem = item
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).asyncAfter(
            deadline: .now() + max(5.0, timeoutSeconds),
            execute: item
        )
    }

    func handleCallback(
        text: String?,
        isFinal: Bool,
        firstWordOffset: TimeInterval?,
        errorDescription: String?
    ) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)

        lock.lock()
        if let trimmed, !trimmed.isEmpty {
            latestText = trimmed
            if latestFirstOffset == nil {
                latestFirstOffset = firstWordOffset
            }
        }
        let shouldComplete = isFinal || errorDescription != nil
        lock.unlock()

        if shouldComplete {
            finish(errorDescription: errorDescription)
        }
    }

    private func finish(errorDescription: String?) {
        lock.lock()
        guard let cont = continuation else {
            lock.unlock()
            return
        }
        continuation = nil
        let text = latestText
        let firstOffset = latestFirstOffset
        let task = recognitionTask
        let timer = timeoutWorkItem
        recognitionTask = nil
        timeoutWorkItem = nil
        lock.unlock()

        timer?.cancel()
        if errorDescription != nil {
            task?.cancel()
        }
        cont.resume(returning: (text: text, firstWordOffset: firstOffset, errorDescription: errorDescription))
    }
}

/// Thread-safe one-shot buffer holder for `@Sendable` `AVAudioConverterInputBlock` on macOS 14–15 SDKs.
private final class OneShotPCMBufferBox: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: AVAudioPCMBuffer?

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func take() -> AVAudioPCMBuffer? {
        lock.lock()
        defer { lock.unlock() }
        let current = buffer
        buffer = nil
        return current
    }
}
