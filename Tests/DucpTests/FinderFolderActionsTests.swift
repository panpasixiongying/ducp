import Foundation
import XCTest
@testable import Ducp

@MainActor
final class FinderFolderActionsTests: XCTestCase {
    func testRefreshPublishesCurrentFinderFolder() {
        let folder = URL(fileURLWithPath: "/tmp/ducp-folder")
        let provider = FakeFinderFolderProvider(result: .success(folder))
        let actions = FinderFolderActions(
            provider: provider,
            terminal: FakeTerminalOpener(),
            pathWriter: FakePathWriter()
        )

        actions.refresh()

        XCTAssertEqual(actions.currentFolderURL, folder)
    }

    func testRefreshClearsFolderWhenProviderFails() {
        let provider = FakeFinderFolderProvider(
            result: .success(URL(fileURLWithPath: "/tmp/ducp-folder"))
        )
        let actions = FinderFolderActions(
            provider: provider,
            terminal: FakeTerminalOpener(),
            pathWriter: FakePathWriter()
        )
        actions.refresh()
        provider.result = .failure(.notFinder)

        actions.refresh()

        XCTAssertNil(actions.currentFolderURL)
    }

    func testOpenTerminalUsesCachedFolderURL() {
        let folder = URL(fileURLWithPath: "/tmp/ducp-folder")
        let terminal = FakeTerminalOpener()
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(result: .success(folder)),
            terminal: terminal,
            pathWriter: FakePathWriter()
        )
        actions.refresh()

        actions.openTerminal()

        XCTAssertEqual(terminal.openedFolder, folder)
    }

    func testCopyPathWritesCachedFolderURL() {
        let folder = URL(fileURLWithPath: "/tmp/ducp-folder")
        let writer = FakePathWriter()
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(result: .success(folder)),
            terminal: FakeTerminalOpener(),
            pathWriter: writer
        )
        actions.refresh()

        actions.copyPath()

        XCTAssertEqual(writer.writtenFolder, folder)
    }

    func testActionsDoNothingWithoutCurrentFolder() {
        let terminal = FakeTerminalOpener()
        let writer = FakePathWriter()
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(result: .failure(.noWindow)),
            terminal: terminal,
            pathWriter: writer
        )
        actions.refresh()

        actions.openTerminal()
        actions.copyPath()

        XCTAssertNil(terminal.openedFolder)
        XCTAssertNil(writer.writtenFolder)
    }
}

private final class FakeFinderFolderProvider: FinderFolderProviding {
    var result: Result<URL, FinderFolderError>

    init(result: Result<URL, FinderFolderError>) {
        self.result = result
    }

    func currentFolderURL() throws -> URL {
        try result.get()
    }
}

private final class FakeTerminalOpener: TerminalOpening {
    private(set) var openedFolder: URL?

    func openTerminal(at folderURL: URL) throws {
        openedFolder = folderURL
    }
}

private final class FakePathWriter: PathClipboardWriting {
    private(set) var writtenFolder: URL?

    func writePath(_ folderURL: URL) throws {
        writtenFolder = folderURL
    }
}
