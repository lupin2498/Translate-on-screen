import Foundation

/// Quyết định dịch từng đoạn chữ theo ngôn ngữ của chính đoạn đó.
///
/// Bài học: nếu gộp nhiều đoạn vào một yêu cầu với sl=auto, Google chỉ nhận diện MỘT ngôn ngữ
/// cho cả lô. Màn hình trộn tiếng Việt (giao diện, phụ đề) với tiếng Trung sẽ bị nhận là tiếng
/// Việt và Google trả nguyên văn mọi đoạn, kể cả chữ Hán. Vì vậy phải nhận diện ngôn ngữ từng
/// đoạn, bỏ qua đoạn đã ở ngôn ngữ đích, rồi gửi theo nhóm cùng ngôn ngữ với sl cụ thể.
enum LangRouting {
    static let undetermined = "und"

    enum Action: Equatable {
        case translate(sl: String)
        case skipTarget
        case skipRomanized
        /// Nhãn giao diện là tên riêng/tên tính năng ("Shorts"): giữ nguyên, xem `UiLabels`.
        case skipLabel

        /// Tên ngắn để ghi log/kiểm thử.
        var name: String {
            switch self {
            case .translate(let sl): return "translate:\(sl)"
            case .skipTarget: return "skip-target"
            case .skipRomanized: return "skip-romanized"
            case .skipLabel: return "skip-label"
            }
        }
    }

    /// Nhận diện chắc chắn theo chữ viết khi chữ Hán/kana/hangul chiếm phần đáng kể (≥ 30% chữ cái):
    /// có kana -> ja, hangul -> ko, chữ Hán -> zh. Một ký tự Hán lạc trong chữ rác không tính.
    static func scriptLanguage(_ text: String) -> String? {
        var han = 0
        var kana = 0
        var hangul = 0
        var letters = 0
        for ch in text where ch.isAlpha {
            letters += 1
            if ch.isKana {
                kana += 1
            } else if ch.isHangul {
                hangul += 1
            } else if ch.isHan {
                han += 1
            }
        }
        if letters == 0 { return nil }
        let min = 0.3 * Double(letters)
        if kana > 0 && Double(kana + han) >= min { return "ja" }
        if Double(hangul) >= min { return "ko" }
        if Double(han) >= min { return "zh" }
        return nil
    }

    /// Mã gốc để so sánh ("zh-TW" -> "zh", "he" -> "iw"...).
    static func base(_ code: String) -> String {
        let b = (code.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? code)
            .lowercased()
        switch b {
        case "he": return "iw"
        case "jv": return "jw"
        case "fil": return "tl"
        case "nb", "nn": return "no"
        default: return b
        }
    }

    /// Mã nhận diện (BCP-47) -> mã Google Dịch; trả về "auto" nếu Google không hỗ trợ.
    static func toGoogle(_ tag: String) -> String {
        let code: String
        switch tag {
        case "zh", "zh-Hans": code = "zh-CN"
        case "zh-Hant": code = "zh-TW"
        default: code = base(tag)
        }
        return Languages.codes.contains(code) ? code : Languages.auto
    }

    static func decide(detected: String, source: String, target: String) -> Action {
        // Phiên âm La-tinh của tiếng Trung/Nhật (pinyin, romaji) đi kèm chữ gốc: không dịch
        if detected == "zh-Latn" || detected == "ja-Latn" { return .skipRomanized }
        let known = detected != undetermined && !detected.hasSuffix("-Latn")
        if known && base(detected) == base(target) { return .skipTarget }
        let auto = source == Languages.auto
        if !known { return .translate(sl: auto ? Languages.auto : source) }
        if !auto && base(detected) == base(source) { return .translate(sl: source) }
        return .translate(sl: toGoogle(detected))
    }
}
