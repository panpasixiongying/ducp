import SwiftUI

@MainActor
struct ShortcutRecordingView: View {
    @Binding var shortcut: ClipboardShortcut
    let controller: LocalShortcutController
    @State private var isRecording = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("剪贴板快捷键：\(shortcut.displayName)")
            Button(isRecording ? "按下快捷键…" : "录入快捷键") {
                isRecording = true
                message = "请按下带修饰键的组合，Esc 取消"
                controller.beginRecording(
                    onRecorded: { value in
                        shortcut = value
                        isRecording = false
                        message = nil
                    },
                    onCancelled: {
                        isRecording = false
                        message = nil
                    }
                )
            }
            if let message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onDisappear {
            controller.cancelRecording()
        }
    }
}
