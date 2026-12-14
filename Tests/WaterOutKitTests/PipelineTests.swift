import WaterOutKit
import XCTest

final class PipelineTests: XCTestCase {
    func testReferenceToneAndRestRoundTripAcrossSampleRates() throws {
        for rate in [8_000, 44_100, 48_000, 96_000] {
            let program = try ToneProgram(segments: [
                .tone(440, duration: 0.25, amplitude: 0.2),
                .rest(duration: 0.25),
                .tone(880, duration: 0.25, amplitude: 0.2)
            ], sampleRate: Double(rate))
            var renderer = program.makeRenderer()
            var readings = [ToneAnalysis]()
            for _ in 0..<3 {
                var samples = [Float]()
                while samples.count < rate / 4 {
                    let count = min(511, rate / 4 - samples.count)
                    let block = renderer.render(frameCount: count)
                    guard block.count == count else { return XCTFail("Truncated block at \(rate) Hz") }
                    samples += block
                }
                readings.append(ToneAnalyzer.analyze(
                    samples: samples, sampleRate: Double(rate), bandLow: 420, bandHigh: 460
                ))
            }
            XCTAssertTrue(renderer.isFinished)
            XCTAssertGreaterThan(readings[0].clarity, 0.8, "Sample rate \(rate) Hz")
            XCTAssertEqual(readings[1], .zero)
            XCTAssertLessThan(readings[2].clarity, 0.2, "Sample rate \(rate) Hz")
        }
    }
}
