import WaterOutKit
import XCTest

final class SpeakerLayoutTests: XCTestCase {
    func testTopOnlyModelAndAdjacentDualModels() {
        XCTAssertEqual(SpeakerLayout.forModelIdentifier("iPhone18,3"), .dual)
        XCTAssertEqual(SpeakerLayout.forModelIdentifier("iPhone18,4"), .topOnly)
        XCTAssertEqual(SpeakerLayout.forModelIdentifier("iPhone18,5"), .dual)
    }

    func testDualModelsIncludeRegionalAndCompactVariants() {
        for identifier in ["iPhone11,4", "iPhone11,6", "iPhone12,8", "iPhone14,6", "iPhone17,5"] {
            XCTAssertEqual(SpeakerLayout.forModelIdentifier(identifier), .dual, identifier)
        }
    }

    func testUnlistedVariantsAndFutureGenerationsRemainUnknown() {
        for identifier in ["iPhone11,3", "iPhone18,99", "iPhone99,1", "iPad18,4"] {
            XCTAssertEqual(SpeakerLayout.forModelIdentifier(identifier), .unknown, identifier)
        }
    }

    func testMalformedIdentifiersDoNotMatch() {
        for identifier in ["", "iphone18,4", "iPhone18,4 ", "iPhone18,04", "iPhone18,4extra"] {
            XCTAssertEqual(SpeakerLayout.forModelIdentifier(identifier), .unknown, identifier)
        }
    }
}
