import XCTest
@testable import DichManHinh

/// Từ kết quả các lượt nhận dạng tới khối chữ: số thứ tự, phiên âm, tiêu đề/thân bài, ô bảng.
final class OcrAssemblerTests: XCTestCase {
    private let red = RGB(252, 21, 49)
    private let yellow = RGB(252, 240, 5)

    private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    /// Dòng có khung từng từ cho trước.
    private func ocrLine(_ text: String, _ r: CGRect, _ tokens: [(String, CGFloat, CGFloat)] = []) -> OcrLine {
        OcrLine(text: text, rect: r, confidence: 1,
                tokens: tokens.map { OcrToken(text: $0.0, rect: CGRect(x: $0.1, y: r.minY, width: $0.2 - $0.1, height: r.height)) })
    }

    // MARK: - Số thứ tự

    func testListMarkers() {
        for marker in ["1。", "12.", "3、", "(4)", "（5）", "6)", "10°", "①", "⑴", "a)", "B.", "•", "◎°", "-", "°", "*"] {
            XCTAssertTrue(OcrMerger.isListMarker(marker), marker)
        }
        for other in ["2024", "3.5", "10:30", "1", "好", "1。好", "No.", "ab)", "「", "《", "“", "1234.", "。", "", "É.", "5 。"] {
            XCTAssertFalse(OcrMerger.isListMarker(other), other)
        }
    }

    func testTouchingListNumberStaysOutOfTheHanSegment() {
        // Khung từng từ của bộ nhận dạng dính liền nhau: không dựa được vào khoảng trống
        let first = ocrLine("1。好的", rect(25, 189, 347, 67), [("1。", 25, 201), ("好的", 201, 372)])
        let segs = OcrMerger.cjkSegments(of: first)
        XCTAssertEqual(["好的"], segs.map { $0.text })
        XCTAssertEqual(201, segs.first?.left ?? 0, accuracy: 0.5)
        XCTAssertEqual(372, segs.first?.right ?? 0, accuracy: 0.5)
        // Số thứ tự bị đọc nhầm thành ký hiệu
        let sixth = ocrLine("◎°可以", rect(21, 802, 354, 99), [("◎°", 21, 207), ("可以", 207, 375)])
        XCTAssertEqual(["可以"], OcrMerger.cjkSegments(of: sixth).map { $0.text })
        // Số thứ tự và ô bên cạnh cùng dính vào chữ Hán
        let tenth = ocrLine("10。真的Tran to", rect(0, 1290, 649, 67),
                            [("10。", 0, 231), ("真的", 231, 421), ("Tran", 421, 571), ("to", 575, 649)])
        XCTAssertEqual(["真的"], OcrMerger.cjkSegments(of: tenth).map { $0.text })
        // Số thuộc về câu thì giữ nguyên
        let date = ocrLine("2024年5月", rect(40, 100, 300, 48), [("2024", 40, 150), ("年", 150, 200), ("5", 200, 230), ("月", 230, 280)])
        XCTAssertEqual(["2024年5月"], OcrMerger.cjkSegments(of: date).map { $0.text })
        let price = ocrLine("3.5元起", rect(40, 100, 200, 48), [("3.5", 40, 110), ("元起", 110, 200)])
        XCTAssertEqual(["3.5元起"], OcrMerger.cjkSegments(of: price).map { $0.text })
    }

    func testMisreadListNumberDoesNotBecomeABlock() {
        // Hàng 6 của bảng: lượt chính đọc "6。可以" thành "G。苛以", lượt chữ Hán đọc thành "◎°可以"
        let base = [ocrLine("G。苛以", rect(20, 772, 351, 129), [("G。", 20, 197), ("苛以", 197, 371)])]
        let cjk = [ocrLine("◎°可以", rect(21, 802, 354, 99), [("◎°", 21, 207), ("可以", 207, 375)])]
        let assembly = OcrAssembler.assemble(base: base, cjk: cjk)
        XCTAssertEqual(["可以"], assembly.blocks.map { $0.text })
        XCTAssertEqual(207, assembly.blocks.first?.rect.minX ?? 0, accuracy: 0.5)
        // Phần số thứ tự vẫn là một dòng riêng (không dịch được nên không thành khối)
        XCTAssertEqual(["G。", "可以"], assembly.lines.sorted { $0.left < $1.left }.map { $0.text })
    }

    func testHanSegmentIsTightenedToItsInk() {
        // Hàng của bảng: số thứ tự | hai chữ Hán | ô chữ khác; khung từng từ của lượt chữ Hán lệch
        var canvas = PixelCanvas(700, 260)
        canvas.fill(60, 110, 30, 40)
        canvas.glyph(200, 100, 60)
        canvas.glyph(275, 100, 60)
        canvas.fill(350, 105, 70, 50)
        let cjk = [ocrLine("1。好的", rect(40, 95, 310, 70), [("1。", 40, 185), ("好的", 185, 350)])]
        let base = [ocrLine("1", rect(60, 108, 30, 44), [("1", 60, 90)])]
        let loose = OcrAssembler.assemble(base: base, cjk: cjk)
        XCTAssertEqual(rect(185, 95, 165, 70), loose.blocks.first?.rect)
        let tight = OcrAssembler.assemble(base: base, cjk: cjk, pixels: canvas.buffer)
        XCTAssertEqual(["好的"], tight.blocks.map { $0.text })
        let r = tight.blocks.first?.rect ?? .zero
        XCTAssertEqual(200, r.minX, accuracy: 1.01)
        XCTAssertEqual(335, r.maxX, accuracy: 1.01)
        XCTAssertEqual(100, r.minY, accuracy: 1.01)
        XCTAssertEqual(160, r.maxY, accuracy: 1.01)
    }

    // MARK: - Phiên âm

    func testRubyAboveAHanBlockIsCoveredByIt() {
        let block = rect(199, 196, 165, 55)
        let ruby = [
            rect(199, 163, 66, 32), // ngay trên chữ thứ nhất
            rect(310, 164, 47, 32), // ngay trên chữ thứ hai
            rect(600, 163, 60, 30), // của ô khác
            rect(199, 40, 66, 32), // ở hàng trên, cách xa
            rect(199, 260, 66, 30), // nằm dưới
        ]
        XCTAssertEqual(rect(199, 163, 165, 88), OcrAssembler.coveringRuby(block, ruby: ruby))
        XCTAssertEqual(block, OcrAssembler.coveringRuby(block, ruby: []))
        // Phiên âm rộng hơn chữ: che hết bề ngang phiên âm
        XCTAssertEqual(rect(190, 163, 180, 88), OcrAssembler.coveringRuby(block, ruby: [rect(190, 163, 180, 32)]))
    }

    func testOnlyHanBlocksCoverRuby() {
        // Ô chữ Việt nằm dưới một vùng phiên âm (của hàng trên) thì không bị nới khung
        let base = [ocrLine("hảo tơ", rect(200, 196, 160, 55), [("hảo", 200, 280), ("tơ", 300, 360)])]
        let assembly = OcrAssembler.assemble(base: base, cjk: nil, ruby: [rect(200, 240, 66, 32)])
        XCTAssertEqual(rect(200, 196, 160, 55), assembly.blocks.first?.rect)
        let han = [ocrLine("好的", rect(200, 196, 160, 55), [("好的", 200, 360)])]
        let covered = OcrAssembler.assemble(base: [], cjk: han, ruby: [rect(205, 163, 60, 32)])
        XCTAssertEqual(rect(200, 163, 160, 88), covered.blocks.first?.rect)
    }

    // MARK: - Tiêu đề và thân bài

    func testCapsHeadlineIsSeparatedFromSentenceCaseBody() {
        // Khung dòng thật của ảnh mẫu tiếng Nga: dòng cuối tiêu đề và hai dòng đầu thân bài
        let lines = [
            ocrLine("ЖИЗНЬ ИЗМЕНИЛАСЬ НА 57 ЛЕТ", rect(94, 174, 892, 61)),
            ocrLine("Николай Губенко готовился жениться на", rect(134, 273, 817, 46)),
            ocrLine("актрисе Марианне Вертинской. Заявление", rect(111, 322, 859, 40)),
        ]
        // Chỉ theo hình học thì cả ba dòng thành một đoạn
        let plain = ParagraphBuilder.build(OcrMerger.merge(base: lines, cjk: nil))
        XCTAssertEqual([3], plain.map { $0.lines })
        let blocks = OcrAssembler.assemble(base: lines, cjk: nil).blocks
        XCTAssertEqual(["ЖИЗНЬ ИЗМЕНИЛАСЬ НА 57 ЛЕТ",
                        "Николай Губенко готовился жениться на актрисе Марианне Вертинской. Заявление"],
                       blocks.map { $0.text })
        XCTAssertEqual([1, 2], blocks.map { $0.lines })
    }

    func testLinesOnDifferentBackgroundsAreDifferentParagraphs() {
        // Băng đỏ phía trên, nền vàng phía dưới; bốn dòng cách đều, viết thường nối tiếp nhau
        var canvas = PixelCanvas(800, 400, background: yellow)
        canvas.fill(0, 0, 800, 195, red)
        let lines = [
            ocrLine("Первая строка на красной плашке", rect(100, 100, 500, 40)),
            ocrLine("вторая строка на красной плашке", rect(100, 145, 500, 40)),
            ocrLine("третья строка уже на жёлтом фоне", rect(100, 205, 500, 40)),
            ocrLine("четвёртая строка на жёлтом фоне", rect(100, 250, 500, 40)),
        ]
        for l in lines {
            canvas.text(Int(l.rect.minX), Int(l.rect.minY), Int(l.rect.width), Int(l.rect.height), l.rect.minY < 195 ? .white : .black)
        }
        XCTAssertEqual([4], OcrAssembler.assemble(base: lines, cjk: nil).blocks.map { $0.lines })
        let blocks = OcrAssembler.assemble(base: lines, cjk: nil, pixels: canvas.buffer).blocks
        XCTAssertEqual([2, 2], blocks.map { $0.lines })
        XCTAssertEqual("Первая строка на красной плашке вторая строка на красной плашке", blocks.first?.text)
    }

    func testExtraJoinConditionOfParagraphBuilder() {
        let lines = [line("Dòng thứ nhất của đoạn", 100, 100, 600, 140), line("dòng thứ hai của đoạn", 100, 146, 600, 186)]
        XCTAssertEqual(1, ParagraphBuilder.build(lines).count)
        XCTAssertEqual(1, ParagraphBuilder.build(lines, canJoin: { _, _ in true }).count)
        var asked: [(String, String)] = []
        let split = ParagraphBuilder.build(lines, canJoin: { above, below in
            asked.append((above.text, below.text))
            return false
        })
        XCTAssertEqual(["Dòng thứ nhất của đoạn", "dòng thứ hai của đoạn"], split.map { $0.text })
        XCTAssertEqual(1, asked.count)
        XCTAssertEqual("Dòng thứ nhất của đoạn", asked.first?.0)
        XCTAssertEqual("dòng thứ hai của đoạn", asked.first?.1)
    }

    // MARK: - Nối mảnh cùng hàng

    func testLineSplitByAnInlineIconIsRejoined() {
        // "ПОСТАВЬТЕ ЛАЙК, ❤ если ВЫ считаете, что": bộ nhận dạng trả hai mảnh, cách nhau bởi hình trái tim
        let left = TextLine("ПОСТАВЬТЕ ЛАЙК,", 100, 30, 481, 93)
        let right = TextLine("если ВЫ считаете, что", 522, 46, 982, 92)
        var canvas = PixelCanvas(1100, 140, background: yellow)
        canvas.text(100, 30, 381, 63)
        canvas.text(522, 46, 460, 46)
        // Khoảng trống rộng hơn mức nối thông thường
        XCTAssertEqual(2, OcrMerger.joinRows([left, right]).count)
        XCTAssertEqual(2, OcrMerger.joinRows([left, right], probe: StyleProbe(canvas.buffer)).count, "khoảng trống không có gì thì không nối")
        canvas.fill(486, 50, 30, 34, RGB(230, 30, 40))
        let joined = OcrMerger.joinRows([left, right], probe: StyleProbe(canvas.buffer))
        XCTAssertEqual(["ПОСТАВЬТЕ ЛАЙК, если ВЫ считаете, что"], joined.map { $0.text })
        XCTAssertEqual(CGRect(x: 100, y: 30, width: 882, height: 63), joined.first?.rect)
        // Mảnh sau mở đầu câu mới thì không nối dù có hình ở giữa
        let other = TextLine("Новая фраза", 522, 46, 982, 92)
        XCTAssertEqual(2, OcrMerger.joinRows([left, other], probe: StyleProbe(canvas.buffer)).count)
    }

    func testPiecesOnDifferentBackgroundsAreNotJoined() {
        // Hai ô sát nhau của một bảng: ô trái nền vàng, ô phải nền trắng
        var canvas = PixelCanvas(700, 240)
        canvas.fill(90, 90, 220, 60, yellow)
        canvas.text(100, 100, 200, 40)
        canvas.text(315, 100, 200, 40)
        let cells = [TextLine("Tên hàng", 100, 100, 300, 140), TextLine("số lượng", 315, 100, 515, 140)]
        XCTAssertEqual(["Tên hàng số lượng"], OcrMerger.joinRows(cells).map { $0.text })
        XCTAssertEqual(["Tên hàng", "số lượng"], OcrMerger.joinRows(cells, probe: StyleProbe(canvas.buffer)).map { $0.text })
    }
}
