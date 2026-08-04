import XCTest
@testable import Ducp

final class Base64CodecTests: XCTestCase {
    func testEncodesAndDecodesStandardASCII() throws {
        let encoded = try Base64Codec.encode("Hello", variant: .standard)

        XCTAssertEqual(encoded, "SGVsbG8=")
        XCTAssertEqual(try Base64Codec.decode(encoded, variant: .standard), "Hello")
    }

    func testRoundTripsUnicodeUTF8() throws {
        let value = "你好，ducp 👋"
        let encoded = try Base64Codec.encode(value, variant: .standard)

        XCTAssertEqual(try Base64Codec.decode(encoded, variant: .standard), value)
    }

    func testURLSafeEncodingReplacesStandardSymbols() throws {
        XCTAssertEqual(try Base64Codec.encode("\u{0BFF}", variant: .standard), "4K+/")
        XCTAssertEqual(try Base64Codec.encode("\u{0BFF}", variant: .urlSafe), "4K-_")
    }

    func testURLSafeDecodingAcceptsMissingPaddingAndWhitespace() throws {
        XCTAssertEqual(
            try Base64Codec.decode("  SGk \n", variant: .urlSafe),
            "Hi"
        )
    }

    func testStandardModeRejectsURLSafeAlphabet() {
        XCTAssertThrowsError(try Base64Codec.decode("-_8=", variant: .standard))
    }

    func testURLSafeModeRejectsStandardAlphabet() {
        XCTAssertThrowsError(try Base64Codec.decode("+/8=", variant: .urlSafe))
    }

    func testRejectsInvalidPaddingAndLength() {
        XCTAssertThrowsError(try Base64Codec.decode("A=AA", variant: .standard))
        XCTAssertThrowsError(try Base64Codec.decode("A", variant: .standard))
    }

    func testRejectsNonUTF8DecodedBytes() {
        XCTAssertThrowsError(try Base64Codec.decode("//8=", variant: .standard))
    }

    func testRejectsEmptyInputForEncodeAndDecode() {
        XCTAssertThrowsError(try Base64Codec.encode("", variant: .standard))
        XCTAssertThrowsError(try Base64Codec.decode("", variant: .standard))
    }
}
