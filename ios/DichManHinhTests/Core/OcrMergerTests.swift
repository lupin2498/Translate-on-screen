import XCTest
@testable import DichManHinh

final class OcrMergerTests: XCTestCase {
    private func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    /// Dòng có khung từng từ cho trước.
    private func ocrLine(_ text: String, _ r: CGRect, _ tokens: [(String, CGFloat, CGFloat)]) -> OcrLine {
        OcrLine(text: text, rect: r, confidence: 1,
                tokens: tokens.map { OcrToken(text: $0.0, rect: CGRect(x: $0.1, y: r.minY, width: $0.2 - $0.1, height: r.height)) })
    }

    private func texts(_ text: String) -> [String] {
        OcrMerger.tokenRanges(text).map { String(text[$0]) }
    }

    func testTokenRangesSplitAtScriptBoundaries() {
        XCTAssertEqual(["5。", "沒有", "may", "dau"], texts("5。沒有 may dau"))
        XCTAssertEqual(["不用", "pu", "dung"], texts("不用pu dung"))
        XCTAssertEqual(["2024", "年"], texts("2024年"))
        XCTAssertEqual(["我用", "iPhone", "拍照"], texts("我用iPhone拍照"))
        XCTAssertEqual(["ПОСТАВЬТЕ", "ЛАЙК,"], texts("ПОСТАВЬТЕ ЛАЙК,"))
        XCTAssertEqual(["путь5"], texts("путь5"))
        XCTAssertEqual(["好的", "。"], texts("好的。"))
        XCTAssertEqual([], texts("   "))
    }

    func testSharedWordBoxIsDividedBetweenTokens() {
        let text = "5。沒有 may"
        let ranges = OcrMerger.tokenRanges(text)
        let line = rect(20, 675, 500, 70)
        // Bộ nhận dạng trả cùng một khung cho "5。" và "沒有" (một cụm liền nhau)
        let word = rect(20, 675, 346, 70)
        let tokens = OcrMerger.tokens(text, ranges, raw: [word, word, rect(405, 675, 100, 70)], line: line)
        XCTAssertEqual(["5。", "沒有", "may"], tokens.map { $0.text })
        XCTAssertEqual(20, tokens[0].rect.minX, accuracy: 0.5)
        XCTAssertEqual(tokens[0].rect.maxX, tokens[1].rect.minX, accuracy: 0.5)
        XCTAssertEqual(366, tokens[1].rect.maxX, accuracy: 0.5)
        // "沒有" (2 em) rộng hơn "5。" (1,55 em)
        XCTAssertGreaterThan(tokens[1].rect.width, tokens[0].rect.width)
        XCTAssertEqual(rect(405, 675, 100, 70), tokens[2].rect)
    }

    func testMissingBoxesFallBackToEstimate() {
        let text = "好的 hao"
        let ranges = OcrMerger.tokenRanges(text)
        let line = rect(100, 50, 370, 60)
        let tokens = OcrMerger.tokens(text, ranges, raw: [nil, rect(0, 0, 1, 1)], line: line)
        XCTAssertEqual(["好的", "hao"], tokens.map { $0.text })
        XCTAssertEqual(100, tokens[0].rect.minX, accuracy: 0.5)
        XCTAssertEqual(470, tokens[1].rect.maxX, accuracy: 0.5)
        XCTAssertLessThanOrEqual(tokens[0].rect.maxX, tokens[1].rect.minX)
    }

    func testCjkSegmentDropsListNumberAndNeighbourCell() {
        // "5。沒有 may dau": số thứ tự cách xa, ô phiên âm tiếng Việt ở bên phải
        let line = ocrLine("5。沒有 may dau", rect(21, 675, 655, 74),
                           [("5。", 21, 143), ("沒有", 198, 366), ("may", 405, 520), ("dau", 540, 676)])
        let segs = OcrMerger.cjkSegments(of: line)
        XCTAssertEqual(["沒有"], segs.map { $0.text })
        XCTAssertEqual(198, segs[0].left, accuracy: 0.5)
        XCTAssertEqual(366, segs[0].right, accuracy: 0.5)
    }

    func testCjkSegmentWithTouchingLatinCell() {
        // "不用pu dung Khong can": ô phiên âm nằm sát chữ Hán, không có dấu cách
        let line = ocrLine("11。 不用pu dung Khong can", rect(0, 1407, 976, 83),
                           [("11。", 0, 170), ("不用", 228, 392), ("pu", 421, 480), ("dung", 500, 650),
                            ("Khong", 697, 850), ("can", 870, 976)])
        XCTAssertEqual(["不用"], OcrMerger.cjkSegments(of: line).map { $0.text })
    }

    func testCjkSentenceKeepsEmbeddedLatin() {
        let a = ocrLine("我用iPhone拍照", rect(40, 100, 420, 48), [("我用", 40, 136), ("iPhone", 138, 300), ("拍照", 304, 400)])
        XCTAssertEqual(["我用iPhone拍照"], OcrMerger.cjkSegments(of: a).map { $0.text })
        let b = ocrLine("2024年5月", rect(40, 100, 300, 48), [("2024", 40, 150), ("年", 152, 200), ("5", 202, 230), ("月", 232, 280)])
        XCTAssertEqual(["2024年5月"], OcrMerger.cjkSegments(of: b).map { $0.text })
        let c = ocrLine("好的。", rect(40, 100, 160, 48), [("好的", 40, 136), ("。", 138, 170)])
        XCTAssertEqual(["好的。"], OcrMerger.cjkSegments(of: c).map { $0.text })
        // Không có chữ CJK: không lấy gì từ lượt CJK
        let d = ocrLine("pu xing", rect(40, 100, 200, 48), [("pu", 40, 90), ("xing", 110, 240)])
        XCTAssertTrue(OcrMerger.cjkSegments(of: d).isEmpty)
    }

    func testEstimatedTokensWhenLineHasNoTokenBoxes() {
        // Không có khung từng từ: ước lượng theo độ rộng ký tự, vẫn tách được chữ Hán khỏi phiên âm
        let line = OcrLine(text: "真的 Tran to That day", rect: rect(215, 1286, 720, 79), confidence: 0.5, tokens: [])
        let segs = OcrMerger.cjkSegments(of: line)
        XCTAssertEqual(["真的"], segs.map { $0.text })
        XCTAssertEqual(215, segs[0].left, accuracy: 0.5)
        XCTAssertLessThan(segs[0].right, 450)
    }

    func testMergeTakesHanFromCjkPassAndTheRestFromBase() {
        // Một hàng của bảng từ vựng: số thứ tự | chữ Hán (pinyin phía trên) | phiên âm Việt | nghĩa
        let base = [
            ocrLine("1", rect(25, 191, 37, 59), [("1", 25, 62)]),
            ocrLine("。好的", rect(82, 170, 281, 85), [("。", 82, 150), ("好的", 190, 363)]), // chữ Hán đọc kém
            ocrLine("hão", rect(200, 165, 59, 25), [("hão", 200, 259)]), // pinyin
            ocrLine("hảo tơ", rect(425, 196, 202, 61), [("hảo", 425, 520), ("tơ", 545, 627)]),
            ocrLine("Vâng!", rect(694, 178, 168, 63), [("Vâng!", 694, 862)]),
        ]
        let cjk = [
            ocrLine("1。好的 hao to", rect(24, 188, 610, 67),
                    [("1。", 24, 143), ("好的", 198, 367), ("hao", 425, 520), ("to", 545, 627)]),
        ]
        let ruby = [rect(199, 163, 158, 33)]
        let lines = OcrMerger.merge(base: base, cjk: cjk, ruby: ruby)
        // "1" và dấu "。" (chấm tròn đầu dòng) nằm sát nhau nên được nối lại thành "1。"
        XCTAssertEqual(["1。", "好的", "hảo tơ", "Vâng!"], lines.sorted { $0.left < $1.left }.map { $0.text })
        let han = lines.first { $0.text == "好的" }
        XCTAssertEqual(198, han?.left ?? 0, accuracy: 0.5)
        XCTAssertEqual(188, han?.top ?? 0, accuracy: 0.5)
    }

    func testMergeWithoutCjkPassKeepsBaseLines() {
        let base = [
            ocrLine("ОНА ПОЗВОНИЛА СОПЕРНИЦЕ", rect(100, 40, 880, 70), [("ОНА", 100, 250), ("ПОЗВОНИЛА", 280, 600), ("СОПЕРНИЦЕ", 630, 980)]),
        ]
        XCTAssertEqual(["ОНА ПОЗВОНИЛА СОПЕРНИЦЕ"], OcrMerger.merge(base: base, cjk: nil).map { $0.text })
    }

    func testBaseLineIsCutAtWideGap() {
        // Hai ô của bảng bị gộp thành một dòng: cắt ở khoảng trống lớn
        let line = ocrLine("khửa ỉ Có thể", rect(427, 798, 445, 63), [("khửa", 427, 560), ("ỉ", 590, 630), ("Có", 694, 760), ("thể", 785, 872)])
        XCTAssertEqual(["khửa ỉ", "Có thể"], OcrMerger.remainder(of: line, covered: [], ruby: []).map { $0.text })
    }

    func testFusedBaseLineLosesOnlyTheHanJunk() {
        // "10 • # # Trân tơ Thật đấy": lượt tự nhận diện đọc chữ Hán thành "# #"
        let line = ocrLine("10 • # # Trân tơ Thật đấy", rect(0, 1286, 934, 79),
                           [("10", 0, 100), ("•", 140, 170), ("#", 225, 290), ("#", 330, 395), ("Trân", 420, 540),
                            ("tơ", 565, 640), ("Thật", 694, 810), ("đấy", 830, 934)])
        let han = rect(215, 1295, 186, 61)
        let rest = OcrMerger.remainder(of: line, covered: [han], ruby: [])
        XCTAssertEqual(["10 •", "Trân tơ Thật đấy"], rest.map { $0.text })
        XCTAssertEqual(420, rest[1].left, accuracy: 0.5)
    }

    func testJoinRowsMergesSplitLineButNotCells() {
        let split = [
            TextLine("ПОСТАВЬТЕ ЛАЙК,", 120, 900, 470, 940),
            TextLine("если ВЫ считаете, что", 484, 901, 960, 941),
        ]
        XCTAssertEqual(["ПОСТАВЬТЕ ЛАЙК, если ВЫ считаете, что"], OcrMerger.joinRows(split).map { $0.text })

        let cells = [
            TextLine("hảo tơ", 425, 196, 627, 257),
            TextLine("Vâng !", 694, 178, 869, 241),
        ]
        XCTAssertEqual(["hảo tơ", "Vâng !"], OcrMerger.joinRows(cells).map { $0.text })

        let han = [TextLine("謝", 196, 928, 262, 996), TextLine("謝", 271, 926, 363, 989)]
        XCTAssertEqual(["謝謝"], OcrMerger.joinRows(han).map { $0.text })

        // Chữ Hán và ô phiên âm sát bên: không nối
        let mixed = [TextLine("真的", 215, 1295, 401, 1356), TextLine("Trân tơ", 420, 1299, 640, 1356)]
        XCTAssertEqual(["真的", "Trân tơ"], OcrMerger.joinRows(mixed).map { $0.text })

        // Hai dòng trên dưới: không nối
        let stacked = [TextLine("Dòng một", 100, 100, 400, 140), TextLine("Dòng hai", 100, 150, 400, 190)]
        XCTAssertEqual(["Dòng một", "Dòng hai"], OcrMerger.joinRows(stacked).map { $0.text })
    }

    func testTableRowsBecomeSeparateUnits() {
        // Ba hàng của bảng: mỗi ô chữ Hán là một đơn vị dịch riêng, phiên âm tiếng Việt đứng riêng
        var base: [OcrLine] = []
        var cjk: [OcrLine] = []
        let words = ["好的", "好吧", "不是"]
        let viet = [("hảo tơ", "Vâng !"), ("hảo ba", "Được thôi !"), ("pú sư", "Không phải")]
        for (i, w) in words.enumerated() {
            let y = CGFloat(190 + 122 * i)
            base.append(ocrLine("\(i + 1)", rect(25, y, 37, 59), [("\(i + 1)", 25, 62)]))
            base.append(ocrLine(viet[i].0, rect(425, y + 6, 202, 55), [(viet[i].0, 425, 627)]))
            base.append(ocrLine(viet[i].1, rect(694, y - 12, 260, 63), [(viet[i].1, 694, 954)]))
            cjk.append(ocrLine("\(i + 1)。\(w)", rect(24, y, 343, 67), [("\(i + 1)。", 24, 143), (w, 198, 367)]))
        }
        let lines = OcrMerger.merge(base: base, cjk: cjk)
        let paragraphs = ParagraphBuilder.build(lines).filter { ParagraphBuilder.isTranslatable($0.text) }
        XCTAssertEqual(words, paragraphs.filter { OcrMerger.hasCjkLetter($0.text) }.map { $0.text })
        XCTAssertEqual(9, paragraphs.count, "\(paragraphs.map { $0.text })")
    }
}
