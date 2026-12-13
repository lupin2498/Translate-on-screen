import SwiftUI
import UIKit

/// Các màn hình con trong ngăn xếp điều hướng.
enum Route: Hashable {
    case result
    case settings
    case guide
    case pickSource
    case pickTarget
}

/// Thông báo hiện cho người dùng.
struct AlertInfo: Identifiable, Equatable {
    let id = UUID()
    var message: String
    /// Có nút mở Cài đặt của hệ thống (khi thiếu quyền Ảnh).
    var offersSettings = false
}

/// Trạng thái chung của ứng dụng: lựa chọn ngôn ngữ, kiểu hiển thị, ảnh đang dịch.
@MainActor
final class AppModel: ObservableObject {
    private enum Keys {
        static let source = "source_lang"
        static let target = "target_lang"
    }

    @Published var source: String {
        didSet { defaults.set(source, forKey: Keys.source) }
    }

    @Published var target: String {
        didSet { defaults.set(target, forKey: Keys.target) }
    }

    @Published var style: OverlayStyle {
        didSet {
            guard style != oldValue else { return }
            style.save(to: defaults)
            job?.restyle(style)
        }
    }

    @Published var path: [Route] = []
    @Published var job: TranslationJob?
    @Published var alert: AlertInfo?
    /// Đang lấy ảnh (từ Thư viện ảnh) trước khi dịch.
    @Published var loadingImage = false

    private let defaults: UserDefaults
    private let ocr: OcrRecognizing
    private let translator: Translator
    private let detector: LanguageDetecting

    init(
        defaults: UserDefaults = .standard,
        ocr: OcrRecognizing = VisionOcrEngine(),
        translator: Translator = GoogleTranslator.shared,
        detector: LanguageDetecting = NLLanguageDetector()
    ) {
        self.defaults = defaults
        self.ocr = ocr
        self.translator = translator
        self.detector = detector
        let savedSource = defaults.string(forKey: Keys.source) ?? Languages.auto
        let savedTarget = defaults.string(forKey: Keys.target) ?? "vi"
        source = savedSource == Languages.auto || Languages.codes.contains(savedSource) ? savedSource : Languages.auto
        target = Languages.codes.contains(savedTarget) ? savedTarget : "vi"
        style = OverlayStyle.load(from: defaults)
    }

    var sourceName: String {
        source == Languages.auto ? L10n.autoDetect : Languages.name(of: source)
    }

    var targetName: String { Languages.name(of: target) }

    /// Đổi chiều dịch (chỉ khi đã chọn ngôn ngữ nguồn cụ thể).
    var canSwap: Bool { source != Languages.auto && source != target }

    func swapLanguages() {
        guard canSwap else { return }
        let s = source
        source = target
        target = s
    }

    /// Bắt đầu dịch một ảnh và mở màn hình kết quả.
    func start(with image: UIImage) {
        guard let cg = ImageUtils.normalized(image) else {
            alert = AlertInfo(message: L10n.imageLoadFailed)
            return
        }
        job?.cancel()
        let newJob = TranslationJob(
            image: cg, source: source, target: target, style: style,
            ocr: ocr, translator: translator, detector: detector)
        job = newJob
        path = [.result]
        newJob.start()
    }

    /// Dịch ảnh chụp màn hình mới nhất trong Thư viện ảnh.
    func translateLatestScreenshot() async {
        if loadingImage { return }
        loadingImage = true
        defer { loadingImage = false }
        let access = await PhotoLibrary.requestReadAccess()
        if access == .denied {
            alert = AlertInfo(message: L10n.photosDenied, offersSettings: true)
            return
        }
        guard let image = await PhotoLibrary.latestScreenshot() else {
            alert = access == .limited
                ? AlertInfo(message: L10n.photosLimited, offersSettings: true)
                : AlertInfo(message: L10n.noScreenshot)
            return
        }
        start(with: image)
    }

    /// Dịch ảnh đang nằm trong bộ nhớ tạm.
    func pasteImage() {
        guard UIPasteboard.general.hasImages, let image = UIPasteboard.general.image else {
            alert = AlertInfo(message: L10n.clipboardEmpty)
            return
        }
        start(with: image)
    }

    /// Dịch ảnh từ dữ liệu tệp (ảnh người dùng chọn, ảnh do Phím tắt gửi tới).
    func start(withImageData data: Data?) {
        guard let data = data, let image = UIImage(data: data) else {
            alert = AlertInfo(message: L10n.imageLoadFailed)
            return
        }
        start(with: image)
    }

    func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
