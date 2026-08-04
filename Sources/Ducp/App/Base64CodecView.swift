import SwiftUI

@MainActor
struct Base64CodecView: View {
    private enum Operation: String, CaseIterable {
        case encode
        case decode
    }

    private enum Status: Equatable {
        case success(String)
        case error(String)

        var message: String {
            switch self {
            case let .success(message), let .error(message):
                return message
            }
        }

        var isError: Bool {
            if case .error = self {
                return true
            }
            return false
        }
    }

    let clipboard: ClipboardClient
    let onClose: () -> Void

    @State private var inputText = ""
    @State private var outputText = ""
    @State private var operation: Operation = .encode
    @State private var variant: Base64EncodingVariant = .standard
    @State private var status: Status?
    @FocusState private var inputIsFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button {
                    onClose()
                } label: {
                    Label("返回", systemImage: "chevron.left")
                }
                .buttonStyle(.plain)

                Spacer()

                Text("Base64 编解码")
                    .font(.headline)
            }

            Picker("操作", selection: $operation) {
                Text("编码").tag(Operation.encode)
                Text("解码").tag(Operation.decode)
            }
            .pickerStyle(.segmented)

            Picker("格式", selection: $variant) {
                Text("标准 Base64").tag(Base64EncodingVariant.standard)
                Text("URL-safe Base64").tag(Base64EncodingVariant.urlSafe)
            }
            .pickerStyle(.segmented)

            editorSection(
                title: "输入",
                placeholder: "输入 UTF-8 文本或 Base64 字符串",
                text: $inputText
            )

            HStack(spacing: 8) {
                Button {
                    readClipboard()
                } label: {
                    Label("从剪贴板读取", systemImage: "doc.on.clipboard")
                }

                Button {
                    execute()
                } label: {
                    Label("执行", systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    clear()
                } label: {
                    Label("清空", systemImage: "trash")
                }

                Spacer()
            }

            outputSection

            HStack {
                if let status {
                    Label(
                        status.message,
                        systemImage: status.isError
                            ? "exclamationmark.circle"
                            : "checkmark.circle"
                    )
                    .foregroundStyle(status.isError ? .red : .secondary)
                    .font(.caption)
                    .accessibilityLabel(status.message)
                }

                Spacer()

                Button {
                    copyOutput()
                } label: {
                    Label("复制结果", systemImage: "doc.on.doc")
                }
                .disabled(outputText.isEmpty)
            }
        }
        .padding(16)
        .frame(
            minWidth: 520,
            idealWidth: 560,
            maxWidth: 560,
            minHeight: 460,
            alignment: .topLeading
        )
        .onAppear {
            inputIsFocused = true
        }
    }

    private func editorSection(
        title: String,
        placeholder: String,
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.subheadline.weight(.semibold))

            ZStack(alignment: .topLeading) {
                TextEditor(text: text)
                    .font(.system(.body, design: .monospaced))
                    .focused($inputIsFocused)
                    .frame(minHeight: 132, maxHeight: 176)
                    .scrollContentBackground(.hidden)
                    .padding(4)

                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .foregroundStyle(.secondary)
                        .font(.body)
                        .padding(.leading, 10)
                        .padding(.top, 10)
                        .allowsHitTesting(false)
                }
            }
            .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(.separator, lineWidth: 1)
            )
        }
    }

    private var outputSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("输出")
                .font(.subheadline.weight(.semibold))

            ScrollView([.vertical, .horizontal]) {
                Group {
                    if outputText.isEmpty {
                        Text("执行后显示结果")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(outputText)
                            .textSelection(.enabled)
                    }
                }
                .font(.system(.body, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(10)
            }
            .frame(minHeight: 132, maxHeight: 176)
            .background(.quaternary.opacity(0.28), in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(.separator, lineWidth: 1)
            )
            .accessibilityLabel("输出")
            .accessibilityValue(outputText.isEmpty ? "暂无结果" : outputText)
        }
    }

    private func execute() {
        outputText = ""
        status = nil

        do {
            switch operation {
            case .encode:
                outputText = try Base64Codec.encode(inputText, variant: variant)
            case .decode:
                outputText = try Base64Codec.decode(inputText, variant: variant)
            }
            status = .success("已完成")
        } catch let error as Base64CodecError {
            status = .error(error.message)
        } catch {
            status = .error("处理失败，请检查输入")
        }
    }

    private func readClipboard() {
        guard clipboard.payloadKind == .textOnly else {
            status = .error("当前剪贴板不是纯文本")
            return
        }
        guard let text = clipboard.plainText(), !text.isEmpty else {
            status = .error("剪贴板没有可读取的文本")
            return
        }

        inputText = text
        status = .success("已读取剪贴板")
        inputIsFocused = true
    }

    private func copyOutput() {
        guard !outputText.isEmpty else { return }
        clipboard.writePlainText(outputText)
        status = .success("结果已复制")
    }

    private func clear() {
        inputText = ""
        outputText = ""
        status = nil
        inputIsFocused = true
    }
}

private extension Base64CodecError {
    var message: String {
        switch self {
        case .emptyInput:
            return "请输入内容"
        case .invalidCharacter:
            return "包含当前格式不允许的字符"
        case .invalidPadding:
            return "Base64 填充格式不正确"
        case .invalidBase64:
            return "无法解码这段 Base64 内容"
        case .nonUTF8Result:
            return "解码结果不是 UTF-8 文本"
        }
    }
}
