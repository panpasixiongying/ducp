import Foundation

/// 一次复制候选的执行结果。
enum CopyResult: Equatable {
    case copied
    case notCopied
    case unavailable
}

/// 一次粘贴请求的执行结果。
enum PasteResult: Equatable {
    case posted
    case needsConfirmation
    case unavailable
}

/// 复制控制器的协议边界。协调器只通过该协议触发自动复制。
protocol SelectionCopying {
    func copySelection(strategy: TextStrategy) async -> CopyResult
}

/// 可由协调器按监听世代调用的复制边界。旧 `SelectionCopying` API 保留给既有替身与
/// 普通调用；生产控制器额外实现此协议，在发送 Cmd+C 前验证指定世代。
protocol GenerationBoundSelectionCopying: SelectionCopying {
    func copySelection(strategy: TextStrategy, expectedGeneration: Int) async -> CopyResult
}

/// 粘贴控制器的协议边界。协调器只通过该协议请求立即或确认粘贴。
protocol Pasting {
    func requestPaste(action: PasteAction) throws -> PasteResult
    func confirmPaste() throws -> PasteResult
    func cancelPaste()
}

/// 对完成选区的自动复制：发送带标记 `Cmd+C`，仅当 `changeCount` 推进时才记录复制成功，
/// 然后对文字剪贴板表示应用当前文本策略。
final class SelectionCopyController: GenerationBoundSelectionCopying {
    private let clipboard: ClipboardClient
    private let poster: KeyboardEventPosting
    private let extractor: KeyContentExtractor
    private let eligibility: ActionEligibilityChecking

    init(
        clipboard: ClipboardClient,
        poster: KeyboardEventPosting,
        extractor: KeyContentExtractor,
        eligibility: ActionEligibilityChecking
    ) {
        self.clipboard = clipboard
        self.poster = poster
        self.extractor = extractor
        self.eligibility = eligibility
    }

    func copySelection(strategy: TextStrategy) async -> CopyResult {
        await copySelection(strategy: strategy, expectedGeneration: nil)
    }

    func copySelection(strategy: TextStrategy, expectedGeneration: Int) async -> CopyResult {
        await copySelection(strategy: strategy, expectedGeneration: Optional(expectedGeneration))
    }

    private func copySelection(strategy: TextStrategy, expectedGeneration: Int?) async -> CopyResult {
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }

        // 发送复制前记录 changeCount：只有其推进才说明目标应用真的把选区写入了剪贴板。
        let snapshotChangeCount = clipboard.changeCount

        do {
            let postResult: Void? = try eligibility.executeIfEligible(for: expectedGeneration) {
                try poster.postCopy()
            }
            guard postResult != nil else { return .unavailable }
        } catch {
            // 无法生成/发送合成事件：本次复制不可用，不触碰剪贴板与交互状态。
            return .unavailable
        }

        let observation = await changeCountAdvanced(
            from: snapshotChangeCount,
            expectedGeneration: expectedGeneration
        )
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        switch observation {
        case .unavailable:
            return .unavailable
        case .unchanged:
            // 来源应用无可复制选区或复制失败：剪贴板不变，不激活下一次双击粘贴。
            return .notCopied
        case .advanced:
            break
        }

        // 复制成功。仅文字载荷且提取结果不同于原文时才改写文字表示；非文字载荷
        // （文件、图片、PDF、自定义数据）与空载荷都保持原样。
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        let copyChangeCount = clipboard.changeCount
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        let payloadKind = clipboard.payloadKind
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        guard clipboard.changeCount == copyChangeCount else { return .notCopied }
        guard payloadKind == .textOnly else { return .copied }

        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        let original = clipboard.plainText()
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        guard clipboard.changeCount == copyChangeCount else { return .notCopied }
        guard let original else { return .copied }

        let resolved = extractor.resolvedText(from: original, strategy: strategy)
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        guard resolved != original else { return .copied }

        // 改写前 fail-closed 复核：自复制以来剪贴板不得再变。并发写入会推进
        // changeCount，这里检测到变化就报告未复制，保留新内容。
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        guard clipboard.changeCount == copyChangeCount else { return .notCopied }

        return clipboard.replaceTextRepresentations(with: resolved) ? .copied : .notCopied
    }

    private enum ChangeCountObservation {
        case advanced
        case unchanged
        case unavailable
    }

    /// 复制后最多观察 500ms（每 25ms 一次）等待剪贴板 `changeCount` 推进。
    private func changeCountAdvanced(
        from snapshot: Int,
        expectedGeneration: Int?
    ) async -> ChangeCountObservation {
        guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
        if clipboard.changeCount != snapshot { return .advanced }
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(25))
            guard eligibility.isEligible(for: expectedGeneration) else { return .unavailable }
            if clipboard.changeCount != snapshot { return .advanced }
        }
        return .unchanged
    }
}
