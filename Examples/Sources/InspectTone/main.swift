import Foundation
import WaterOutKit

// A silent, offline round trip. No audio session or microphone is involved.
let sampleRate = 48_000.0
let program = try ToneProgram(segments: [
    .tone(440, duration: 0.25, amplitude: 0.2),
    .rest(duration: 0.25),
    .tone(880, duration: 0.25, amplitude: 0.2)
], sampleRate: sampleRate)

let framesPerStep = Int(sampleRate / 4)
var renderer = program.makeRenderer()
print("Signal   Frames   Presence   Periodicity   Clarity")
for label in ["440 Hz", "Quiet ", "880 Hz"] {
    // Use small, uneven blocks to mirror a host feeding its own audio queue.
    var samples: [Float] = []
    while samples.count < framesPerStep && !renderer.isFinished {
        samples += renderer.render(frameCount: min(511, framesPerStep - samples.count))
    }
    let result = ToneAnalyzer.analyze(
        samples: samples, sampleRate: sampleRate, bandLow: 420, bandHigh: 460
    )
    print(label, String(format: "%8d %10.3f %13.3f %9.3f",
                        samples.count, result.presence, result.periodicity, result.clarity))
}
