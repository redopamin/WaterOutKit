# WaterOutKit

Generate mono test tones in Swift, keep a haptic envelope on the same sample clock, and check whether a recorded or synthetic signal contains the tone you expected. The package has no external dependencies and runs offline.

WaterOutKit grew out of work on [WATEROUT for iPhone](https://apps.apple.com/app/id6768068342). The original app shipped before this package existed. This repository contains a reusable implementation of the signal processing techniques, with its own API, examples, and tests. The app's interface, assets, and playback presets remain separate.

## Try it without playing audio

From a checkout with Swift 5.9 or later, run the [example](Examples/Sources/InspectTone/main.swift) on macOS.

```sh
swift run --package-path Examples -c release -Xswiftc -cross-module-optimization InspectTone
```

The example renders three quarter-second windows at 48 kHz and checks for a tone between 420 and 460 Hz. Typical results are rounded to three decimals.

| Input | Frames | Presence | Periodicity | Clarity |
| --- | ---: | ---: | ---: | ---: |
| 440 Hz | 12,000 | 1.000 | 0.998 | 1.000 |
| Silence | 12,000 | 0.000 | 0.000 | 0.000 |
| 880 Hz | 12,000 | 0.000 | 0.998 | 0.000 |

The 880 Hz tone repeats twice in one 440 Hz period. A periodicity check alone would accept it. The separate frequency check keeps its clarity score low.

## Install

Add the following dependency to `Package.swift` and include `.product(name: "WaterOutKit", package: "WaterOutKit")` in your target dependencies. The package declares iOS 13 and macOS 10.15 as minimum deployment targets.

```swift
.package(url: "https://github.com/redopamin/WaterOutKit.git", from: "0.1.0")
```

## Generate and analyze a reference tone

```swift
import WaterOutKit

let program = try ToneProgram(segments: [
    .tone(440, duration: 0.25, amplitude: 0.2),
    .rest(duration: 0.1),
    .sweep(from: 220, to: 440, duration: 0.5, pulse: .init(rate: 4))
], sampleRate: 48_000)

var renderer = program.makeRenderer()
let reference = renderer.render(frameCount: 12_000)
let reading = ToneAnalyzer.analyze(
    samples: reference, sampleRate: program.sampleRate,
    bandLow: 420, bandHigh: 460
)
print(reading.clarity)
```

- **Render in blocks.** Call `render(frameCount:)` until `isFinished` is true. Each call returns at most 65,536 mono Float samples. Phase advances through closed pulse gates and holds during rests. The renderer allocates an array, so prepare buffers outside a real-time audio callback.
- **Synchronize haptics.** Use `program.hapticAmplitude(atFrame:)` with the frame currently playing. The value follows the same ramps and pulse gates as the audio. Your host app handles playback latency and haptic delivery.
- **Check a recording.** Pass normalized mono PCM and its actual sample rate, from 8 to 192 kHz. The analyzer uses the latest 180 ms and needs at least 60 ms and two cycles at the upper band edge. Choose a narrow band around the target, at most 45% of the sample rate. Invalid input, insufficient data, and near silence all return `.zero`.
- **Look up speaker positions.** `SpeakerLayout.forModelIdentifier("iPhone18,4")` returns `.topOnly`. Other listed models return `.dual`. Unlisted identifiers return `.unknown`. This describes built-in hardware only. Check the active audio route separately.

The analyzer combines a Goertzel frequency search with normalized autocorrelation. It samples up to 96 frequencies and 512 lags. Wide bands may miss narrow peaks. Short periods can produce coarse estimates. Scores describe the supplied signal and cannot establish moisture, water removal, or speaker health. The library never opens a microphone, starts playback, changes volume, or sends audio over the network.

## Verify and contribute

```sh
swift test -c release -Xswiftc -cross-module-optimization
```

The [tests](Tests/WaterOutKitTests) cover timing, phase, amplitude bounds, clean and clipped tones, noise, silence, invalid input, speaker lookup, and an end-to-end round trip at four sample rates. They use synthetic data and require no audio hardware.

[redopamin](https://github.com/redopamin) maintains the package. For a bug report, include the Swift version, sample rate, a short synthetic reproducer, and the expected and observed results. Please keep personal recordings and device serial numbers out of issues. For a speaker mapping change, include a public hardware reference. For DSP changes, add a regression test with the proposed fix.

[MIT license](LICENSE)
