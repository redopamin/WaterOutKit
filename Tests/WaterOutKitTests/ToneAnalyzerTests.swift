import Foundation
import WaterOutKit
import XCTest

final class ToneAnalyzerTests: XCTestCase {
    private func sine(_ frequency: Double, rate: Double = 48_000) -> [Float] {
        (0..<Int(rate * 0.18)).map { index in
            Float(0.5 * sin(2 * .pi * frequency * Double(index) / rate))
        }
    }

    private func analyze(
        _ samples: [Float], rate: Double = 48_000, low: Double = 150, high: Double = 400
    ) -> ToneAnalysis {
        ToneAnalyzer.analyze(samples: samples, sampleRate: rate, bandLow: low, bandHigh: high)
    }

    func testCleanInBandToneAtDifferentSampleRates() {
        for rate in [8_000.0, 44_100, 48_000, 192_000] {
            let reading = analyze(sine(253, rate: rate), rate: rate)
            XCTAssertGreaterThan(reading.presence, 0.9, "rate \(rate)")
            XCTAssertGreaterThan(reading.periodicity, 0.95, "rate \(rate)")
            XCTAssertGreaterThan(reading.clarity, 0.9, "rate \(rate)")
        }
    }

    func testClippingPreservesPeriodicity() {
        let clipped = sine(250).map { max(-0.6, min(0.6, 5 * $0)) }
        let reading = analyze(clipped)
        XCTAssertGreaterThan(reading.periodicity, 0.9)
        XCTAssertGreaterThan(reading.clarity, 0.8)
    }

    func testPeriodicOutOfBandToneHasLowPresence() {
        // A 1,200 Hz tone repeats after four cycles at a 300 Hz lag.
        let reading = analyze(sine(1_200))
        XCTAssertGreaterThan(reading.periodicity, 0.95)
        XCTAssertLessThan(reading.presence, 0.1)
        XCTAssertLessThan(reading.clarity, 0.1)
    }

    func testBroadbandNoiseHasLowPeriodicityAndClarity() {
        var state: UInt64 = 88_172_645_463_325_252
        let noise = (0..<8_640).map { _ -> Float in
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Float(state % 10_000) / 10_000 - 0.5
        }
        let reading = analyze(noise)
        XCTAssertLessThan(reading.periodicity, 0.15)
        XCTAssertLessThan(reading.clarity, 0.1)
    }

    func testSingleFrequencyAndDCOffset() {
        let samples = sine(250).map { $0 + 0.4 }
        let reading = analyze(samples, low: 250, high: 250)
        XCTAssertGreaterThan(reading.clarity, 0.9)
        XCTAssertEqual(analyze([Float](repeating: 0.4, count: samples.count)), .zero)
    }

    func testSilenceAndInsufficientInput() {
        XCTAssertEqual(analyze([]), .zero)
        XCTAssertEqual(analyze([Float](repeating: 0, count: 8_640)), .zero)
        XCTAssertEqual(analyze(sine(250).map { $0 * 0.0001 }), .zero)
        let tone = sine(250)
        XCTAssertEqual(analyze(Array(tone.prefix(2_879))), .zero)
        XCTAssertGreaterThan(analyze(Array(tone.prefix(2_880))).clarity, 0.9)
        XCTAssertEqual(analyze(tone, low: 3, high: 10), .zero)
    }

    func testOnlyNewestWindowIsAnalyzed() {
        let tone = sine(250)
        let silence = [Float](repeating: 0, count: tone.count)
        XCTAssertEqual(analyze(tone + silence), .zero)
        XCTAssertEqual(analyze([.nan] + silence + tone), analyze(tone))
    }

    func testRejectsInvalidParametersAndNonfiniteSamples() {
        var samples = sine(250)
        for rate in [Double.nan, .infinity, -.infinity, -1, 0, 7_999, 192_001, .greatestFiniteMagnitude] {
            XCTAssertEqual(analyze(samples, rate: rate), .zero)
        }
        for invalid in [Double.nan, .infinity, -.infinity, -1, 0, .greatestFiniteMagnitude] {
            XCTAssertEqual(analyze(samples, low: invalid), .zero)
            XCTAssertEqual(analyze(samples, high: invalid), .zero)
        }
        XCTAssertEqual(analyze(samples, low: 400, high: 150), .zero)
        XCTAssertEqual(analyze(samples, high: 21_601), .zero)
        for invalid in [Float.nan, .infinity, -.infinity] {
            samples[100] = invalid
            XCTAssertEqual(analyze(samples), .zero)
        }
    }

    func testExtremeFiniteValuesKeepResultsBounded() {
        let samples = sine(250).map { $0 * Float.greatestFiniteMagnitude }
        let reading = analyze(samples, low: .leastNonzeroMagnitude, high: 400)
        for feature in [reading.clarity, reading.presence, reading.periodicity] {
            XCTAssertTrue((0...1).contains(feature))
        }
        XCTAssertGreaterThan(reading.clarity, 0.8)
    }
}
