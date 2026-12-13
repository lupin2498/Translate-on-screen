import Foundation
import NaturalLanguage

/// Nhận diện ngôn ngữ của từng đoạn chữ ngay trên máy (NaturalLanguage, không cần mạng),
/// có kiểm tra hệ chữ theo `LanguageRules`.
struct NLLanguageDetector: LanguageDetecting {
    /// Các phỏng đoán (mã BCP-47, xác suất) của bộ nhận diện, xếp giảm dần.
    static func hypotheses(_ text: String, maximum: Int = 4) -> [(lang: String, p: Double)] {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.languageHypotheses(withMaximum: maximum)
            .map { (lang: $0.key.rawValue, p: $0.value) }
            .sorted { $0.p > $1.p }
    }

    func detect(_ text: String) -> String {
        if let script = LangRouting.scriptLanguage(text) { return script }
        return LanguageRules.choose(text: text, hypotheses: Self.hypotheses(text))
    }

    /// Mức độ đoạn chữ "giống một ngôn ngữ thật" (0...1): chữ OCR đọc sai cho điểm thấp.
    static func score(_ text: String) -> Double {
        hypotheses(text, maximum: 1).first?.p ?? 0
    }
}
