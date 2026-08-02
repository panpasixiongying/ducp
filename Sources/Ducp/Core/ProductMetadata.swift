import Foundation

/// Public attribution shown by the native About surfaces and release documentation.
enum ProductMetadata {
    static let name = "ducp"
    static let version = "0.1.0"
    static let author = "panpasixiongying"
    static let repositoryURL = URL(string: "https://github.com/panpasixiongying/ducp")!
    static let codeLicense = "PolyForm Noncommercial 1.0.0"
    static let documentationLicense = "CC BY-NC 4.0"
}

struct AboutPresentation: Equatable {
    let title: String
    let versionText: String
    let authorText: String
    let repositoryURL: URL
    let codeLicenseText: String
    let documentationLicenseText: String

    static let current = AboutPresentation(
        title: ProductMetadata.name,
        versionText: "版本 \(ProductMetadata.version)",
        authorText: "作者：\(ProductMetadata.author)",
        repositoryURL: ProductMetadata.repositoryURL,
        codeLicenseText: "源代码：\(ProductMetadata.codeLicense)",
        documentationLicenseText: "文档：\(ProductMetadata.documentationLicense)"
    )
}
