import XCTest
@testable import DichManHinh

/// Ảnh thử vẽ bằng các "nét" chữ nhật: đủ để kiểm tra việc tìm dải phiên âm theo mật độ mực.
final class RubyFinderTests: XCTestCase {
    private struct Canvas {
        let width: Int
        let height: Int
        var data: [UInt8]

        init(_ width: Int, _ height: Int, background: UInt8 = 250) {
            self.width = width
            self.height = height
            data = [UInt8](repeating: background, count: width * height * 4)
        }

        mutating func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ v: UInt8 = 20) {
            for yy in max(0, y)..<min(height, y + h) {
                for xx in max(0, x)..<min(width, x + w) {
                    let o = (yy * width + xx) * 4
                    data[o] = v
                    data[o + 1] = v
                    data[o + 2] = v
                }
            }
        }

        /// Một "chữ Hán" giả: khung vuông nét dày có gạch ngang, gạch dọc ở giữa.
        mutating func glyph(_ x: Int, _ y: Int, _ size: Int, stroke: Int) {
            fill(x, y, size, stroke)
            fill(x, y + size - stroke, size, stroke)
            fill(x, y, stroke, size)
            fill(x + size - stroke, y, stroke, size)
            fill(x, y + size / 2 - stroke / 2, size, stroke)
            fill(x + size / 2 - stroke / 2, y, stroke, size)
        }

        /// "Phiên âm" giả: vài chữ cái nhỏ nét mảnh.
        mutating func smallText(_ x: Int, _ y: Int, letters: Int, size: Int, stroke: Int) {
            for k in 0..<letters {
                let lx = x + k * (size - 2)
                fill(lx, y, stroke, size)
                fill(lx, y, size - 6, stroke)
                fill(lx, y + size - stroke, size - 6, stroke)
            }
        }

        var buffer: PixelBuffer { PixelBuffer(width: width, height: height, bytesPerRow: width * 4, data: data) }
    }

    func testRubyAboveGlyphsIsFound() {
        var c = Canvas(400, 200)
        // Hai chữ lớn (60 px) ở y 90...149, phiên âm (22 px) ở y 62...83
        c.glyph(100, 90, 60, stroke: 8)
        c.glyph(190, 90, 60, stroke: 8)
        c.smallText(108, 62, letters: 3, size: 22, stroke: 3)
        c.smallText(198, 62, letters: 2, size: 22, stroke: 3)
        // Khung dòng như bộ nhận dạng trả về: gồm cả phiên âm
        let found = RubyFinder.find(in: c.buffer, line: CGRect(x: 96, y: 58, width: 158, height: 95))
        XCTAssertEqual(1, found.count)
        guard let f = found.first else { return }
        XCTAssertEqual(90, f.mainTop)
        XCTAssertEqual(149, f.mainBottom)
        XCTAssertLessThanOrEqual(f.ruby.minY, 62)
        XCTAssertEqual(90, f.ruby.maxY, accuracy: 0.5, "xoá tới sát mép trên chữ chính, không lấn vào chữ")
        XCTAssertLessThanOrEqual(f.ruby.minX, 108)
        XCTAssertGreaterThanOrEqual(f.ruby.maxX, 198 + 2 * 20)
        // Khung dòng chỉ ôm chữ lớn: vẫn tìm ra phiên âm phía trên
        let tight = RubyFinder.find(in: c.buffer, line: CGRect(x: 98, y: 88, width: 154, height: 64))
        XCTAssertEqual(1, tight.count)
        XCTAssertEqual(90, tight.first?.mainTop)
    }

    func testDescenderTouchingGlyphIsSplitAtValley() {
        var c = Canvas(400, 200)
        c.glyph(100, 90, 60, stroke: 8)
        c.glyph(190, 90, 60, stroke: 8)
        c.smallText(108, 60, letters: 3, size: 22, stroke: 3)
        c.smallText(198, 60, letters: 3, size: 22, stroke: 3)
        // nét thấp của "y", "g" chạm xuống mép trên chữ lớn
        c.fill(120, 82, 3, 9)
        c.fill(215, 82, 3, 9)
        let found = RubyFinder.find(in: c.buffer, line: CGRect(x: 96, y: 56, width: 158, height: 97))
        XCTAssertEqual(1, found.count)
        guard let f = found.first else { return }
        XCTAssertGreaterThanOrEqual(f.mainTop, 86)
        XCTAssertLessThanOrEqual(f.mainTop, 91)
        XCTAssertEqual(149, f.mainBottom)
    }

    func testPlainLinesHaveNoRuby() {
        var c = Canvas(500, 300)
        // Ba dòng chữ cùng cỡ, giãn dòng hẹp
        for row in 0..<3 {
            for k in 0..<5 { c.glyph(40 + k * 70, 40 + row * 78, 60, stroke: 8) }
        }
        for row in 0..<3 {
            let line = CGRect(x: 36, y: 36 + row * 78, width: 5 * 70, height: 68)
            XCTAssertTrue(RubyFinder.find(in: c.buffer, line: line).isEmpty, "dòng \(row)")
        }
    }

    func testUpperPartOfGlyphIsNotRuby() {
        var c = Canvas(300, 200)
        // Chữ kiểu "吕": ô nhỏ phía trên, ô lớn phía dưới, cùng độ dày nét
        c.fill(120, 60, 34, 8)
        c.fill(120, 82, 34, 8)
        c.fill(120, 60, 8, 30)
        c.fill(146, 60, 8, 30)
        c.fill(110, 96, 54, 8)
        c.fill(110, 142, 54, 8)
        c.fill(110, 96, 8, 54)
        c.fill(156, 96, 8, 54)
        XCTAssertTrue(RubyFinder.find(in: c.buffer, line: CGRect(x: 106, y: 56, width: 62, height: 98)).isEmpty)
    }

    func testFilledBufferNoLongerHasRuby() {
        var c = Canvas(400, 200)
        c.glyph(100, 90, 60, stroke: 8)
        c.glyph(190, 90, 60, stroke: 8)
        c.smallText(108, 62, letters: 3, size: 22, stroke: 3)
        c.smallText(198, 62, letters: 2, size: 22, stroke: 3)
        var px = c.buffer
        let line = CGRect(x: 96, y: 58, width: 158, height: 95)
        let found = RubyFinder.find(in: px, line: line)
        XCTAssertEqual(1, found.count)
        for f in found { px.fill(f.ruby, with: f.background) }
        XCTAssertTrue(RubyFinder.find(in: px, line: line).isEmpty)
        // Chữ chính còn nguyên
        XCTAssertEqual(RGB(20, 20, 20), px.dominantColor(in: CGRect(x: 100, y: 90, width: 60, height: 8)))
    }
}
