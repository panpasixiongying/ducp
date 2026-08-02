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

    func testAboutPresentationContainsAttributionAndRepository() {
        let about = AboutPresentation.current

        XCTAssertEqual(about.title, "ducp")
        XCTAssertEqual(about.versionText, "版本 0.1.0")
        XCTAssertEqual(about.authorText, "作者：panpasixiongying")
        XCTAssertEqual(about.repositoryURL.absoluteString, "https://github.com/panpasixiongying/ducp")
        XCTAssertEqual(about.codeLicenseText, "源代码：PolyForm Noncommercial 1.0.0")
        XCTAssertEqual(about.documentationLicenseText, "文档：CC BY-NC 4.0")
    }
}
