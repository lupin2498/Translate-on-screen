import Foundation

/// Một dòng chữ OCR (toạ độ pixel trên ảnh, gốc ở góc trên-trái).
struct TextLine: Equatable {
    var text: String
    var rect: CGRect

    init(_ text: String, _ rect: CGRect) {
        self.text = text
        self.rect = rect
    }

    init(_ text: String, _ left: CGFloat, _ top: CGFloat, _ right: CGFloat, _ bottom: CGFloat) {
        self.init(text, CGRect(x: left, y: top, width: right - left, height: bottom - top))
    }

    var left: CGFloat { rect.minX }
    var top: CGFloat { rect.minY }
    var right: CGFloat { rect.maxX }
    var bottom: CGFloat { rect.maxY }
    var width: CGFloat { rect.width }
    var height: CGFloat { rect.height }
}

/// Một đoạn văn: các dòng liền nhau được ghép lại để dịch trọn câu.
struct Paragraph: Equatable {
    var text: String
    var rect: CGRect
    var lines: Int

    var left: CGFloat { rect.minX }
    var top: CGFloat { rect.minY }
    var right: CGFloat { rect.maxX }
    var bottom: CGFloat { rect.maxY }
}
