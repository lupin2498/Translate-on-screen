import SwiftUI
import UIKit

/// Màn hình kết quả của lượt dịch hiện tại.
struct ResultScreen: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let job = model.job {
            ResultView(job: job)
        } else {
            Text(L10n.noText)
                .foregroundColor(.secondary)
                .navigationTitle(L10n.resultTitle)
        }
    }
}

struct ResultView: View {
    private enum Mode: Int {
        case image
        case list
    }

    @ObservedObject var job: TranslationJob
    @State private var mode = Mode.image
    @State private var showOriginal = false
    @State private var selected: TranslatedBlock?
    @State private var shareItem: ShareItem?
    @State private var toast: String?
    @State private var saving = false

    var body: some View {
        VStack(spacing: 0) {
            switch job.phase {
            case .reading:
                working(L10n.processingOcr)
            case .translating:
                working(L10n.processingTranslate)
            case .empty(let message, let canRetry):
                emptyState(message, canRetry: canRetry)
            case .done:
                done
            }
        }
        .navigationTitle(L10n.resultTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if job.phase == .done {
                    Menu {
                        Button {
                            UIPasteboard.general.string = job.allTranslations
                            show(L10n.copied)
                        } label: {
                            Label(L10n.copyAll, systemImage: "doc.on.doc")
                        }
                        Button {
                            share()
                        } label: {
                            Label(L10n.share, systemImage: "square.and.arrow.up")
                        }
                        Button {
                            save()
                        } label: {
                            Label(L10n.saveImage, systemImage: "square.and.arrow.down")
                        }
                        .disabled(saving)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(L10n.moreActions)
                    .accessibilityIdentifier("result.more")
                }
            }
        }
        .sheet(item: $selected) { block in
            BlockDetailView(block: block) { message in
                show(message)
            }
        }
        .sheet(item: $shareItem) { item in
            ActivityView(items: [item.image])
        }
        .overlay(alignment: .bottom) {
            if let toast = toast {
                Text(toast)
                    .font(.subheadline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.bottom, 72)
                    .transition(.opacity)
                    .accessibilityIdentifier("result.toast")
            }
        }
    }

    private func working(_ label: String) -> some View {
        ZStack {
            ZoomableImageView(image: job.original)
                .opacity(0.35)
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(label)
                    .font(.headline)
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
        .accessibilityIdentifier("result.working")
    }

    private func emptyState(_ message: String, canRetry: Bool) -> some View {
        ZStack {
            ZoomableImageView(image: job.original)
                .opacity(0.35)
            VStack(spacing: 14) {
                Image(systemName: canRetry ? "wifi.exclamationmark" : "text.magnifyingglass")
                    .font(.largeTitle)
                    .foregroundColor(.secondary)
                Text(message)
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("result.message")
                if canRetry {
                    Button(L10n.retry) { job.start() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .frame(maxWidth: 420)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(24)
        }
    }

    private var done: some View {
        VStack(spacing: 0) {
            Picker(L10n.resultTitle, selection: $mode) {
                Text(L10n.modeImage).tag(Mode.image)
                Text(L10n.modeList).tag(Mode.list)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .accessibilityIdentifier("result.mode")

            if let notice = job.notice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundColor(.orange)
                    .padding(.horizontal)
                    .padding(.bottom, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            switch mode {
            case .image:
                ZoomableImageView(image: showOriginal ? job.original : (job.rendered ?? job.original)) { point in
                    if !showOriginal, let block = job.block(at: point) {
                        selected = block
                    }
                }
                .accessibilityLabel(showOriginal ? L10n.original : L10n.translation)
                .accessibilityIdentifier("result.image")
                HStack {
                    Text(L10n.resultHint)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Spacer()
                    Toggle(isOn: $showOriginal) {
                        Text(L10n.showOriginal)
                    }
                    .toggleStyle(.button)
                    .accessibilityIdentifier("result.toggle")
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            case .list:
                List(job.blocks) { block in
                    Button {
                        selected = block
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(block.original)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                            Text(block.translated)
                                .font(.body)
                                .foregroundColor(.primary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .listStyle(.plain)
                .accessibilityIdentifier("result.list")
            }
        }
    }

    private func show(_ message: String) {
        withAnimation { toast = message }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if toast == message {
                withAnimation { toast = nil }
            }
        }
    }

    private func share() {
        guard let image = job.rendered else { return }
        shareItem = ShareItem(image: image)
    }

    private func save() {
        guard let image = job.rendered, !saving else { return }
        saving = true
        Task { @MainActor in
            let ok = await PhotoLibrary.save(image)
            saving = false
            show(ok ? L10n.saved : L10n.saveFailed)
        }
    }
}

/// Ảnh đem chia sẻ (bọc lại để dùng với `sheet(item:)`).
struct ShareItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// Bản gốc và bản dịch của một khối, có nút sao chép.
struct BlockDetailView: View {
    let block: TranslatedBlock
    var onCopied: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section(L10n.original) {
                    Text(block.original)
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = block.original
                        dismiss()
                        onCopied(L10n.copiedOriginal)
                    } label: {
                        Label(L10n.copyOriginal, systemImage: "doc.on.doc")
                    }
                }
                Section(L10n.translation) {
                    Text(block.translated)
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = block.translated
                        dismiss()
                        onCopied(L10n.copied)
                    } label: {
                        Label(L10n.copyTranslation, systemImage: "doc.on.doc")
                    }
                }
            }
            .navigationTitle(L10n.blockDetailTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Bảng chia sẻ của hệ thống.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
