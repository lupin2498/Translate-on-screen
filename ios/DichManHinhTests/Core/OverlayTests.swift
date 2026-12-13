import XCTest
@testable import DichManHinh

final class OverlayLayoutTests: XCTestCase {
    /// Đo giả: mỗi ký tự rộng 0,55 cỡ chữ, dòng cao 1,2 cỡ chữ.
    private let measure: OverlayLayout.Measure = { text, size, width in
        let perLine = max(1, Int(width / (size * 0.55)))
        let lines = max(1, Int((Double(text.count) / Double(perLine)).rounded(.up)))
        return CGFloat(lines) * size * 1.2
    }

    private let bounds = CGSize(width: 1080, height: 1920)
    private var metrics: OverlayMetrics { OverlayMetrics(imageSize: bounds) }

    private func lay(_ rect: CGRect, _ text: String, lines: Int = 1, style: OverlayStyle = OverlayStyle()) -> LaidBlock {
        OverlayLayout.layout(rects: [rect], texts: [text], lineCounts: [lines], bounds: bounds,
                             style: style, metrics: metrics, measure: measure)[0]
    }

    func testMetricsScaleWithImage() {
        XCTAssertEqual(1080.0 / 390.0, metrics.unit, accuracy: 0.001)
        XCTAssertEqual(8 * metrics.unit, metrics.minText, accuracy: 0.001)
        XCTAssertEqual(1, OverlayMetrics(imageSize: CGSize(width: 390, height: 844)).unit, accuracy: 0.001)
        XCTAssertEqual(0.5, OverlayMetrics(unit: 0.1).unit, accuracy: 0.001)
    }

    func testShortTextKeepsOriginalBoxAndCoversIt() {
        let src = CGRect(x: 200, y: 400, width: 400, height: 60)
        let b = lay(src, "Không phải")
        XCTAssertTrue(b.rect.contains(src), "khung bản dịch phải che hết chữ gốc: \(b.rect)")
        XCTAssertTrue(b.rect.width < src.width + 40 && b.rect.height < src.height + 20)
        XCTAssertTrue(b.textHeight <= b.rect.height - 2 * b.padding + 0.01)
        // Cỡ chữ gần bằng chiều cao dòng gốc
        XCTAssertEqual((b.rect.height - 2 * b.padding) / 1.2, b.fontSize, accuracy: 0.01)
    }

    func testLongTextShrinksToFit() {
        let src = CGRect(x: 100, y: 300, width: 600, height: 120)
        let text = String(repeating: "bản dịch dài hơn bản gốc ", count: 6)
        let b = lay(src, text, lines: 2)
        let single = lay(src, "ngắn", lines: 2)
        XCTAssertTrue(b.fontSize < single.fontSize, "chữ dài phải co nhỏ hơn")
        XCTAssertTrue(b.fontSize >= metrics.minText)
        XCTAssertTrue(b.textHeight <= b.rect.height - 2 * b.padding + 0.01)
        XCTAssertEqual(single.rect, b.rect, "vẫn vừa khung gốc sau khi co chữ")
    }

    func testVeryLongTextGrowsDownAtMinimumSize() {
        let src = CGRect(x: 100, y: 300, width: 300, height: 40)
        let b = lay(src, String(repeating: "rất dài ", count: 60))
        XCTAssertEqual(metrics.minText, b.fontSize, accuracy: 0.001)
        XCTAssertTrue(b.rect.height > src.height * 2)
        XCTAssertEqual(b.textHeight + 2 * b.padding, b.rect.height, accuracy: 0.01)
        XCTAssertTrue(b.rect.minY <= src.minY)
    }

    func testBlockNearBottomIsPushedUpInsideImage() {
        let src = CGRect(x: 100, y: 1860, width: 300, height: 40)
        let b = lay(src, String(repeating: "rất dài ", count: 60))
        XCTAssertTrue(b.rect.maxY <= bounds.height + 0.01, "\(b.rect)")
        XCTAssertTrue(b.rect.minY >= 0)
    }

    func testFixedSizeUsesStyleSize() {
        var style = OverlayStyle()
        style.autoSize = false
        style.textSize = 20
        let b = lay(CGRect(x: 100, y: 300, width: 500, height: 50), "Xin chào", style: style)
        XCTAssertEqual(20 * metrics.unit, b.fontSize, accuracy: 0.001)
    }

    func testNarrowBoxGetsMinimumWidthInsideImage() {
        let left = lay(CGRect(x: 0, y: 100, width: 20, height: 40), "Có")
        XCTAssertTrue(left.rect.minX >= 0)
        XCTAssertTrue(left.rect.width >= metrics.minWidth)
        let right = lay(CGRect(x: 1060, y: 100, width: 20, height: 40), "Có")
        XCTAssertTrue(right.rect.maxX <= bounds.width + 0.01, "\(right.rect)")
        XCTAssertTrue(right.rect.width >= metrics.minWidth)
    }

    func testAutoSizeIsCappedForHugeBoxes() {
        let b = lay(CGRect(x: 0, y: 0, width: 1000, height: 600), "To")
        XCTAssertEqual(metrics.maxAuto, b.fontSize, accuracy: 0.001)
    }

    func testStackedBlocksMeetInsteadOfOverlapping() {
        // Thân bài và đoạn kêu gọi của ảnh mẫu tiếng Nga: khung dòng của bộ nhận dạng chồng nhau 12 px
        let above = CGRect(x: 103, y: 273, width: 921, height: 669)
        let below = CGRect(x: 100, y: 930, width: 882, height: 153)
        let size = CGSize(width: 1080, height: 1092)
        let laid = OverlayLayout.layout(
            rects: [above, below], texts: ["Đoạn trên", "Đoạn dưới"], lineCounts: [15, 3], bounds: size,
            style: OverlayStyle(), metrics: OverlayMetrics(imageSize: size), measure: measure)
        XCTAssertEqual(936, laid[0].rect.maxY, accuracy: 0.01)
        XCTAssertEqual(936, laid[1].rect.minY, accuracy: 0.01)
        // Hai mép còn lại vẫn nới ra như thường
        XCTAssertEqual(273 - 669.0 / 15 * 0.12, laid[0].rect.minY, accuracy: 0.01)
        XCTAssertEqual(1083 + 153.0 / 3 * 0.12, laid[1].rect.maxY, accuracy: 0.01)
        // Thứ tự khối trong danh sách không ảnh hưởng
        let swapped = OverlayLayout.layout(
            rects: [below, above], texts: ["Đoạn dưới", "Đoạn trên"], lineCounts: [3, 15], bounds: size,
            style: OverlayStyle(), metrics: OverlayMetrics(imageSize: size), measure: measure)
        XCTAssertEqual(laid[0].rect, swapped[1].rect)
        XCTAssertEqual(laid[1].rect, swapped[0].rect)
    }

    func testSeparateLeavesUnrelatedBlocksAlone() {
        // Hai khối cạnh nhau (không chung cột)
        let side = [CGRect(x: 0, y: 0, width: 100, height: 60), CGRect(x: 120, y: 50, width: 100, height: 60)]
        var frames = side
        OverlayLayout.separate(&frames, sources: side)
        XCTAssertEqual(side, frames)
        // Khối nằm lọt trong khối khác
        let nested = [CGRect(x: 0, y: 0, width: 300, height: 300), CGRect(x: 50, y: 100, width: 100, height: 50)]
        frames = nested
        OverlayLayout.separate(&frames, sources: nested)
        XCTAssertEqual(nested, frames)
        // Chồng nhau quá nửa: không phải hai đoạn xếp trên dưới
        let heavy = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 0, y: 40, width: 100, height: 100)]
        frames = heavy
        OverlayLayout.separate(&frames, sources: heavy)
        XCTAssertEqual(heavy, frames)
        // Cách xa nhau
        let apart = [CGRect(x: 0, y: 0, width: 100, height: 40), CGRect(x: 0, y: 80, width: 100, height: 40)]
        frames = apart
        OverlayLayout.separate(&frames, sources: apart)
        XCTAssertEqual(apart, frames)
    }
}

final class OverlayStyleTests: XCTestCase {
    func testDefaults() {
        let s = OverlayStyle()
        XCTAssertFalse(s.transparentBg)
        XCTAssertTrue(s.autoBg)
        XCTAssertTrue(s.autoSize)
        XCTAssertEqual(100, s.bgOpacity)
        XCTAssertEqual(.system, s.font)
        XCTAssertEqual(16, OverlayStyle.colors.count)
        XCTAssertEqual(4, OverlayStyle.FontKind.allCases.count)
    }

    func testSaveAndLoadRoundTrip() throws {
        let name = "overlay-style-test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(OverlayStyle(), OverlayStyle.load(from: defaults))
        var s = OverlayStyle()
        s.transparentBg = true
        s.autoBg = false
        s.bgColor = RGB(255, 235, 59)
        s.bgOpacity = 60
        s.autoTextColor = false
        s.textColor = RGB(244, 67, 54)
        s.autoSize = false
        s.textSize = 22
        s.font = .rounded
        s.bold = true
        s.outline = true
        s.border = true
        s.save(to: defaults)
        XCTAssertEqual(s, OverlayStyle.load(from: defaults))
    }

    func testDecodingIsTolerant() throws {
        let json = #"{"transparentBg":true,"bgOpacity":250,"textSize":3,"font":"comic","unknown":1}"#
        let s = try JSONDecoder().decode(OverlayStyle.self, from: Data(json.utf8))
        XCTAssertTrue(s.transparentBg)
        XCTAssertEqual(100, s.bgOpacity)
        XCTAssertEqual(OverlayStyle.minSize, s.textSize)
        XCTAssertEqual(.system, s.font)
        XCTAssertTrue(s.autoBg)
    }

    func testColours() {
        var s = OverlayStyle()
        XCTAssertEqual(RGB(200, 30, 30), s.background(sampled: RGB(200, 30, 30)))
        XCTAssertEqual(RGB.white, s.background(sampled: nil))
        XCTAssertEqual(RGB.white, s.foreground(on: RGB(200, 30, 30)), "nền đỏ sẫm -> chữ trắng")
        XCTAssertEqual(RGB.ink, s.foreground(on: RGB(255, 241, 118)), "nền vàng nhạt -> chữ đen")
        s.autoBg = false
        s.bgColor = RGB(32, 33, 36)
        XCTAssertEqual(RGB(32, 33, 36), s.background(sampled: RGB(200, 30, 30)))
        s.autoTextColor = false
        s.textColor = RGB(255, 152, 0)
        XCTAssertEqual(RGB(255, 152, 0), s.foreground(on: .white))
        XCTAssertEqual(RGB.black, OverlayStyle.outlineColor(for: .white))
        XCTAssertEqual(RGB.white, OverlayStyle.outlineColor(for: .ink))
        XCTAssertEqual("#FF9800", RGB(255, 152, 0).hex)
    }

    func testOutlineIsForcedWithoutBackground() {
        var s = OverlayStyle()
        XCTAssertFalse(s.drawsOutline)
        s.transparentBg = true
        XCTAssertTrue(s.drawsOutline)
        XCTAssertEqual(0, s.backgroundAlpha)
        s.transparentBg = false
        s.bgOpacity = 10
        XCTAssertTrue(s.drawsOutline)
        s.bgOpacity = 80
        XCTAssertFalse(s.drawsOutline)
        s.outline = true
        XCTAssertTrue(s.drawsOutline)
    }
}
