import XCTest
@testable import Ducp

@MainActor
final class ClipboardHistoryStoreTests: XCTestCase {
    func testStartUsesCurrentChangeCountAsBaseline() {
        let clipboard = FakeHistoryClipboard(changeCount: 4, payloadKind: .textOnly, text: "before")
        let store = ClipboardHistoryStore(clipboard: clipboard, limit: 20)

        store.start()
        store.refresh()

        XCTAssertTrue(store.items.isEmpty)
    }

    func testRefreshRecordsOnlyTextAfterBaseline() {
        let clipboard = FakeHistoryClipboard(changeCount: 4, payloadKind: .textOnly, text: "before")
        let store = ClipboardHistoryStore(clipboard: clipboard)
        store.start()

        clipboard.changeCount = 5
        clipboard.text = "after"
        store.refresh()

        XCTAssertEqual(store.items, ["after"])
    }

    func testRefreshIgnoresEmptyAndNonTextPayloads() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .empty, text: nil)
        let store = ClipboardHistoryStore(clipboard: clipboard)
        store.start()

        clipboard.changeCount = 2
        clipboard.payloadKind = .containsNonText
        clipboard.text = "file name"
        store.refresh()

        XCTAssertTrue(store.items.isEmpty)
    }

    func testDuplicateTextMovesToTheFront() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard, limit: 3)
        store.start()

        refresh(store, clipboard, to: "one", changeCount: 2)
        refresh(store, clipboard, to: "two", changeCount: 3)
        refresh(store, clipboard, to: "one", changeCount: 4)

        XCTAssertEqual(store.items, ["one", "two"])
    }

    func testLimitDropsOldestEntries() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard, limit: 2)
        store.start()

        refresh(store, clipboard, to: "one", changeCount: 2)
        refresh(store, clipboard, to: "two", changeCount: 3)
        refresh(store, clipboard, to: "three", changeCount: 4)

        XCTAssertEqual(store.items, ["three", "two"])
    }

    func testSetLimitTruncatesOldestEntriesImmediately() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard, limit: 3)
        store.start()
        refresh(store, clipboard, to: "one", changeCount: 2)
        refresh(store, clipboard, to: "two", changeCount: 3)
        refresh(store, clipboard, to: "three", changeCount: 4)

        store.setLimit(2)

        XCTAssertEqual(store.items, ["three", "two"])
    }

    func testStopClearsHistoryAndStopsRecording() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard)
        store.start()
        refresh(store, clipboard, to: "one", changeCount: 2)

        store.stop()
        clipboard.changeCount = 3
        clipboard.text = "two"
        store.refresh()

        XCTAssertTrue(store.items.isEmpty)
        XCTAssertFalse(store.isRunning)
    }

    func testCopyWritesSelectedTextToClipboard() {
        let clipboard = FakeHistoryClipboard(changeCount: 1, payloadKind: .textOnly, text: "one")
        let store = ClipboardHistoryStore(clipboard: clipboard)

        store.copy("previous")

        XCTAssertEqual(clipboard.writtenPlainText, "previous")
    }

    private func refresh(
        _ store: ClipboardHistoryStore,
        _ clipboard: FakeHistoryClipboard,
        to text: String,
        changeCount: Int
    ) {
        clipboard.changeCount = changeCount
        clipboard.payloadKind = .textOnly
        clipboard.text = text
        store.refresh()
    }
}

private final class FakeHistoryClipboard: ClipboardClient {
    var changeCount: Int
    var payloadKind: ClipboardPayloadKind
    var text: String?
    private(set) var writtenPlainText: String?

    init(changeCount: Int, payloadKind: ClipboardPayloadKind, text: String?) {
        self.changeCount = changeCount
        self.payloadKind = payloadKind
        self.text = text
    }

    var canReplaceTextRepresentations: Bool { payloadKind == .textOnly }
    func plainText() -> String? { text }
    func replaceTextRepresentations(with text: String) -> Bool { false }

    func writePlainText(_ text: String) {
        writtenPlainText = text
        self.text = text
        changeCount += 1
    }
}
