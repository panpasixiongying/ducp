import XCTest
@testable import Ducp

final class ProductMetadataTests: XCTestCase {
    func testPublicMetadataUsesTheDucpReleaseIdentity() {
        XCTAssertEqual(ProductMetadata.name, "ducp")
        XCTAssertEqual(ProductMetadata.version, "0.1.0")
        XCTAssertEqual(ProductMetadata.author, "panpasixiongying")
        XCTAssertEqual(ProductMetadata.repositoryURL.absoluteString, "https://github.com/panpasixiongying/ducp")
    }

    func testPublicMetadataExplainsTheMixedLicenses() {
        XCTAssertTrue(ProductMetadata.codeLicense.contains("PolyForm Noncommercial"))
        XCTAssertTrue(ProductMetadata.documentationLicense.contains("CC BY-NC 4.0"))
    }
}
