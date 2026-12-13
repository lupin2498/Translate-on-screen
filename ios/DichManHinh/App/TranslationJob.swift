import SwiftUI
import UIKit

/// Một lượt dịch ảnh: đọc chữ -> dịch -> vẽ bản dịch đè lên ảnh.
@MainActor
final class TranslationJob: ObservableObject, Identifiable {
    enum Phase: Equatable {
        case reading
        case translating
        case done
        /// Không có gì để hiện: thông báo và có cho thử lại không (lỗi mạng...).
        case empty(message: String, canRetry: Bool)
    }

    nonisolated let id = UUID()
    let image: CGImage
    /// Ảnh gốc để hiển thị.
    let original: UIImage
    let source: String
    let target: String

    @Published private(set) var phase: Phase = .reading
    @Published private(set) var blocks: [TranslatedBlock] = []
    /// Ảnh đã vẽ bản dịch.
    @Published private(set) var rendered: UIImage?
    /// Cảnh báo khi chỉ dịch được một phần.
    @Published private(set) var notice: String?

    private var laid: [LaidBlock] = []
    private var style: OverlayStyle
    private var pixels: PixelBuffer?
    private var task: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private let ocr: OcrRecognizing
    private let translator: Translator
    private let detector: LanguageDetecting

    init(
        image: CGImage, source: String, target: String, style: OverlayStyle,
        ocr: OcrRecognizing, translator: Translator, detector: LanguageDetecting
    ) {
        self.image = image
        self.original = UIImage(cgImage: image)
        self.source = source
        self.target = target
        self.style = style
        self.ocr = ocr
        self.translator = translator
        self.detector = detector
    }

    var isWorking: Bool { phase == .reading || phase == .translating }

    func start() {
        task?.cancel()
        renderTask?.cancel()
        phase = .reading
        notice = nil
        task = Task { [weak self] in
            await self?.run()
        }
    }

    func cancel() {
        task?.cancel()
        renderTask?.cancel()
    }

    private func run() async {
        do {
            let read = try await ocr.recognize(image, source: source)
            if Task.isCancelled { return }
            phase = .translating
            let outcome = try await TranslationPipeline.run(
                ocr: read.blocks, unreadable: read.unreadable, source: source, target: target,
                detector: detector, translator: translator)
            if Task.isCancelled { return }
            switch outcome.status {
            case .ok:
                blocks = outcome.blocks
                notice = outcome.message
                await render()
                if Task.isCancelled { return }
                phase = .done
            case .noText, .nothingToTranslate:
                phase = .empty(message: outcome.message ?? L10n.noText, canRetry: false)
            case .failed:
                phase = .empty(message: outcome.message ?? L10n.networkError, canRetry: true)
            }
        } catch is CancellationError {
            // lượt dịch khác đã thay thế
        } catch {
            if Task.isCancelled { return }
            phase = .empty(message: L10n.genericError(error.localizedDescription), canRetry: true)
        }
    }

    /// Vẽ lại bản dịch khi người dùng đổi kiểu hiển thị.
    func restyle(_ newStyle: OverlayStyle) {
        style = newStyle
        guard phase == .done else { return }
        renderTask?.cancel()
        renderTask = Task { [weak self] in
            await self?.render()
        }
    }

    private func render() async {
        let image = self.image
        let blocks = self.blocks
        let style = self.style
        let known = self.pixels
        let result = await Task.detached(priority: .userInitiated) { () -> (RenderedOverlay, PixelBuffer?) in
            let px = known ?? ImageUtils.pixels(of: image)
            return (OverlayRenderer.render(image: image, blocks: blocks, style: style, pixels: px), px)
        }.value
        if Task.isCancelled { return }
        pixels = result.1
        laid = result.0.laid
        rendered = result.0.image
    }

    /// Khối bản dịch nằm tại điểm `point` (toạ độ pixel của ảnh).
    func block(at point: CGPoint) -> TranslatedBlock? {
        guard let index = OverlayRenderer.hitTest(point, in: laid), index < blocks.count else { return nil }
        return blocks[index]
    }

    /// Toàn bộ bản dịch, mỗi khối một đoạn.
    var allTranslations: String {
        blocks.map { $0.translated }.joined(separator: "\n\n")
    }
}
