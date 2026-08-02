import Combine
import Foundation

@MainActor
final class FinderFolderActions: ObservableObject {
    @Published private(set) var currentFolderURL: URL?
    @Published private(set) var message: String?

    private let provider: FinderFolderProviding
    private let terminal: TerminalOpening
    private let pathWriter: PathClipboardWriting

    init(provider: FinderFolderProviding, terminal: TerminalOpening, pathWriter: PathClipboardWriting) {
        self.provider = provider
        self.terminal = terminal
        self.pathWriter = pathWriter
    }

    func refresh() {
        do {
            currentFolderURL = try provider.currentFolderURL()
            message = nil
        } catch {
            currentFolderURL = nil
            message = Self.message(for: error)
        }
    }

    func openTerminal() async {
        guard let currentFolderURL else { return }
        do {
            try await terminal.openTerminal(at: currentFolderURL)
            message = "已在终端中打开文件夹"
        } catch {
            message = Self.message(for: error)
        }
    }

    func copyPath() {
        guard let currentFolderURL else { return }
        do {
            try pathWriter.writePath(currentFolderURL)
            message = "已复制文件夹路径"
        } catch {
            message = Self.message(for: error)
        }
    }

    private static func message(for error: Error) -> String {
        switch error as? FinderFolderError {
        case .notFinder:
            return "请先在 Finder 中打开文件夹"
        case .noWindow:
            return "Finder 中没有打开的窗口"
        case .notDirectory:
            return "当前项目不是文件夹"
        case .automationDenied:
            return "请允许 ducp 控制 Finder"
        case .unavailable, .none:
            return "暂时无法读取 Finder 文件夹"
        }
    }
}
