import Foundation

/// Chọn ngôn ngữ của một đoạn chữ từ các phỏng đoán của bộ nhận diện (mã BCP-47 + xác suất),
/// có kiểm tra lại bằng hệ chữ. Tách khỏi NaturalLanguage để kiểm thử được.
enum LanguageRules {
    /// Ngưỡng tin cậy (giống bản Android).
    static let threshold = 0.5

    private static let cyrillicLanguages: Set<String> = ["ru", "uk", "bg", "kk", "be", "sr", "mk", "mn", "ky", "tg"]
    private static let kazakhLetters: Set<Character> = Set("әғқңөұүһӘҒҚҢӨҰҮҺ")
    private static let ukrainianLetters: Set<Character> = Set("іїєґІЇЄҐ")
    /// Chữ cái chỉ tiếng Việt dùng (đ, ơ, ư, ă và các chữ mang dấu thanh thuộc khối Latin Extended Additional).
    private static func isVietnameseOnly(_ c: Character) -> Bool {
        let code = c.code
        if (0x1EA0...0x1EF9).contains(code) { return true }
        return "đĐơƠưƯăĂ".contains(c)
    }

    static func choose(text: String, hypotheses: [(lang: String, p: Double)]) -> String {
        if let script = LangRouting.scriptLanguage(text) { return script }
        let sorted = hypotheses.sorted { $0.p > $1.p }
        guard let top = sorted.first else { return LangRouting.undetermined }
        let letters = text.filter { $0.isAlpha }
        if letters.count < 2 { return LangRouting.undetermined }

        // Chữ Kirin: hệ chữ đã rõ, chỉ còn chọn giữa các ngôn ngữ dùng chữ Kirin. Bộ nhận diện hay
        // nhầm câu tiếng Nga ngắn có tên riêng thành tiếng Kazakh, nên đối chiếu thêm chữ cái đặc trưng.
        let cyr = letters.filter { $0.isCyrillic }.count
        if Double(cyr) >= 0.6 * Double(letters.count) {
            let candidates = sorted.filter { cyrillicLanguages.contains(LangRouting.base($0.lang)) }
            guard let best = candidates.first else { return LangRouting.undetermined }
            var lang = LangRouting.base(best.lang)
            let hasKazakh = letters.contains { kazakhLetters.contains($0) }
            let hasUkrainian = letters.contains { ukrainianLetters.contains($0) }
            if lang == "kk" && !hasKazakh { lang = hasUkrainian ? "uk" : "ru" }
            if lang == "uk" && !hasUkrainian { lang = "ru" }
            if best.p < threshold && lang == LangRouting.base(best.lang) && lang != "ru" {
                // Không chắc và không có chữ cái đặc trưng nào xác nhận: coi là tiếng Nga nếu có trong phỏng đoán
                if candidates.contains(where: { LangRouting.base($0.lang) == "ru" }) && !hasKazakh && !hasUkrainian {
                    lang = "ru"
                }
            }
            return lang
        }

        if top.p >= threshold { return top.lang }
        // Cụm ngắn có chữ cái chỉ tiếng Việt dùng ("xia xỉa"): tin là tiếng Việt dù xác suất thấp
        if letters.contains(where: isVietnameseOnly),
           let vi = sorted.first(where: { $0.lang == "vi" }), vi.p >= 0.1 {
            return "vi"
        }
        return LangRouting.undetermined
    }
}
