import AppKit
import Foundation

protocol FinderFolderProviding {
    func currentFolderURL() throws -> URL
}

@MainActor
protocol TerminalOpening {
    func openTerminal(at folderURL: URL) async throws
}

protocol PathClipboardWriting {
    func writePath(_ folderURL: URL) throws
}

enum FinderFolderError: Error, Equatable {
    case notFinder
    case noWindow
    case notDirectory
    case automationDenied
    case unavailable
}

/// 从最前方 Finder 窗口读取其当前显示的文件夹；不会保留或返回旧结果。
final class MacFinderFolderProvider: FinderFolderProviding {
    private let workspace: NSWorkspace
    private let fileManager: FileManager

    init(workspace: NSWorkspace = .shared, fileManager: FileManager = .default) {
        self.workspace = workspace
        self.fileManager = fileManager
    }

    func currentFolderURL() throws -> URL {
        guard workspace.frontmostApplication?.bundleIdentifier == "com.apple.finder" else {
            throw FinderFolderError.notFinder
        }

        var scriptError: NSDictionary?
        let descriptor = NSAppleScript(source: Self.currentFolderScript)?
            .executeAndReturnError(&scriptError)

        if let scriptError {
            throw Self.finderError(from: scriptError)
        }
        guard let path = descriptor?.stringValue else {
            throw FinderFolderError.unavailable
        }
        guard !path.isEmpty else {
            throw FinderFolderError.noWindow
        }

        return try Self.validateFolderURL(
            URL(fileURLWithPath: path),
            fileManager: fileManager
        )
    }

    static func validateFolderURL(_ folderURL: URL, fileManager: FileManager) throws -> URL {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: folderURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            throw FinderFolderError.notDirectory
        }
        guard fileManager.isReadableFile(atPath: folderURL.path) else {
            throw FinderFolderError.unavailable
        }
        return folderURL
    }

    private static let currentFolderScript = """
    tell application "Finder"
        if (count of Finder windows) is 0 then return ""
        set folderAlias to (target of front Finder window) as alias
        return POSIX path of folderAlias
    end tell
    """

    private static func finderError(from error: NSDictionary) -> FinderFolderError {
        let number = error[NSAppleScript.errorNumber] as? Int
        let message = (error[NSAppleScript.errorMessage] as? String ?? "").lowercased()

        if number == -1743 || number == -128 || message.contains("not authorized")
            || message.contains("not permitted") || message.contains("permission") {
            return .automationDenied
        }
        if number == -1728 || message.contains("window") {
            return .noWindow
        }
        return .unavailable
    }
}

/// 使用系统 Terminal 打开指定文件夹。
@MainActor
final class MacTerminalOpener: TerminalOpening {
    private let workspace: NSWorkspace
    private let terminalURL: URL

    init(
        workspace: NSWorkspace = .shared,
        terminalURL: URL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
    ) {
        self.workspace = workspace
        self.terminalURL = terminalURL
    }

    func openTerminal(at folderURL: URL) async throws {
        guard FileManager.default.fileExists(atPath: terminalURL.path) else {
            throw FinderFolderError.unavailable
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            workspace.open(
                [folderURL],
                withApplicationAt: terminalURL,
                configuration: NSWorkspace.OpenConfiguration()
            ) { application, error in
                if error != nil {
                    continuation.resume(throwing: FinderFolderError.unavailable)
                } else if application != nil {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: FinderFolderError.unavailable)
                }
            }
        }
    }
}

/// 将 Finder 文件夹的普通 POSIX 路径写入系统剪贴板。
final class MacPathClipboardWriter: PathClipboardWriting {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    func writePath(_ folderURL: URL) throws {
        pasteboard.clearContents()
        guard pasteboard.setString(folderURL.path, forType: .string) else {
            throw FinderFolderError.unavailable
        }
    }
}
