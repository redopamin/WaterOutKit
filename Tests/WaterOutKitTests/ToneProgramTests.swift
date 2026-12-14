import Foundation
import WaterOutKit
import XCTest

final class ToneProgramTests: XCTestCase {
    private let rate = 8_000.0
    private let flat = ToneProgram.Envelope(attack: 0, release: 0)

    func testRoundedSegmentsAndPhaseAcrossRestAndFrequencyChange() throws {
        let program = try ToneProgram(segments: [
            .tone(1_000, duration: 5.4 / rate, amplitude: 0.8, envelope: flat),
            .rest(duration: 1.6 / rate),
            .tone(2_000, duration: 3 / rate, amplitude: 0.8, envelope: flat)
        ], sampleRate: rate)
        XCTAssertEqual(program.frameCount, 10)
        XCTAssertEqual(program.duration, 10 / rate)
        var renderer = program.makeRenderer()
        let samples = renderer.render(frameCount: 11)
        // The first tone advances the phase by five eighths of a cycle.
        let diagonal = Float(0.8 / sqrt(2.0))
        let expected: [Float] = [0, diagonal, 0.8, diagonal, 0, 0, 0, -diagonal, -diagonal, diagonal]
        XCTAssertEqual(samples.count, expected.count)
        for (sample, reference) in zip(samples, expected) {
            XCTAssertEqual(sample, reference, accuracy: 0.000001)
        }
        XCTAssertEqual(program.hapticAmplitude(atFrame: 4), 0.8)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 5), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 6), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 7), 0.8)
        XCTAssertTrue(renderer.isFinished)
        XCTAssertEqual(renderer.frameOffset, program.frameCount)
        XCTAssertTrue(renderer.render(frameCount: 1).isEmpty)
    }

    func testSweepPassesThroughGeometricMidpointInBothDirections() throws {
        let program = try ToneProgram(segments: [
            .sweep(from: 500, to: 2_000, duration: 3 / rate, amplitude: 1, envelope: flat),
            .sweep(from: 2_000, to: 500, duration: 3 / rate, amplitude: 1, envelope: flat),
            .tone(500, duration: 1 / rate, amplitude: 1, envelope: flat)
        ], sampleRate: rate)
        var renderer = program.makeRenderer()
        let samples = renderer.render(frameCount: 7)
        // Frequencies 500, 1000, 2000, 2000, 1000, 500 advance 1, 2, 4, 4, 2, 1 sixteenths.
        let sixteenths: [Double] = [0, 1, 3, 7, 11, 13, 14]
        XCTAssertEqual(samples.count, sixteenths.count)
        for (sample, phase) in zip(samples, sixteenths) {
            XCTAssertEqual(Double(sample), sin(phase * .pi / 8), accuracy: 0.000001)
        }
    }

    func testUnevenChunksAndCopiedRenderersPreserveExactSamples() throws {
        let program = try ToneProgram(segments: [
            .tone(137, duration: 0.1),
            .sweep(from: 120, to: 560, duration: 0.21, pulse: .init(rate: 17)),
            .rest(duration: 0.02),
            .tone(248, duration: 0.03)
        ])
        XCTAssertEqual(program.sampleRate, 48_000)
        var whole = program.makeRenderer()
        let expected = whole.render(frameCount: program.frameCount)
        var renderer = program.makeRenderer()
        XCTAssertTrue(renderer.render(frameCount: .min).isEmpty)
        XCTAssertTrue(renderer.render(frameCount: 0).isEmpty)
        XCTAssertEqual(renderer.frameOffset, 0)
        var actual: [Float] = []
        for size in [1, 10, 4_790, 1, 523, 7_300, 2_256, 802] {
            actual += renderer.render(frameCount: size)
        }
        var copy = renderer
        let tail = renderer.render(frameCount: .max)
        XCTAssertEqual(copy.render(frameCount: 97), Array(tail.prefix(97)))
        XCTAssertTrue(renderer.isFinished)
        XCTAssertFalse(copy.isFinished)
        XCTAssertEqual(actual + tail, expected)
    }

    func testHapticsFollowSmoothedEnvelopeAndGoQuietOutsideProgram() throws {
        let program = try ToneProgram(segments: [
            .tone(450, duration: 17 / rate, amplitude: 0.8,
                  envelope: .init(attack: 4 / rate, release: 4 / rate))
        ], sampleRate: rate)
        XCTAssertEqual(program.hapticAmplitude(atFrame: .min), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 0), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 1), 0.125, accuracy: 0.000001)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 2), 0.4, accuracy: 0.000001)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 4), 0.8)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 12), 0.8)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 14), 0.4, accuracy: 0.000001)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 16), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 17), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: .max), 0)
    }

    func testPulseEdgesAndSilentGatesShareTheAudioClock() throws {
        let program = try ToneProgram(segments: [
            .tone(127, duration: 0.25, amplitude: 0.6,
                  pulse: .init(rate: 8, dutyCycle: 0.5), envelope: flat)
        ], sampleRate: rate)
        var renderer = program.makeRenderer()
        let samples = renderer.render(frameCount: program.frameCount)
        XCTAssertEqual(samples.count, 2_000)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 0), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 16), 0.3, accuracy: 0.000001)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 200), 0.6)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 484), 0.3, accuracy: 0.000001)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 500), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 1_000), 0)
        XCTAssertEqual(program.hapticAmplitude(atFrame: 1_016), 0.3, accuracy: 0.000001)
        for (frame, sample) in samples.enumerated() {
            let amplitude = program.hapticAmplitude(atFrame: frame)
            let carrier = sin(2 * .pi * 127 * Double(frame) / rate)
            XCTAssertEqual(Double(sample), Double(amplitude) * carrier, accuracy: 0.000001)
            if (500..<1_000).contains(frame) {
                XCTAssertEqual(amplitude, 0)
                XCTAssertEqual(sample, 0)
            }
        }
    }

    func testOversizedRequestIsBoundedAndExtremeSweepStaysFinite() throws {
        let program = try ToneProgram(segments: [
            .sweep(from: .leastNonzeroMagnitude, to: 3_999, duration: 10, amplitude: 1)
        ], sampleRate: rate)
        var renderer = program.makeRenderer()
        let first = renderer.render(frameCount: .max)
        XCTAssertEqual(first.count, 65_536)
        XCTAssertFalse(renderer.isFinished)
        let last = renderer.render(frameCount: .max)
        XCTAssertEqual(first.count + last.count, 80_000)
        XCTAssertTrue(renderer.isFinished)
        XCTAssertTrue((first + last).allSatisfy { $0.isFinite && abs($0) <= 1 })
        XCTAssertTrue(last.contains { abs($0) > 0.1 })
    }

    func testInvalidInputsFailBeforeRendering() {
        typealias Failure = ToneProgram.ValidationError
        let tone = ToneProgram.Segment.tone(200, duration: 1)
        func check(_ segment: ToneProgram.Segment, _ expected: Failure, line: UInt = #line) {
            XCTAssertThrowsError(try ToneProgram(segments: [tone, segment], sampleRate: rate),
                                 line: line) {
                XCTAssertEqual($0 as? Failure, expected, line: line)
            }
        }

        XCTAssertThrowsError(try ToneProgram(segments: [])) {
            XCTAssertEqual($0 as? Failure, .emptyProgram)
        }
        for invalid in [Double.nan, .infinity, -1, 0, 7_999, 192_001] {
            XCTAssertThrowsError(try ToneProgram(segments: [tone], sampleRate: invalid)) {
                XCTAssertEqual($0 as? Failure, .invalidSampleRate)
            }
        }
        for invalid in [Double.nan, .infinity, .greatestFiniteMagnitude, -1, 0, 0.1 / rate] {
            check(.rest(duration: invalid), .invalidDuration(segment: 1))
        }
        for invalid in [Double.nan, .infinity, -1, 0, 4_000] {
            check(.tone(invalid, duration: 1), .invalidFrequency(segment: 1))
            check(.sweep(from: 200, to: invalid, duration: 1), .invalidFrequency(segment: 1))
            check(.tone(200, duration: 1, pulse: .init(rate: invalid)), .invalidPulse(segment: 1))
        }
        for invalid in [Double.nan, .infinity, -1, 1.1] {
            check(.tone(200, duration: 1, amplitude: invalid), .invalidAmplitude(segment: 1))
        }
        for invalid in [Double.nan, .infinity, -1, 0, 1] {
            check(.tone(200, duration: 1, pulse: .init(rate: 2, dutyCycle: invalid)),
                  .invalidPulse(segment: 1))
        }
        for invalid in [Double.nan, .infinity, -1] {
            check(.tone(200, duration: 1, envelope: .init(attack: invalid)), .invalidEnvelope(segment: 1))
            check(.tone(200, duration: 1, envelope: .init(release: invalid)), .invalidEnvelope(segment: 1))
        }
    }
}
