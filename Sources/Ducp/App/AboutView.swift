import SwiftUI

struct AboutView: View {
    let presentation: AboutPresentation
    let onClose: () -> Void

    init(
        presentation: AboutPresentation = .current,
        onClose: @escaping () -> Void
    ) {
        self.presentation = presentation
        self.onClose = onClose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(presentation.title)
                .font(.title2.weight(.semibold))
            Text(presentation.versionText)
                .foregroundStyle(.secondary)
            Text(presentation.authorText)
            Link("打开 GitHub 项目", destination: presentation.repositoryURL)
            Divider()
            Text(presentation.codeLicenseText)
                .font(.caption)
            Text(presentation.documentationLicenseText)
                .font(.caption)
            HStack {
                Spacer()
                Button("返回") {
                    onClose()
                }
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}
