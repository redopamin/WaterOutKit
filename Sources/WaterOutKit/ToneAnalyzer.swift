import Foundation

/// Dimensionless signal features in 0...1. These heuristics describe the PCM
/// window only. They cannot determine moisture levels or diagnose hardware.
public struct ToneAnalysis: Equatable, Sendable {
    /// Periodicity weighted by the presence of the target frequencies.
    public let clarity: Double

    /// Strength of the target band relative to the window's average power.
    public let presence: Double

    /// Best positive normalized autocorrelation at the target periods.
    public let periodicity: Double

    public static let zero = ToneAnalysis(clarity: 0, presence: 0, periodicity: 0)
}

/// Offline, single-channel tone analysis. Call outside real-time audio callbacks.
public enum ToneAnalyzer: Sendable {
    /// Analyzes the newest 180 ms of normalized floating-point PCM, or the
    /// entire buffer if shorter. All frequencies and the sample rate are in Hz.
    ///
    /// Use 8,000...192,000 Hz audio and a positive, ordered band no higher
    /// than 45% of the sample rate. Equal band edges select one frequency.
    /// Invalid parameters, nonfinite samples in the window, near silence,
    /// less than 60 ms of audio, or fewer than two cycles at the upper edge
    /// return `.zero`.
    ///
    /// The search samples at most 96 frequencies and 512 integer lags. Narrow
    /// bands around the expected tone work best. Wide bands can miss a peak,
    /// and short periods near Nyquist have coarse lag resolution.
    public static func analyze(
        samples: [Float],
        sampleRate: Double,
        bandLow: Double,
        bandHigh: Double
    ) -> ToneAnalysis {
        guard sampleRate.isFinite, (8_000...192_000).contains(sampleRate),
              bandLow.isFinite, bandHigh.isFinite,
              bandLow > 0, bandLow <= bandHigh, bandHigh <= 0.45 * sampleRate else {
            return .zero
        }

        let window = samples.suffix(Int(sampleRate * 0.18))
        let count = window.count
        guard Double(count) >= sampleRate * 0.06,
              bandHigh * Double(count) >= 2 * sampleRate else { return .zero }

        var mean = 0.0
        for sample in window {
            guard sample.isFinite else { return .zero }
            mean += Double(sample)
        }
        mean /= Double(count)

        // Remove DC before measuring power. Prefix sums let each lag use
        // exactly the same overlap length without rescanning its energy.
        var centered = [Double](repeating: 0, count: count)
        var energy = [Double](repeating: 0, count: count + 1)
        for (index, sample) in window.enumerated() {
            let value = Double(sample) - mean
            centered[index] = value
            energy[index + 1] = energy[index] + value * value
        }
        let meanPower = energy[count] / Double(count)
        guard meanPower > 1e-7 else { return .zero }

        let periodicity = bandPeriodicity(
            samples: centered, energy: energy, sampleRate: sampleRate,
            low: bandLow, high: bandHigh
        )

        // Autocorrelation alone can accept an out-of-band harmonic. Check
        // its spectral support separately, at roughly one bin per resolution unit.
        let resolution = sampleRate / Double(count)
        let intervals = min(95, Int(((bandHigh - bandLow) / resolution).rounded(.up)))
        var bandPower = 0.0
        for index in 0...intervals {
            let frequency = bandLow + (bandHigh - bandLow) * Double(index) / Double(max(1, intervals))
            bandPower += goertzelPower(samples: centered, sampleRate: sampleRate, frequency: frequency)
        }
        let presence = normalized(bandPower / meanPower, lower: 0.02, upper: 0.12)
        let clarity = normalized(periodicity, lower: 0.25, upper: 0.80) * presence
        return ToneAnalysis(clarity: clarity, presence: presence, periodicity: periodicity)
    }

    private static func bandPeriodicity(
        samples: [Double], energy: [Double], sampleRate: Double, low: Double, high: Double
    ) -> Double {
        // Allow a 5% period-search margin. Bound the ratio before conversion
        // because an extremely small positive lower edge can overflow it.
        let firstLag = Int((sampleRate / min(high * 1.05, sampleRate * 0.45)).rounded())
        let lastLag = Int(min(Double(samples.count / 2), (sampleRate / (low * 0.95)).rounded()))
        guard firstLag <= lastLag else { return 0 }
        let overlap = samples.count - lastLag
        let headPower = energy[overlap]
        guard headPower > 0 else { return 0 }

        let intervals = min(511, lastLag - firstLag)
        var best = 0.0
        for index in 0...intervals {
            let lag = firstLag + (lastLag - firstLag) * index / max(1, intervals)
            let tailPower = energy[overlap + lag] - energy[lag]
            guard tailPower > 0 else { continue }
            var dot = 0.0
            for i in 0..<overlap {
                dot += samples[i] * samples[i + lag]
            }
            best = max(best, dot / (headPower * tailPower).squareRoot())
        }
        return min(1, best)
    }

    private static func goertzelPower(samples: [Double], sampleRate: Double, frequency: Double) -> Double {
        let coefficient = 2 * cos(2 * .pi * frequency / sampleRate)
        var previous = 0.0
        var older = 0.0
        for sample in samples {
            let current = sample + coefficient * previous - older
            older = previous
            previous = current
        }
        let power = previous * previous + older * older - coefficient * previous * older
        let count = Double(samples.count)
        return max(0, power) / (count * count)
    }

    private static func normalized(_ value: Double, lower: Double, upper: Double) -> Double {
        max(0, min((value - lower) / (upper - lower), 1))
    }
}
