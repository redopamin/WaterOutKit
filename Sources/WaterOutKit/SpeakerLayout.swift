/// The expected built-in speaker positions for an iPhone model.
///
/// This static classification describes the hardware design. It gives no
/// information about the current audio route or the condition of a speaker.
public enum SpeakerLayout: Equatable, Sendable {
    /// A single speaker at the top of the phone.
    case topOnly

    /// One speaker at the top and another at the bottom.
    case dual

    /// The identifier is outside the lookup table.
    case unknown

    /// Looks up an exact, case-sensitive model identifier such as `iPhone18,4`.
    ///
    /// Supply the identifier explicitly. Unlisted models, including new variants
    /// of a listed generation, return ``unknown``.
    public static func forModelIdentifier(_ identifier: String) -> SpeakerLayout {
        switch identifier {
        case "iPhone18,4":
            return .topOnly
        case "iPhone11,2", "iPhone11,4", "iPhone11,6", "iPhone11,8",
             "iPhone12,1", "iPhone12,3", "iPhone12,5", "iPhone12,8",
             "iPhone13,1", "iPhone13,2", "iPhone13,3", "iPhone13,4",
             "iPhone14,2", "iPhone14,3", "iPhone14,4", "iPhone14,5",
             "iPhone14,6", "iPhone14,7", "iPhone14,8",
             "iPhone15,2", "iPhone15,3", "iPhone15,4", "iPhone15,5",
             "iPhone16,1", "iPhone16,2",
             "iPhone17,1", "iPhone17,2", "iPhone17,3", "iPhone17,4", "iPhone17,5",
             "iPhone18,1", "iPhone18,2", "iPhone18,3", "iPhone18,5":
            return .dual
        default:
            return .unknown
        }
    }
}
