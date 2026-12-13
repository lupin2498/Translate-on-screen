import Foundation

/// Chuỗi giao diện tiếng Việt (bám theo bản Android).
enum L10n {
    static let appName = "Dịch Màn Hình"
    static let sourceLang = "Ngôn ngữ nguồn"
    static let targetLang = "Dịch sang"
    static let swap = "Đổi chiều"
    static let autoDetect = "Tự nhận diện"

    static let translateLatest = "Dịch ảnh chụp màn hình mới nhất"
    static let pickImage = "Chọn ảnh"
    static let pasteImage = "Dán ảnh"
    static let displaySettings = "Cài đặt hiển thị bản dịch"
    static let guide = "Hướng dẫn"

    static let processingOcr = "Đang đọc chữ trên ảnh…"
    static let processingTranslate = "Đang dịch…"

    static let noText = "Không tìm thấy chữ trên ảnh"
    static let unreadableText =
        "Có chữ nhưng không đọc được rõ. Hãy chọn đúng ngôn ngữ nguồn (ví dụ tiếng Nga, tiếng Ả Rập, tiếng Thái) rồi thử lại."
    static let rateLimited = "Google Dịch đang tạm giới hạn yêu cầu từ mạng của bạn. Hãy thử lại sau ít phút."
    static let networkError = "Không kết nối được Google Dịch. Hãy kiểm tra mạng rồi thử lại."
    static let copied = "Đã sao chép bản dịch"
    static let copiedOriginal = "Đã sao chép bản gốc"

    static func nothingToTranslate(_ count: Int, _ targetName: String) -> String {
        "Đọc được \(count) đoạn chữ nhưng đều là \(targetName) hoặc không cần dịch"
    }

    static func partialFailed(_ failed: Int, _ total: Int) -> String {
        "\(failed)/\(total) đoạn chưa dịch được (lỗi mạng hoặc Google tạm giới hạn)"
    }

    static func genericError(_ message: String?) -> String {
        "Lỗi: \(message ?? "không dịch được")"
    }

    // Màn hình chính
    static let homeLanguageHint =
        "Để \"Tự nhận diện\" khi màn hình có nhiều thứ tiếng: đoạn nào đã ở ngôn ngữ đích sẽ được giữ nguyên."
    static let homeImageHeader = "Ảnh cần dịch"
    static let homeImageHint =
        "Chụp màn hình trước, rồi mở ứng dụng và bấm nút đầu tiên. Chữ được đọc ngay trên máy; chỉ phần chữ được gửi tới Google Dịch."
    static let homeLastResult = "Xem lại bản dịch gần nhất"
    static let searchLanguage = "Tìm ngôn ngữ"

    // Quyền Ảnh / nguồn ảnh
    static let photosDenied =
        "Ứng dụng chưa được phép xem Thư viện ảnh. Hãy mở Cài đặt > Dịch Màn Hình > Ảnh và chọn \"Toàn bộ quyền truy cập\", hoặc dùng nút \"Chọn ảnh\"."
    static let photosLimited =
        "Bạn đang cho phép xem một số ảnh nhất định nên có thể không thấy ảnh chụp màn hình mới nhất. Hãy cho phép truy cập toàn bộ ảnh hoặc dùng nút \"Chọn ảnh\"."
    static let noScreenshot = "Không tìm thấy ảnh chụp màn hình nào trong Thư viện ảnh."
    static let imageLoadFailed = "Không mở được ảnh này."
    static let clipboardEmpty = "Bộ nhớ tạm không có ảnh. Hãy sao chép một ảnh rồi thử lại."
    static let openSettings = "Mở Cài đặt"
    static let cancel = "Huỷ"
    static let close = "Đóng"
    static let retry = "Thử lại"

    // Màn hình kết quả
    static let resultTitle = "Bản dịch"
    static let showOriginal = "Gốc"
    static let showTranslated = "Dịch"
    static let modeImage = "Ảnh"
    static let modeList = "Danh sách"
    static let share = "Chia sẻ"
    static let saveImage = "Lưu ảnh"
    static let saved = "Đã lưu ảnh vào Thư viện ảnh"
    static let saveFailed = "Không lưu được ảnh. Hãy cho phép ứng dụng thêm ảnh trong Cài đặt."
    static let copyTranslation = "Sao chép bản dịch"
    static let copyOriginal = "Sao chép bản gốc"
    static let copyAll = "Sao chép tất cả bản dịch"
    static let original = "Bản gốc"
    static let translation = "Bản dịch"
    static let moreActions = "Thao tác khác"
    static let resultHint = "Chạm vào một khối để xem bản gốc"
    static let blockDetailTitle = "Chi tiết"

    // Cài đặt hiển thị
    static let settingsTitle = "Cài đặt hiển thị bản dịch"
    static let setPreview = "Xem trước"
    static let setBackground = "Nền chữ dịch"
    static let setTransparent = "Nền trong suốt"
    static let setAutoBg = "Lấy màu nền theo ảnh gốc"
    static let setBgColor = "Màu nền"
    static let setBorder = "Hiện khung viền quanh bản dịch"
    static let setText = "Chữ dịch"
    static let setAutoTextColor = "Tự chọn màu chữ theo nền"
    static let setTextColor = "Màu chữ"
    static let setAutoSize = "Tự động chỉnh cỡ chữ vừa khung"
    static let setFont = "Font chữ"
    static let setBold = "Chữ đậm"
    static let setOutline = "Viền chữ (dễ đọc khi nền trong suốt)"
    static let setReset = "Khôi phục mặc định"

    static func setBgOpacity(_ percent: Int) -> String { "Độ đậm của nền: \(percent)%" }
    static func setTextSize(_ size: Int) -> String { "Cỡ chữ: \(size) pt" }
    static func colorDesc(_ hex: String) -> String { "Màu \(hex)" }
    static let previewOriginal1 = "Hello! How are you today?"
    static let previewTranslated1 = "Xin chào! Hôm nay bạn thế nào?"
    static let previewOriginal2 = "The translation is drawn right over the original text."
    static let previewTranslated2 = "Bản dịch được vẽ đè lên đúng vị trí của chữ gốc."

    // Hướng dẫn
    static let guideTitle = "Hướng dẫn"
    static let guideQuickTitle = "Dịch nhanh một màn hình"
    static let guideQuickSteps = [
        "Mở màn hình cần dịch rồi chụp màn hình (bấm cùng lúc nút nguồn và nút tăng âm lượng; máy có nút Home: nút nguồn và nút Home).",
        "Mở Dịch Màn Hình, bấm \"Dịch ảnh chụp màn hình mới nhất\". Lần đầu, hãy cho phép ứng dụng xem Thư viện ảnh (nên chọn cho phép toàn bộ ảnh để luôn thấy ảnh mới nhất).",
        "Bản dịch được vẽ đè lên đúng vị trí chữ gốc. Chụm hai ngón tay để phóng to, chạm vào một khối để xem bản gốc và sao chép, bấm \"Gốc\" để so với ảnh ban đầu.",
    ]
    static let guideNoPermissionTitle = "Không muốn cấp quyền xem ảnh?"
    static let guideNoPermissionSteps = [
        "Sau khi chụp, chạm vào ảnh thu nhỏ ở góc màn hình, bấm nút chia sẻ rồi chọn \"Sao chép\"; mở ứng dụng và bấm \"Dán ảnh\".",
        "Hoặc bấm \"Chọn ảnh\" để tự chọn một ảnh bất kỳ: cách này không cần cấp quyền.",
    ]
    static let guideTipsTitle = "Mẹo"
    static let guideTips = [
        "Nếu chữ bị đọc sai (tiếng Nga, tiếng Nhật, tiếng Hàn...), hãy chọn đúng ngôn ngữ nguồn thay vì \"Tự nhận diện\".",
        "Đoạn đã ở ngôn ngữ đích được giữ nguyên, chỉ những đoạn tiếng nước ngoài mới được dịch.",
        "Vào \"Cài đặt hiển thị bản dịch\" để đổi nền, màu, cỡ và font của chữ dịch.",
        "Bấm nút ba chấm ở màn hình kết quả để sao chép toàn bộ bản dịch, chia sẻ hoặc lưu ảnh đã dịch.",
    ]
    static let guidePrivacyTitle = "Quyền riêng tư"
    static let guidePrivacy =
        "Ảnh không rời khỏi máy: chữ được nhận dạng ngay trên thiết bị. Chỉ phần chữ cần dịch được gửi tới Google Dịch qua mạng."
    static let guideWhyTitle = "Vì sao không có nút nổi như bản Android?"
    static let guideWhy =
        "iOS không cho phép ứng dụng vẽ đè lên ứng dụng khác hay tự chụp màn hình của ứng dụng khác, nên bản iOS dịch theo ảnh chụp màn hình."
}
