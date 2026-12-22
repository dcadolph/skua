import XCTest

@testable import Skua

final class WildlifeLinkTests: XCTestCase {
    // species is a test species with the given names.
    private func species(common: String, scientific: String) -> WildlifeSpecies {
        WildlifeSpecies(
            taxonId: 1, name: common.isEmpty ? scientific : common, common: common,
            scientific: scientific, group: "birds", count: 3, photoUrl: "", photoCredit: "",
            photoLicense: "", url: "https://www.inaturalist.org/taxa/1")
    }

    // Test 0: A species links to Wikipedia by its scientific name.
    func testScientificName() {
        let url = species(common: "White Ibis", scientific: "Eudocimus albus").articleURL
        XCTAssertEqual(url?.absoluteString, "https://en.wikipedia.org/wiki/Eudocimus_albus")
    }

    // Test 1: A name with characters outside a path is encoded.
    func testEncoded() {
        let url = species(common: "", scientific: "Anolis × sagrei").articleURL
        XCTAssertEqual(url?.absoluteString, "https://en.wikipedia.org/wiki/Anolis_%C3%97_sagrei")
    }

    // Test 2: A species with no scientific name has no article link.
    func testNoScientificName() {
        XCTAssertNil(species(common: "Mystery bird", scientific: " ").articleURL)
    }
}
