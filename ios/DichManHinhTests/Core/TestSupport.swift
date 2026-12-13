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

/// Ảnh thử cho các phép phân tích điểm ảnh: nền một màu, tô thêm các hình chữ nhật màu.
struct PixelCanvas {
    let width: Int
    let height: Int
    private(set) var data: [UInt8]

    static let paper = RGB(250, 250, 250)
    static let ink = RGB(20, 20, 20)

    init(_ width: Int, _ height: Int, background: RGB = PixelCanvas.paper) {
        self.width = width
        self.height = height
        data = [UInt8](repeating: 255, count: width * height * 4)
        fill(0, 0, width, height, background)
    }

    mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: RGB = PixelCanvas.ink) {
        if w <= 0 || h <= 0 { return }
        for yy in max(0, y)..<min(height, y + h) {
            for xx in max(0, x)..<min(width, x + w) {
                let o = (yy * width + xx) * 4
                data[o] = UInt8(color.r)
                data[o + 1] = UInt8(color.g)
                data[o + 2] = UInt8(color.b)
            }
        }
    }

    /// Một "chữ Hán" giả: khung vuông nét dày có gạch ngang, gạch dọc ở giữa (một mảng nét liền).
    mutating func glyph(_ x: Int, _ y: Int, _ size: Int, stroke: Int = 6, _ color: RGB = PixelCanvas.ink) {
        fill(x, y, size, stroke, color)
        fill(x, y + size - stroke, size, stroke, color)
        fill(x, y, stroke, size, color)
        fill(x + size - stroke, y, stroke, size, color)
        fill(x, y + size / 2 - stroke / 2, size, stroke, color)
        fill(x + size / 2 - stroke / 2, y, stroke, size, color)
    }

    /// Một dòng "chữ" giả trong khung cho trước: các nét dọc mảnh cách đều (nét chiếm khoảng 20%).
    mutating func text(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: RGB = PixelCanvas.ink) {
        var xx = x
        while xx + 4 <= x + w {
            fill(xx, y + 2, 4, h - 4, color)
            xx += 20
        }
    }

    var buffer: PixelBuffer { PixelBuffer(width: width, height: height, bytesPerRow: width * 4, data: data) }
}
