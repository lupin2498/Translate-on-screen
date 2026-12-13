import Foundation
import XCTest
@testable import DichManHinh

/// Dòng chữ với toạ độ nguyên (trái, trên, phải, dưới) như dữ liệu kiểm thử gốc.
func line(_ text: String, _ left: Int, _ top: Int, _ right: Int, _ bottom: Int) -> TextLine {
    TextLine(text, CGFloat(left), CGFloat(top), CGFloat(right), CGFloat(bottom))
}

/// Bộ nhận diện ngôn ngữ giả cho kiểm thử phần lõi: theo hệ chữ và dấu tiếng Việt.
struct ScriptDetector: LanguageDetecting {
    func detect(_ text: String) -> String {
        if let s = LangRouting.scriptLanguage(text) { return s }
        if text.contains(where: { $0.isCyrillic }) { return "ru" }
        let vietnamese = Set("ăâđêôơưàảãáạằẳẵắặầẩẫấậèẻẽéẹềểễếệìỉĩíịòỏõóọồổỗốộờởỡớợùủũúụừửữứựỳỷỹýỵ")
        if text.lowercased().contains(where: { vietnamese.contains($0) }) { return "vi" }
        if text.filter({ $0.isAlpha }).count < 4 { return LangRouting.undetermined }
        return "en"
    }
}

/// Bộ dịch giả: ghi lại yêu cầu, trả "VI(<gốc>)" hoặc theo `reply`.
final class RecordingTranslator: Translator {
    private(set) var texts: [String] = []
    private(set) var sources: [String] = []
    private(set) var target: String?
    private(set) var calls = 0
    var reply: ((String) -> String?)?
    var error: Error?

    func translateGrouped(_ texts: [String], sources: [String], target: String) async throws -> [String?] {
        calls += 1
        self.texts = texts
        self.sources = sources
        self.target = target
        if let error = error { throw error }
        return texts.map { t in
            if let reply = reply { return reply(t) }
            return "VI(\(t))"
        }
    }
}
