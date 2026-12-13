import PhotosUI
import SwiftUI

/// Màn hình chính: chọn ngôn ngữ và nguồn ảnh cần dịch.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var pickedItem: PhotosPickerItem?
    @State private var loadingPicked = false

    var body: some View {
        List {
            Section {
                NavigationLink(value: Route.pickSource) {
                    LabeledContent(L10n.sourceLang, value: model.sourceName)
                }
                .accessibilityIdentifier("home.source")
                NavigationLink(value: Route.pickTarget) {
                    LabeledContent(L10n.targetLang, value: model.targetName)
                }
                .accessibilityIdentifier("home.target")
                Button {
                    model.swapLanguages()
                } label: {
                    Label(L10n.swap, systemImage: "arrow.up.arrow.down")
                }
                .disabled(!model.canSwap)
            } footer: {
                Text(L10n.homeLanguageHint)
            }

            Section {
                Button {
                    Task { await model.translateLatestScreenshot() }
                } label: {
                    HStack {
                        Label(L10n.translateLatest, systemImage: "camera.viewfinder")
                            .font(.headline)
                        Spacer()
                        if model.loadingImage { ProgressView() }
                    }
                }
                .disabled(model.loadingImage)
                .accessibilityIdentifier("home.latest")

                PhotosPicker(selection: $pickedItem, matching: .images) {
                    HStack {
                        Label(L10n.pickImage, systemImage: "photo.on.rectangle")
                        Spacer()
                        if loadingPicked { ProgressView() }
                    }
                }
                .accessibilityIdentifier("home.pick")

                Button {
                    model.pasteImage()
                } label: {
                    Label(L10n.pasteImage, systemImage: "doc.on.clipboard")
                }
                .accessibilityIdentifier("home.paste")
            } header: {
                Text(L10n.homeImageHeader)
            } footer: {
                Text(L10n.homeImageHint)
            }

            if model.job != nil {
                Section {
                    NavigationLink(value: Route.result) {
                        Label(L10n.homeLastResult, systemImage: "clock.arrow.circlepath")
                    }
                }
            }

            Section {
                NavigationLink(value: Route.settings) {
                    Label(L10n.displaySettings, systemImage: "textformat.size")
                }
                .accessibilityIdentifier("home.settings")
                NavigationLink(value: Route.guide) {
                    Label(L10n.guide, systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("home.guide")
            }
        }
        .navigationTitle(L10n.appName)
        .onChange(of: pickedItem) { item in
            guard let item = item else { return }
            loadingPicked = true
            Task { @MainActor in
                let data = try? await item.loadTransferable(type: Data.self)
                loadingPicked = false
                pickedItem = nil
                model.start(withImageData: data)
            }
        }
    }
}

/// Danh sách chọn ngôn ngữ, có ô tìm kiếm.
struct LanguagePickerView: View {
    let title: String
    let languages: [Language]
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [Language] {
        let q = query.trimmed
        if q.isEmpty { return languages }
        return languages.filter {
            $0.name.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || $0.code.caseInsensitiveCompare(q) == .orderedSame
        }
    }

    var body: some View {
        List(filtered) { language in
            Button {
                selection = language.code
                dismiss()
            } label: {
                HStack {
                    Text(language.name)
                        .foregroundColor(.primary)
                    Spacer()
                    if language.code == selection {
                        Image(systemName: "checkmark")
                            .foregroundColor(.accentColor)
                    }
                }
            }
            .accessibilityAddTraits(language.code == selection ? .isSelected : [])
        }
        .searchable(text: $query, prompt: Text(L10n.searchLanguage))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
