import SwiftUI

@MainActor
struct ClipboardHistoryView: View {
    @ObservedObject var store: ClipboardHistoryStore
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("返回") { onClose() }
            if store.items.isEmpty {
                Text("暂无剪贴板文本")
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(store.items, id: \.self) { item in
                            Button {
                                store.copy(item)
                                onClose()
                            } label: {
                                Text(item)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
    }
}
