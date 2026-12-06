import Accelerate
import Foundation
import os

/// Pure-Accelerate (`vDSP`) real-time acoustic embedding extractor and online speaker clusterer.
///
/// Extracts a compact L2-normalized embedding per utterance segment combining:
/// 1. Robust fundamental frequency (`F0`) estimation via normalized autocorrelation across voiced frames;
/// 2. Log-spaced subband spectral envelope energy computed via `vDSP` radix-2 FFT (gain-invariant via
///    per-segment mean subtraction and L2 normalization).
///
/// Assigns speakers online up to `maxSpeakers` (default `参会人 A` ... `参会人 F`), smoothly updating
/// matched cluster centroids and safely falling back to the most recent remote speaker label (or
/// `"参会人 A"`) for very short or unvoiced/noisy fragments.
public final class SpeakerClusterer: Sendable {
    public static let defaultSampleRate: Double = 16_000
    public static let defaultSpeakerLabels: [String] = [
        "参会人 A", "参会人 B", "参会人 C", "参会人 D", "参会人 E", "参会人 F"
    ]

    private static let fftFrameSize: Int = 1024
    private static let fftLog2N: vDSP_Length = 10
    private static let fftHopSize: Int = 512
    private static let subbandCount: Int = 10
    private static let minPitchHz: Float = 70.0
    private static let maxPitchHz: Float = 380.0
    private static let voicingCorrelationThreshold: Float = 0.35
    private static let pitchWeight: Float = 0.65
    private static let spectralWeight: Float = 0.76

    private struct Cluster: Sendable {
        let label: String
        var centroid: [Float]
        var sampleCount: Int
    }

    private struct State: Sendable {
        var clusters: [Cluster] = []
        var lastAssignedLabel: String?
        var rollingBuffer: [Float]
        var rollingWriteIndex: Int = 0
        var rollingCount: Int = 0

        init(rollingCapacity: Int) {
            self.rollingBuffer = Array(repeating: 0, count: max(1, rollingCapacity))
        }
    }

    public let sampleRate: Double
    public let maxSpeakers: Int
    public let similarityThreshold: Float
    public let minSegmentDuration: TimeInterval
    public let minRMSEnergy: Float
    public let rollingWindowDuration: TimeInterval
    public let speakerLabels: [String]

    private let hannWindow: [Float]
    private let state: OSAllocatedUnfairLock<State>

    public init(
        sampleRate: Double = SpeakerClusterer.defaultSampleRate,
        maxSpeakers: Int = 6,
        similarityThreshold: Float = 0.78,
        minSegmentDuration: TimeInterval = 0.35,
        minRMSEnergy: Float = 0.01,
        rollingWindowDuration: TimeInterval = 2.0,
        speakerLabels: [String] = SpeakerClusterer.defaultSpeakerLabels
    ) {
        let validSampleRate = max(8_000, sampleRate)
        let resolvedLabels = speakerLabels.isEmpty ? Self.defaultSpeakerLabels : speakerLabels
        let resolvedMaxSpeakers = max(1, min(maxSpeakers, resolvedLabels.count))
        let resolvedWindowDuration = max(0.5, rollingWindowDuration)

        self.sampleRate = validSampleRate
        self.maxSpeakers = resolvedMaxSpeakers
        self.similarityThreshold = max(-1.0, min(1.0, similarityThreshold))
        self.minSegmentDuration = max(0.1, minSegmentDuration)
        self.minRMSEnergy = max(1e-5, minRMSEnergy)
        self.rollingWindowDuration = resolvedWindowDuration
        self.speakerLabels = resolvedLabels

        self.hannWindow = vDSP.window(
            ofType: Float.self,
            usingSequence: .hanningDenormalized,
            count: Self.fftFrameSize,
            isHalfWindow: false
        )

        let rollingCapacity = max(Self.fftFrameSize, Int((validSampleRate * resolvedWindowDuration).rounded()))
        self.state = OSAllocatedUnfairLock(initialState: State(rollingCapacity: rollingCapacity))
    }

    /// Number of distinct speaker clusters discovered so far in this session.
    public var activeSpeakerCount: Int {
        state.withLock { $0.clusters.count }
    }

    /// Most recently assigned speaker label, defaulting to the first label (`"参会人 A"`).
    public var currentSpeakerLabel: String {
        state.withLock { $0.lastAssignedLabel ?? speakerLabels[0] }
    }

    /// Clears all learned speaker clusters and rolling audio samples for a fresh meeting session.
    public func reset() {
        state.withLock { s in
            s.clusters.removeAll(keepingCapacity: true)
            s.lastAssignedLabel = nil
            s.rollingWriteIndex = 0
            s.rollingCount = 0
        }
    }

    /// Appends mono `Float32` PCM samples (at `self.sampleRate`) into the rolling analysis window.
    public func pushAudio(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        state.withLock { s in
            let capacity = s.rollingBuffer.count
            guard capacity > 0 else { return }

            if samples.count >= capacity {
                let startOffset = samples.count - capacity
                for i in 0..<capacity {
                    s.rollingBuffer[i] = samples[startOffset + i]
                }
                s.rollingWriteIndex = 0
                s.rollingCount = capacity
                return
            }

            var remaining = samples.count
            var srcOffset = 0
            while remaining > 0 {
                let spaceToEnd = capacity - s.rollingWriteIndex
                let chunk = min(remaining, spaceToEnd)
                for i in 0..<chunk {
                    s.rollingBuffer[s.rollingWriteIndex + i] = samples[srcOffset + i]
                }
                s.rollingWriteIndex = (s.rollingWriteIndex + chunk) % capacity
                s.rollingCount = min(capacity, s.rollingCount + chunk)
                srcOffset += chunk
                remaining -= chunk
            }
        }
    }

    /// Appends mono `Float32` PCM samples from an unsafe buffer pointer into the rolling analysis window.
    public func pushAudio(_ buffer: UnsafeBufferPointer<Float>) {
        guard !buffer.isEmpty else { return }
        pushAudio(Array(buffer))
    }

    /// Identifies the speaker using the audio currently held in the rolling analysis window.
    ///
    /// - Parameter consumeWindow: When `true`, clears the rolling window after snapshotting so the next
    ///   utterance starts clean instead of blending audio from the previous speaker.
    @discardableResult
    public func identifyCurrentSpeaker(consumeWindow: Bool = false) -> String {
        let snapshot: [Float] = state.withLock { s in
            let count = s.rollingCount
            guard count > 0 else { return [] }
            let capacity = s.rollingBuffer.count
            var out = [Float](repeating: 0, count: count)
            let start = (s.rollingWriteIndex - count + capacity) % capacity
            let firstChunk = min(count, capacity - start)
            out.withUnsafeMutableBufferPointer { dst in
                s.rollingBuffer.withUnsafeBufferPointer { src in
                    guard let dstBase = dst.baseAddress, let srcBase = src.baseAddress else { return }
                    dstBase.update(from: srcBase.advanced(by: start), count: firstChunk)
                    let secondChunk = count - firstChunk
                    if secondChunk > 0 {
                        dstBase.advanced(by: firstChunk).update(from: srcBase, count: secondChunk)
                    }
                }
            }
            if consumeWindow {
                s.rollingWriteIndex = 0
                s.rollingCount = 0
            }
            return out
        }
        return assignSpeaker(for: snapshot)
    }

    /// Assigns a speaker label (`"参会人 A"` ... `"参会人 F"`) to a PCM speech segment via online clustering.
    ///
    /// Short, silent, or unvoiced noise fragments safely fall back to the most recent remote speaker label
    /// (or `"参会人 A"` before any speaker has been observed) without creating spurious clusters.
    @discardableResult
    public func assignSpeaker(for samples: [Float], sampleRate overrideSampleRate: Double? = nil) -> String {
        guard let embedding = extractEmbedding(from: samples, sampleRate: overrideSampleRate) else {
            return state.withLock { s in
                if let last = s.lastAssignedLabel {
                    return last
                }
                return speakerLabels[0]
            }
        }

        return state.withLock { s in
            if s.clusters.isEmpty {
                let firstLabel = speakerLabels[0]
                s.clusters.append(Cluster(label: firstLabel, centroid: embedding, sampleCount: 1))
                s.lastAssignedLabel = firstLabel
                return firstLabel
            }

            var bestIndex = 0
            var bestSimilarity: Float = -2.0
            for index in s.clusters.indices {
                let sim = Self.cosineSimilarity(s.clusters[index].centroid, embedding)
                if sim > bestSimilarity {
                    bestSimilarity = sim
                    bestIndex = index
                }
            }

            if bestSimilarity >= similarityThreshold || s.clusters.count >= maxSpeakers {
                let nextCount = s.clusters[bestIndex].sampleCount + 1
                let alpha: Float = max(0.15, min(0.35, 1.0 / Float(nextCount)))
                let keep: Float = 1.0 - alpha

                var updated = s.clusters[bestIndex].centroid
                for i in updated.indices {
                    updated[i] = keep * updated[i] + alpha * embedding[i]
                }
                if let normalized = Self.l2Normalize(updated) {
                    s.clusters[bestIndex].centroid = normalized
                }
                s.clusters[bestIndex].sampleCount = nextCount
                let label = s.clusters[bestIndex].label
                s.lastAssignedLabel = label
                return label
            }

            let newLabel = speakerLabels[s.clusters.count]
            s.clusters.append(Cluster(label: newLabel, centroid: embedding, sampleCount: 1))
            s.lastAssignedLabel = newLabel
            return newLabel
        }
    }

    /// Extracts an L2-normalized 12-dimensional acoustic embedding (`2D` log-`F0` encoding + `10D`
    /// gain-invariant log-subband spectral envelope), or returns `nil` when the segment is too short,
    /// below the RMS energy threshold, or lacks sufficient voiced pitch structure.
    public func extractEmbedding(
        from samples: [Float],
        sampleRate overrideSampleRate: Double? = nil
    ) -> [Float]? {
        let sr = max(8_000, overrideSampleRate ?? sampleRate)
        let minSamples = max(Self.fftFrameSize, Int((sr * minSegmentDuration).rounded()))
        guard samples.count >= minSamples else { return nil }

        // Overall RMS energy gate.
        var overallRMS: Float = 0
        vDSP_rmsqv(samples, 1, &overallRMS, vDSP_Length(samples.count))
        guard overallRMS.isFinite, overallRMS >= minRMSEnergy else {
            return nil
        }

        guard let fft = vDSP.FFT(
            log2n: Self.fftLog2N,
            radix: .radix2,
            ofType: DSPSplitComplex.self
        ) else {
            return nil
        }

        let frameSize = Self.fftFrameSize
        let hopSize = Self.fftHopSize
        let halfN = frameSize / 2
        let nyquist = Float(sr * 0.5)
        let bandRanges = Self.makeLogBandBinRanges(
            sampleRate: Float(sr),
            fftSize: frameSize,
            bandCount: Self.subbandCount,
            minHz: 80.0,
            maxHz: min(7_600.0, nyquist * 0.96)
        )

        let minLag = max(2, Int((Float(sr) / Self.maxPitchHz).rounded(.down)))
        let maxLag = min(halfN - 1, Int((Float(sr) / Self.minPitchHz).rounded(.up)))
        guard maxLag > minLag + 2 else { return nil }

        var frame = [Float](repeating: 0, count: frameSize)
        var windowed = [Float](repeating: 0, count: frameSize)
        var splitReal = [Float](repeating: 0, count: halfN)
        var splitImag = [Float](repeating: 0, count: halfN)
        var outReal = [Float](repeating: 0, count: halfN)
        var outImag = [Float](repeating: 0, count: halfN)
        var magnitudesSq = [Float](repeating: 0, count: halfN)
        var autocorr = [Float](repeating: 0, count: maxLag + 1)

        var accumulatedBandPower = [Double](repeating: 0, count: Self.subbandCount)
        var voicedF0s: [Float] = []
        var activeFrameCount = 0

        let frameEnergyGate = minRMSEnergy * 0.5

        var offset = 0
        while offset + frameSize <= samples.count {
            samples.withUnsafeBufferPointer { srcBuf in
                frame.withUnsafeMutableBufferPointer { dstBuf in
                    guard let src = srcBuf.baseAddress, let dst = dstBuf.baseAddress else { return }
                    dst.update(from: src.advanced(by: offset), count: frameSize)
                }
            }

            var frameRMS: Float = 0
            vDSP_rmsqv(frame, 1, &frameRMS, vDSP_Length(frameSize))
            if frameRMS >= frameEnergyGate {
                activeFrameCount += 1

                // Remove DC offset.
                var mean: Float = 0
                vDSP_meanv(frame, 1, &mean, vDSP_Length(frameSize))
                var negMean = -mean
                vDSP_vsadd(frame, 1, &negMean, &frame, 1, vDSP_Length(frameSize))

                // 1. Estimate fundamental frequency F0 via normalized autocorrelation.
                if let f0 = Self.estimateFrameF0(
                    frame: frame,
                    sampleRate: Float(sr),
                    minLag: minLag,
                    maxLag: maxLag,
                    scratchAutocorr: &autocorr
                ) {
                    voicedF0s.append(f0)
                }

                // 2. Compute Hann-windowed FFT power spectrum and accumulate log subbands.
                vDSP_vmul(frame, 1, hannWindow, 1, &windowed, 1, vDSP_Length(frameSize))

                // Pack interleaved real input into split complex (even -> real, odd -> imag).
                for k in 0..<halfN {
                    splitReal[k] = windowed[2 * k]
                    splitImag[k] = windowed[2 * k + 1]
                }

                splitReal.withUnsafeMutableBufferPointer { inR in
                    splitImag.withUnsafeMutableBufferPointer { inI in
                        outReal.withUnsafeMutableBufferPointer { oR in
                            outImag.withUnsafeMutableBufferPointer { oI in
                                guard let inRPtr = inR.baseAddress,
                                      let inIPtr = inI.baseAddress,
                                      let oRPtr = oR.baseAddress,
                                      let oIPtr = oI.baseAddress
                                else { return }
                                let inputSplit = DSPSplitComplex(realp: inRPtr, imagp: inIPtr)
                                var outputSplit = DSPSplitComplex(realp: oRPtr, imagp: oIPtr)
                                fft.forward(input: inputSplit, output: &outputSplit)
                                vDSP_zvmags(&outputSplit, 1, &magnitudesSq, 1, vDSP_Length(halfN))
                            }
                        }
                    }
                }

                // Bin 0 holds DC/Nyquist packed by real FFT; subbands start at bin >= 1.
                for bandIndex in 0..<Self.subbandCount {
                    let range = bandRanges[bandIndex]
                    var sum: Double = 0
                    for bin in range.lowerBound..<range.upperBound {
                        sum += Double(magnitudesSq[bin])
                    }
                    let width = max(1, range.upperBound - range.lowerBound)
                    accumulatedBandPower[bandIndex] += sum / Double(width)
                }
            }

            offset += hopSize
        }

        // Require sufficient active & voiced frames so pure noise / clicks safely fall back.
        let minVoicedFrames = max(2, activeFrameCount / 5)
        guard activeFrameCount >= 3, voicedF0s.count >= minVoicedFrames else {
            return nil
        }

        // Robust median F0 across voiced frames.
        voicedF0s.sort()
        let medianF0 = voicedF0s[voicedF0s.count / 2]
        let clampedF0 = max(Self.minPitchHz, min(Self.maxPitchHz, medianF0))
        let normalizedLogF0 = log2(clampedF0 / Self.minPitchHz) / log2(Self.maxPitchHz / Self.minPitchHz)
        let theta = normalizedLogF0 * Float.pi * 0.85

        // Log-subband spectral envelope (zero-mean for volume/gain invariance, then L2-normalized).
        var logBands = [Float](repeating: 0, count: Self.subbandCount)
        let invFrames = 1.0 / Double(activeFrameCount)
        for i in 0..<Self.subbandCount {
            let avgPower = accumulatedBandPower[i] * invFrames
            logBands[i] = Float(log10(avgPower + 1e-7))
        }
        var bandMean: Float = 0
        vDSP_meanv(logBands, 1, &bandMean, vDSP_Length(logBands.count))
        var negBandMean = -bandMean
        vDSP_vsadd(logBands, 1, &negBandMean, &logBands, 1, vDSP_Length(logBands.count))

        guard let spectralNorm = Self.l2Normalize(logBands) else {
            return nil
        }

        // Combine weighted pitch + spectral features and L2-normalize.
        var combined = [Float](repeating: 0, count: 2 + Self.subbandCount)
        combined[0] = Self.pitchWeight * cos(theta)
        combined[1] = Self.pitchWeight * sin(theta)
        for i in 0..<Self.subbandCount {
            combined[2 + i] = Self.spectralWeight * spectralNorm[i]
        }

        return Self.l2Normalize(combined)
    }

    // MARK: - DSP Helpers

    private static func estimateFrameF0(
        frame: [Float],
        sampleRate: Float,
        minLag: Int,
        maxLag: Int,
        scratchAutocorr: inout [Float]
    ) -> Float? {
        let corrLength = frame.count - maxLag
        guard corrLength >= 64 else { return nil }

        return frame.withUnsafeBufferPointer { buf -> Float? in
            guard let base = buf.baseAddress else { return nil }
            let n = vDSP_Length(corrLength)

            var energy0: Float = 0
            vDSP_dotpr(base, 1, base, 1, &energy0, n)
            guard energy0 > 1e-8 else { return nil }

            var globalMax: Float = -1.0
            for lag in minLag...maxLag {
                let shifted = base.advanced(by: lag)
                var dotVal: Float = 0
                var energyLag: Float = 0
                vDSP_dotpr(base, 1, shifted, 1, &dotVal, n)
                vDSP_dotpr(shifted, 1, shifted, 1, &energyLag, n)
                let denom = sqrt(energy0 * energyLag + 1e-12)
                let r = dotVal / denom
                scratchAutocorr[lag] = r
                if r > globalMax {
                    globalMax = r
                }
            }

            guard globalMax >= voicingCorrelationThreshold else {
                return nil
            }

            // Pick the FIRST strong local peak (>= 85% of globalMax) to avoid subharmonic octave errors.
            let peakThreshold = max(voicingCorrelationThreshold, globalMax * 0.85)
            var chosenLag: Int?
            for lag in (minLag + 1)..<maxLag {
                let val = scratchAutocorr[lag]
                if val >= peakThreshold && val >= scratchAutocorr[lag - 1] && val >= scratchAutocorr[lag + 1] {
                    chosenLag = lag
                    break
                }
            }

            let bestLag: Int
            if let chosenLag {
                bestLag = chosenLag
            } else {
                var fallbackLag = minLag
                var fallbackVal = scratchAutocorr[minLag]
                for lag in (minLag + 1)...maxLag where scratchAutocorr[lag] > fallbackVal {
                    fallbackVal = scratchAutocorr[lag]
                    fallbackLag = lag
                }
                bestLag = fallbackLag
            }

            // Parabolic interpolation around peak for sub-sample precision.
            var refinedLag = Float(bestLag)
            if bestLag > minLag && bestLag < maxLag {
                let yPrev = scratchAutocorr[bestLag - 1]
                let yCurr = scratchAutocorr[bestLag]
                let yNext = scratchAutocorr[bestLag + 1]
                let denom = yPrev - 2.0 * yCurr + yNext
                if abs(denom) > 1e-6 {
                    let delta = 0.5 * (yPrev - yNext) / denom
                    refinedLag += max(-0.5, min(0.5, delta))
                }
            }

            guard refinedLag > 1.0 else { return nil }
            let f0 = sampleRate / refinedLag
            guard f0 >= minPitchHz * 0.9, f0 <= maxPitchHz * 1.1 else { return nil }
            return f0
        }
    }

    private static func makeLogBandBinRanges(
        sampleRate: Float,
        fftSize: Int,
        bandCount: Int,
        minHz: Float,
        maxHz: Float
    ) -> [Range<Int>] {
        let halfN = fftSize / 2
        let binHz = sampleRate / Float(fftSize)
        let ratio = pow(maxHz / minHz, 1.0 / Float(bandCount))

        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(bandCount)
        for i in 0..<bandCount {
            let lowHz = minHz * pow(ratio, Float(i))
            let highHz = minHz * pow(ratio, Float(i + 1))
            let lowBin = max(1, min(halfN - 1, Int(floor(lowHz / binHz))))
            let highBin = max(lowBin + 1, min(halfN, Int(ceil(highHz / binHz))))
            ranges.append(lowBin..<highBin)
        }
        return ranges
    }

    private static func l2Normalize(_ vector: [Float]) -> [Float]? {
        guard !vector.isEmpty else { return nil }
        var sumSq: Float = 0
        vDSP_svesq(vector, 1, &sumSq, vDSP_Length(vector.count))
        let norm = sqrt(sumSq)
        guard norm.isFinite, norm > 1e-6 else { return nil }
        var divisor = norm
        var normalized = [Float](repeating: 0, count: vector.count)
        vDSP_vsdiv(vector, 1, &divisor, &normalized, 1, vDSP_Length(vector.count))
        return normalized
    }

    private static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return -1.0 }
        var dot: Float = 0
        vDSP_dotpr(a, 1, b, 1, &dot, vDSP_Length(a.count))
        return dot
    }
}
