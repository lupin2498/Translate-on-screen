import XCTest
@testable import DichManHinh

/// Màu nền của vùng chữ, khung sát nét chữ và các quy tắc ghép dòng dựa trên điểm ảnh.
final class RegionStyleTests: XCTestCase {
    private let red = RGB(252, 21, 49)
    private let yellow = RGB(252, 240, 5)

    private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    private func assertRect(_ expected: CGRect, _ actual: CGRect?, file: StaticString = #filePath, line: UInt = #line) {
        guard let a = actual else {
            XCTFail("không có khung, chờ \(expected)", file: file, line: line)
            return
        }
        XCTAssertEqual(expected.minX, a.minX, accuracy: 1.01, "trái \(a)", file: file, line: line)
        XCTAssertEqual(expected.minY, a.minY, accuracy: 1.01, "trên \(a)", file: file, line: line)
        XCTAssertEqual(expected.maxX, a.maxX, accuracy: 1.01, "phải \(a)", file: file, line: line)
        XCTAssertEqual(expected.maxY, a.maxY, accuracy: 1.01, "dưới \(a)", file: file, line: line)
    }

    // MARK: - Màu nền

    func testBackgroundOfOrdinaryTextIsTheMajorityInsideTheBox() throws {
        var canvas = PixelCanvas(500, 240, background: yellow)
        canvas.text(100, 100, 300, 40)
        let style = try XCTUnwrap(canvas.buffer.regionStyle(of: rect(100, 100, 300, 40)))
        XCTAssertTrue(style.flat)
        XCTAssertLessThanOrEqual(RegionStyle.distance(style.background, yellow), 4, "\(style.background)")
    }

    func testBoldOutlinedTextTakesTheColourAroundTheBox() throws {
        // Tiêu đề chữ trắng viền đen trên băng đỏ: nét chữ chiếm phần lớn khung, không màu nào quá nửa
        var canvas = PixelCanvas(500, 260, background: red)
        var x = 100
        while x < 400 {
            canvas.fill(x, 100, 12, 60, .white)
            canvas.fill(x + 12, 100, 9, 60, .black)
            x += 30
        }
        let style = try XCTUnwrap(canvas.buffer.regionStyle(of: rect(100, 100, 300, 60)))
        XCTAssertTrue(style.flat)
        XCTAssertLessThanOrEqual(RegionStyle.distance(style.background, red), 4, "\(style.background)")
        // Chỉ nhìn bên trong khung thì màu đông nhất là màu nét chữ
        XCTAssertEqual(RGB.white, canvas.buffer.dominantColor(in: rect(100, 100, 300, 60)))
    }

    func testPhotoLikeAreaIsNotFlat() throws {
        var canvas = PixelCanvas(400, 200)
        let colours = [RGB(200, 30, 30), RGB(30, 160, 60), RGB(40, 60, 200), RGB(240, 240, 240)]
        for stripe in 0..<40 {
            canvas.fill(stripe * 10, 0, 10, 200, colours[stripe % 4])
        }
        let style = try XCTUnwrap(canvas.buffer.regionStyle(of: rect(100, 60, 200, 60)))
        XCTAssertFalse(style.flat)
        XCTAssertNil(canvas.buffer.regionStyle(of: rect(100, 60, 0, 0)))
        XCTAssertNil(canvas.buffer.regionStyle(of: rect(900, 900, 50, 50)))
    }

    func testBackgroundsDifferOnlyBetweenFlatAreasOfDifferentColour() {
        var canvas = PixelCanvas(600, 400, background: yellow)
        canvas.fill(0, 0, 600, 150, red)
        let colours = [RGB(200, 30, 30), RGB(30, 160, 60), RGB(40, 60, 200), RGB(240, 240, 240)]
        for stripe in 0..<60 {
            canvas.fill(stripe * 10, 300, 10, 100, colours[stripe % 4])
        }
        let onRed = rect(100, 50, 300, 40)
        let onYellow = rect(100, 200, 300, 40)
        let alsoYellow = rect(100, 245, 300, 40)
        let onPhoto = rect(100, 330, 300, 40)
        canvas.text(100, 50, 300, 40, .white)
        canvas.text(100, 200, 300, 40)
        canvas.text(100, 245, 300, 40)
        let probe = StyleProbe(canvas.buffer)
        XCTAssertTrue(probe.backgroundsDiffer(onRed, onYellow))
        XCTAssertTrue(probe.backgroundsDiffer(onYellow, onRed))
        XCTAssertFalse(probe.backgroundsDiffer(onYellow, alsoYellow))
        XCTAssertFalse(probe.backgroundsDiffer(onYellow, onPhoto), "nền ảnh chụp thì không kết luận")
        XCTAssertFalse(probe.backgroundsDiffer(onRed, rect(2000, 2000, 10, 10)), "ngoài ảnh thì không kết luận")
    }

    // MARK: - Khung sát nét chữ

    /// Hai "chữ Hán" 60 px tại x = 200 và 275; số thứ tự bên trái, ô chữ khác bên phải.
    private func tableRow() -> PixelCanvas {
        var canvas = PixelCanvas(600, 260)
        canvas.fill(120, 110, 30, 40)
        canvas.glyph(200, 100, 60)
        canvas.glyph(275, 100, 60)
        canvas.fill(350, 105, 70, 50)
        return canvas
    }

    func testInkBoundsSnapToTheGlyphsOfTheSegment() {
        let px = tableRow().buffer
        let glyphs = rect(200, 100, 135, 60)
        // Khung ước lượng rộng hơn chữ
        assertRect(glyphs, px.inkBounds(around: rect(185, 95, 160, 70), background: PixelCanvas.paper, glyphs: 2))
        // Khung ước lượng cắt vào chữ đầu: nới ra cho đủ chữ
        assertRect(glyphs, px.inkBounds(around: rect(215, 95, 125, 70), background: PixelCanvas.paper, glyphs: 2))
        // Khung ước lượng lấn sang ô bên phải: không lấy nét của ô đó
        assertRect(glyphs, px.inkBounds(around: rect(195, 95, 165, 70), background: PixelCanvas.paper, glyphs: 2))
        // Qua StyleProbe (tự lấy màu nền)
        assertRect(glyphs, StyleProbe(px).inkBounds(rect(185, 95, 160, 70), glyphs: 2))
    }

    func testInkBoundsIgnoreSlantedUnderline() {
        var canvas = tableRow()
        // Gạch chân của hàng: nét mảnh, hơi nghiêng, dài suốt hàng
        for x in 150..<450 {
            canvas.fill(x, 172 + (x - 150) * 6 / 300, 1, 3)
        }
        let px = canvas.buffer
        assertRect(rect(200, 100, 135, 60), px.inkBounds(around: rect(190, 95, 155, 90), background: PixelCanvas.paper, glyphs: 2))
    }

    func testInkBoundsGiveUpWhenInkRunsPastTheSearchArea() {
        var canvas = PixelCanvas(600, 260)
        canvas.fill(230, 100, 200, 60)
        let px = canvas.buffer
        XCTAssertNil(px.inkBounds(around: rect(200, 95, 100, 70), background: PixelCanvas.paper, glyphs: 1))
        // Không có nét nào
        XCTAssertNil(PixelCanvas(600, 260).buffer.inkBounds(around: rect(200, 95, 100, 70), background: PixelCanvas.paper, glyphs: 1))
        // Khung quá nhỏ
        XCTAssertNil(px.inkBounds(around: rect(200, 95, 2, 2), background: PixelCanvas.paper, glyphs: 1))
    }

    func testInkBoundsNeedAFlatBackground() {
        var canvas = PixelCanvas(400, 200)
        let colours = [RGB(200, 30, 30), RGB(30, 160, 60), RGB(40, 60, 200), RGB(240, 240, 240)]
        for stripe in 0..<40 {
            canvas.fill(stripe * 10, 0, 10, 200, colours[stripe % 4])
        }
        XCTAssertNil(StyleProbe(canvas.buffer).inkBounds(rect(100, 60, 200, 60), glyphs: 2))
    }

    // MARK: - Hình chen giữa dòng

    func testInkBetweenTwoPiecesOfALine() {
        var canvas = PixelCanvas(700, 240, background: yellow)
        let left = rect(100, 100, 100, 40)
        let right = rect(300, 100, 200, 40)
        canvas.text(100, 100, 100, 40)
        canvas.text(300, 100, 200, 40)
        XCTAssertFalse(StyleProbe(canvas.buffer).hasInk(between: left, and: right))
        // Một hình trái tim đỏ nằm giữa hai mảnh
        canvas.fill(235, 103, 30, 34, RGB(230, 30, 40))
        XCTAssertTrue(StyleProbe(canvas.buffer).hasInk(between: left, and: right))
        // Hai mảnh dính nhau: không có khoảng trống để xét
        XCTAssertFalse(StyleProbe(canvas.buffer).hasInk(between: left, and: rect(201, 100, 200, 40)))
    }

    // MARK: - Quy tắc theo kiểu chữ

    func testCapsHeadlineBreak() {
        XCTAssertTrue(LineStyleRules.capsBreak("ЖИЗНЬ ИЗМЕНИЛАСЬ НА 57 ЛЕТ", "Николай Губенко готовился жениться на"))
        XCTAssertTrue(LineStyleRules.capsBreak("BREAKING NEWS TODAY", "The president said that"))
        // Hai dòng cùng IN HOA: vẫn là một tiêu đề
        XCTAssertFalse(LineStyleRules.capsBreak("ОНА ПОЗВОНИЛА СОПЕРНИЦЕ", "ПРЯМО ПЕРЕД СВАДЬБОЙ - И"))
        // Dòng trên không IN HOA
        XCTAssertFalse(LineStyleRules.capsBreak("министром культуры СССР.", "Николай Губенко готовился"))
        // Dòng dưới viết tiếp bằng chữ thường
        XCTAssertFalse(LineStyleRules.capsBreak("BREAKING NEWS TODAY", "the president said that"))
        // Một từ viết tắt đứng riêng không phải tiêu đề
        XCTAssertFalse(LineStyleRules.capsBreak("NASA", "The agency said"))
    }

    func testContinuationAcrossAGap() {
        XCTAssertTrue(LineStyleRules.continues("ПОСТАВЬТЕ ЛАЙК,", "если ВЫ считаете, что"))
        XCTAssertTrue(LineStyleRules.continues("Tap the heart", "if you agree"))
        XCTAssertFalse(LineStyleRules.continues("Конец предложения.", "если"))
        XCTAssertFalse(LineStyleRules.continues("Tên hàng", "Số lượng"))
        XCTAssertFalse(LineStyleRules.continues("Giá", "120"))
        XCTAssertFalse(LineStyleRules.continues("Giá", ""))
    }
}
