import Combine
import Foundation

@MainActor
final class ClipboardHistoryStore: ObservableObject {
    @Published private(set) var items: [String] = []
    @Published private(set) var isRunning = false

    private let clipboard: ClipboardClient
    private var limit: Int
    private var baselineChangeCount: Int?
    private var timer: Timer?

    init(clipboard: ClipboardClient, limit: Int = 20) {
        self.clipboard = clipboard
        self.limit = Self.normalizedLimit(limit)
    }

    func start() {
        timer?.invalidate()
        items = []
        baselineChangeCount = clipboard.changeCount
        isRunning = true

        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        baselineChangeCount = nil
        items = []
        isRunning = false
    }

    func refresh() {
        guard isRunning, let baselineChangeCount else { return }

        let currentChangeCount = clipboard.changeCount
        guard currentChangeCount != baselineChangeCount else { return }
        self.baselineChangeCount = currentChangeCount

        guard clipboard.payloadKind == .textOnly,
              let text = clipboard.plainText(),
              !text.isEmpty
        else { return }

        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        truncateItemsToLimit()
    }

    func copy(_ item: String) {
        clipboard.writePlainText(item)
    }

    func setLimit(_ limit: Int) {
        self.limit = Self.normalizedLimit(limit)
        truncateItemsToLimit()
    }

    private func truncateItemsToLimit() {
        if items.count > limit {
            items.removeLast(items.count - limit)
        }
    }

    private static func normalizedLimit(_ value: Int) -> Int {
        min(max(value, 1), 100)
    }
}
