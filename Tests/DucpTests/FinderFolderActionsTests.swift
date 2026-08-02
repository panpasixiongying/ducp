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

    func testOpenTerminalUsesCachedFolderURL() async {
        let folder = URL(fileURLWithPath: "/tmp/ducp-folder")
        let terminal = FakeTerminalOpener()
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(result: .success(folder)),
            terminal: terminal,
            pathWriter: FakePathWriter()
        )
        actions.refresh()

        await actions.openTerminal()

        XCTAssertEqual(terminal.openedFolder, folder)
    }

    func testOpenTerminalPublishesFailureFromTerminal() async {
        let terminal = FakeTerminalOpener(result: .failure(.unavailable))
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(
                result: .success(URL(fileURLWithPath: "/tmp/ducp-folder"))
            ),
            terminal: terminal,
            pathWriter: FakePathWriter()
        )
        actions.refresh()

        await actions.openTerminal()

        XCTAssertEqual(actions.message, "暂时无法读取 Finder 文件夹")
    }

    func testActionsUseCachedFolderWithoutRequeryingProvider() async {
        let originalFolder = URL(fileURLWithPath: "/tmp/ducp-folder")
        let changedFolder = URL(fileURLWithPath: "/tmp/changed-folder")
        let provider = FakeFinderFolderProvider(result: .success(originalFolder))
        let terminal = FakeTerminalOpener()
        let writer = FakePathWriter()
        let actions = FinderFolderActions(
            provider: provider,
            terminal: terminal,
            pathWriter: writer
        )
        actions.refresh()
        provider.result = .success(changedFolder)

        await actions.openTerminal()
        actions.copyPath()

        XCTAssertEqual(provider.callCount, 1)
        XCTAssertEqual(terminal.openedFolder, originalFolder)
        XCTAssertEqual(writer.writtenFolder, originalFolder)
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

    func testActionsDoNothingWithoutCurrentFolder() async {
        let terminal = FakeTerminalOpener()
        let writer = FakePathWriter()
        let actions = FinderFolderActions(
            provider: FakeFinderFolderProvider(result: .failure(.noWindow)),
            terminal: terminal,
            pathWriter: writer
        )
        actions.refresh()

        await actions.openTerminal()
        actions.copyPath()

        XCTAssertNil(terminal.openedFolder)
        XCTAssertNil(writer.writtenFolder)
    }

    func testFinderFolderProviderMapsUnreadableDirectoryToUnavailable() {
        let folder = URL(fileURLWithPath: "/tmp/ducp-unreadable-folder")

        XCTAssertThrowsError(
            try MacFinderFolderProvider.validateFolderURL(
                folder,
                fileManager: UnreadableFileManager()
            )
        ) { error in
            XCTAssertEqual(error as? FinderFolderError, .unavailable)
        }
    }

    func testMacTerminalOpenerMapsWorkspaceFailureToUnavailable() async {
        let opener = MacTerminalOpener(workspace: FailingWorkspace())

        do {
            try await opener.openTerminal(at: URL(fileURLWithPath: "/tmp/ducp-folder"))
            XCTFail("Expected Terminal opening to fail")
        } catch {
            XCTAssertEqual(error as? FinderFolderError, .unavailable)
        }
    }
}

private final class FakeFinderFolderProvider: FinderFolderProviding {
    var result: Result<URL, FinderFolderError>
    private(set) var callCount = 0

    init(result: Result<URL, FinderFolderError>) {
        self.result = result
    }

    func currentFolderURL() throws -> URL {
        callCount += 1
        return try result.get()
    }
}

private final class FakeTerminalOpener: TerminalOpening {
    private(set) var openedFolder: URL?
    private let result: Result<Void, FinderFolderError>

    init(result: Result<Void, FinderFolderError> = .success(())) {
        self.result = result
    }

    @MainActor
    func openTerminal(at folderURL: URL) async throws {
        openedFolder = folderURL
        try result.get()
    }
}

private final class FakePathWriter: PathClipboardWriting {
    private(set) var writtenFolder: URL?

    func writePath(_ folderURL: URL) throws {
        writtenFolder = folderURL
    }
}

private final class UnreadableFileManager: FileManager {
    override func fileExists(
        atPath path: String,
        isDirectory: UnsafeMutablePointer<ObjCBool>?
    ) -> Bool {
        isDirectory?.pointee = true
        return true
    }

    override func isReadableFile(atPath path: String) -> Bool {
        false
    }
}

@MainActor
private final class FailingWorkspace: NSWorkspace {
    override func open(
        _ urls: [URL],
        withApplicationAt appURL: URL,
        configuration: NSWorkspace.OpenConfiguration,
        completionHandler: ((NSRunningApplication?, Error?) -> Void)? = nil
    ) {
        completionHandler?(nil, NSError(domain: "FinderFolderActionsTests", code: 1))
    }
}
