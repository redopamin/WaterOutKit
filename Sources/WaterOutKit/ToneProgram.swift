import Foundation

/// A finite, mono signal on a sample clock shared by audio and haptic clients.
///
/// Create a renderer for each playback or export. The program and its renderers
/// use no audio hardware and can be used independently on different tasks.
///
/// ```swift
/// let program = try ToneProgram(segments: [
///     .tone(220, duration: 0.3),
///     .rest(duration: 0.1),
///     .sweep(from: 220, to: 440, duration: 0.5, pulse: .init(rate: 4))
/// ])
/// var renderer = program.makeRenderer()
/// let samples = renderer.render(frameCount: 512)
/// let intensity = program.hapticAmplitude(atFrame: 256)
/// ```
public struct ToneProgram: Sendable {
    /// Smooth attack and release times in seconds, measured from the first and
    /// last sample. Set either to zero to disable that ramp. Overlapping ramps
    /// use the lower gain, so very short tones may never reach full amplitude.
    public struct Envelope: Sendable {
        public let attack: TimeInterval
        public let release: TimeInterval

        public init(attack: TimeInterval = 0.01, release: TimeInterval = 0.01) {
            self.attack = attack
            self.release = release
        }
    }

    /// Repeated gates at `rate` Hz. Each cycle starts with its open part.
    /// The open fraction must be strictly between zero and one. Both gate
    /// edges use a smooth ramp of up to four milliseconds.
    public struct Pulse: Sendable {
        public let rate: Double
        public let dutyCycle: Double

        public init(rate: Double, dutyCycle: Double = 0.5) {
            self.rate = rate
            self.dutyCycle = dutyCycle
        }
    }

    /// A signal description, validated when it is added to a program.
    public struct Segment: Sendable {
        fileprivate let frequencies: (from: Double, to: Double)?
        fileprivate let duration: TimeInterval
        fileprivate let amplitude: Double
        fileprivate let pulse: Pulse?
        fileprivate let envelope: Envelope

        /// A sine wave with frequency in Hz, duration in seconds and peak
        /// amplitude in 0...1. Omit `pulse` for an uninterrupted tone.
        public static func tone(
            _ frequency: Double, duration: TimeInterval, amplitude: Double = 0.25,
            pulse: Pulse? = nil, envelope: Envelope = .init()
        ) -> Self {
            .sweep(from: frequency, to: frequency, duration: duration,
                   amplitude: amplitude, pulse: pulse, envelope: envelope)
        }

        /// A logarithmic sine sweep, ascending or descending. The endpoints
        /// specify frequencies in Hz at the first and last frames.
        public static func sweep(
            from: Double, to: Double, duration: TimeInterval, amplitude: Double = 0.25,
            pulse: Pulse? = nil, envelope: Envelope = .init()
        ) -> Self {
            Self(frequencies: (from, to), duration: duration, amplitude: amplitude,
                 pulse: pulse, envelope: envelope)
        }

        /// Silence for the given number of seconds, holding oscillator phase.
        public static func rest(duration: TimeInterval) -> Self {
            Self(frequencies: nil, duration: duration, amplitude: 0,
                 pulse: nil, envelope: .init())
        }
    }

    /// Invalid segment indices are zero-based.
    public enum ValidationError: Error, Equatable, Sendable {
        case invalidSampleRate
        case emptyProgram
        case invalidDuration(segment: Int)
        case invalidFrequency(segment: Int)
        case invalidAmplitude(segment: Int)
        case invalidPulse(segment: Int)
        case invalidEnvelope(segment: Int)
    }

    /// Frames per second, in the range 8,000...192,000.
    public let sampleRate: Double
    /// Total number of frames after rounding each segment independently.
    public let frameCount: Int
    /// Actual playback time in seconds at the specified sample rate.
    public var duration: TimeInterval { Double(frameCount) / sampleRate }
    private let spans: [Span]

    /// Validates a nonempty sequence. Each duration rounds to at least one
    /// frame, and the combined length must fit in an `Int`. Frequencies and
    /// pulse rates must be positive and below half the sample rate. Ramp
    /// durations must be nonnegative. All numeric inputs must be finite.
    public init(segments: [Segment], sampleRate: Double = 48_000) throws {
        guard (8_000...192_000).contains(sampleRate) else { throw ValidationError.invalidSampleRate }
        guard !segments.isEmpty else { throw ValidationError.emptyProgram }
        var timeline: [Span] = []
        var offset = 0
        for (index, segment) in segments.enumerated() {
            guard let count = Int(exactly: (segment.duration * sampleRate).rounded()),
                  count > 0, count <= Int.max - offset else {
                throw ValidationError.invalidDuration(segment: index)
            }
            if let hz = segment.frequencies {
                guard hz.from > 0, hz.from < sampleRate / 2, hz.to > 0, hz.to < sampleRate / 2 else {
                    throw ValidationError.invalidFrequency(segment: index)
                }
            }
            guard (0...1).contains(segment.amplitude) else {
                throw ValidationError.invalidAmplitude(segment: index)
            }
            if let pulse = segment.pulse {
                guard pulse.rate > 0, pulse.rate < sampleRate / 2,
                      pulse.dutyCycle > 0, pulse.dutyCycle < 1 else {
                    throw ValidationError.invalidPulse(segment: index)
                }
            }
            let envelope = segment.envelope
            guard envelope.attack.isFinite, envelope.attack >= 0,
                  envelope.release.isFinite, envelope.release >= 0 else {
                throw ValidationError.invalidEnvelope(segment: index)
            }
            timeline.append(Span(segment: segment, frames: offset..<(offset + count)))
            offset += count
        }
        self.sampleRate = sampleRate
        self.frameCount = offset
        self.spans = timeline
    }

    /// Returns the gated amplitude in 0...1 before applying the sine wave.
    /// Use the playback frame position for haptic timing. Rests and frames
    /// outside the program return zero.
    public func hapticAmplitude(atFrame frame: Int) -> Float {
        guard frame >= 0, frame < frameCount else { return 0 }
        var low = 0
        var high = spans.count
        while low < high {
            let mid = low + (high - low) / 2
            if spans[mid].frames.upperBound <= frame {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return spans[low].gain(at: frame, sampleRate: sampleRate)
    }

    /// Starts a new oscillator at phase zero and the first frame.
    public func makeRenderer() -> Renderer { Renderer(program: self) }

    /// A sequential renderer. Copy a renderer to branch from the same position.
    public struct Renderer: Sendable {
        /// Maximum number of frames returned by one render call.
        public static let maximumFrameCount = 65_536
        /// Index of the next frame to render.
        public private(set) var frameOffset = 0
        public var isFinished: Bool { frameOffset == program.frameCount }
        private let program: ToneProgram
        private var spanIndex = 0
        private var phase = 0.0 // cycles

        fileprivate init(program: ToneProgram) {
            self.program = program
        }

        /// Returns up to `frameCount` normalized mono PCM samples, limited by
        /// `maximumFrameCount` and the remaining frames. Nonpositive requests
        /// and calls after completion return an empty array. The oscillator
        /// runs through closed pulse gates and holds its phase during rests.
        public mutating func render(frameCount: Int) -> [Float] {
            let count = min(frameCount, Self.maximumFrameCount, program.frameCount - frameOffset)
            guard count > 0 else { return [] }
            var samples: [Float] = []
            samples.reserveCapacity(count)
            for _ in 0..<count {
                let span = program.spans[spanIndex]
                if let hz = span.frequency(at: frameOffset) {
                    let gain = span.gain(at: frameOffset, sampleRate: program.sampleRate)
                    samples.append(Float(sin(2 * .pi * phase)) * gain)
                    phase += hz / program.sampleRate
                    if phase >= 1 { phase -= 1 }
                } else {
                    samples.append(0)
                }
                frameOffset += 1
                if frameOffset == span.frames.upperBound { spanIndex += 1 }
            }
            return samples
        }
    }

    private struct Span: Sendable {
        let segment: Segment
        let frames: Range<Int>
        let logStart: Double
        let logStep: Double

        init(segment: Segment, frames: Range<Int>) {
            self.segment = segment
            self.frames = frames
            // Interpolate in log space to avoid overflowing an endpoint ratio.
            if let hz = segment.frequencies, hz.from != hz.to, frames.count > 1 {
                logStart = log(hz.from)
                logStep = (log(hz.to) - logStart) / Double(frames.count - 1)
            } else {
                logStart = 0
                logStep = 0
            }
        }

        func frequency(at frame: Int) -> Double? {
            guard let hz = segment.frequencies else { return nil }
            guard logStep != 0 else { return hz.from }
            if frame == frames.upperBound - 1 { return hz.to }
            return exp(logStart + Double(frame - frames.lowerBound) * logStep)
        }

        func gain(at frame: Int, sampleRate: Double) -> Float {
            guard segment.amplitude > 0 else { return 0 }
            let local = Double(frame - frames.lowerBound)
            let remaining = Double(frames.upperBound - 1 - frame)
            let attack = ramp(local / sampleRate, length: segment.envelope.attack)
            let release = ramp(remaining / sampleRate, length: segment.envelope.release)
            var level = segment.amplitude * min(attack, release)
            if let pulse = segment.pulse {
                let cycles = local * pulse.rate / sampleRate
                let position = cycles - cycles.rounded(.down)
                guard position < pulse.dutyCycle else { return 0 }
                let edge = min(position, pulse.dutyCycle - position)
                level *= ramp(edge, length: min(0.004 * pulse.rate, pulse.dutyCycle / 2))
            }
            return Float(level)
        }

        private func ramp(_ position: Double, length: Double) -> Double {
            guard length > 0, position < length else { return 1 }
            let x = position / length
            return x * x * (3 - 2 * x)
        }
    }
}
