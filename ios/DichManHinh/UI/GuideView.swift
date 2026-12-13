import SwiftUI

/// Trang hướng dẫn sử dụng.
struct GuideView: View {
    var body: some View {
        List {
            Section(L10n.guideQuickTitle) {
                steps(L10n.guideQuickSteps)
            }
            Section(L10n.guideNoPermissionTitle) {
                bullets(L10n.guideNoPermissionSteps)
            }
            Section(L10n.guideTipsTitle) {
                bullets(L10n.guideTips)
            }
            Section(L10n.guidePrivacyTitle) {
                Text(L10n.guidePrivacy)
            }
            Section(L10n.guideWhyTitle) {
                Text(L10n.guideWhy)
            }
        }
        .navigationTitle(L10n.guideTitle)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("guide.list")
    }

    private func steps(_ items: [String]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { index, text in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(index + 1)")
                    .font(.headline.monospacedDigit())
                    .foregroundColor(.accentColor)
                    .accessibilityHidden(true)
                Text(text)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(index + 1). \(text)")
        }
    }

    private func bullets(_ items: [String]) -> some View {
        ForEach(items, id: \.self) { text in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("•")
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
                Text(text)
            }
        }
    }
}
