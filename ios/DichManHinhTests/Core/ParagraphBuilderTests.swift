import XCTest
@testable import DichManHinh

final class ParagraphBuilderTests: XCTestCase {

    /// Chú thích Instagram (ảnh người dùng gửi): mỗi dòng xuống hàng giữa câu.
    private let caption: [TextLine] = [
        ("zosterday \"Nom complet: Gazo", 620),
        ("En mélangeant une drill sombre, des", 713),
        ("productions puissantes et", 522),
        ("une manière de rapper immédiatement", 760),
        ("reconnaissable, Gazo", 433),
        ("s'est imposé comme l'une des figures", 733),
        ("majeures de la scène", 425),
        ("urbaine francophone. Ses morceaux", 711),
        ("accumulent régulièrement", 524),
        ("des millions d'écoutes sur les plateformes", 818),
        ("de streaming, tandis", 415),
        ("que son univers visuel et son identité", 733),
        ("musicale continuent", 410),
        ("d'attirer un public toujours plus large.", 738),
        ("Situation en 2026 : Au milieu de l'année", 774),
        ("2026, Gazo poursuit", 413),
        ("son évolution avec de nouveaux projets et", 829),
        ("plusieurs", 202),
        ("collaborations remarquées. Ses sorties", 767),
        ("figurent régulièrement", 454),
        ("parmi les plus écoutées, alors que sa", 724),
        ("popularité sur les réseaux", 517),
        ("sociaux ne cesse de grandir. Grâce à sa", 769),
        ("constance et à son", 385),
        ("influence dans la drill moderne, il reste", 754),
        ("considéré comme l'un", 441),
        ("des artistes les plus importants de sa", 735),
        ("génération. \"—", 305),
    ].enumerated().map { i, item in line(item.0, 32, 165 + i * 54, item.1, 205 + i * 54) }

    private let uiLines: [TextLine] = [
        line("Q214K", 30, 80, 190, 120),
        line("Q2.983", 215, 80, 390, 120),
        line("5.274V", 500, 80, 600, 120),
        line("23 tháng 9 • Xem bản dịch", 32, 1690, 460, 1724),
        line("Theo dõi", 585, 1815, 750, 1855),
    ]

    private func dump(_ paras: [Paragraph]) -> String {
        paras.map { $0.text }.joined(separator: "\n")
    }

    func testCaptionIsGroupedIntoWholeSentences() throws {
        let paras = ParagraphBuilder.build(caption + uiLines)
        let texts = paras.map { $0.text }
        XCTAssertTrue(texts.contains("zosterday \"Nom complet: Gazo"))
        let p2 = try XCTUnwrap(paras.first { $0.text.hasPrefix("En mélangeant") })
        XCTAssertEqual(13, p2.lines)
        XCTAssertTrue(p2.text.hasSuffix("un public toujours plus large."))
        XCTAssertTrue(p2.text.contains("Ses morceaux accumulent régulièrement des millions"))
        let p3 = try XCTUnwrap(paras.first { $0.text.hasPrefix("Situation en 2026") })
        XCTAssertEqual(14, p3.lines)
        XCTAssertTrue(p3.text.contains("sur les réseaux sociaux ne cesse"))
        // Dòng giao diện không bị ghép vào đoạn văn
        XCTAssertTrue(texts.contains("23 tháng 9 • Xem bản dịch"))
        XCTAssertTrue(texts.contains("Theo dõi"))
        XCTAssertTrue(texts.contains("Q214K"))
        XCTAssertEqual(3 + uiLines.count, paras.count)
    }

    /// Tái hiện kết quả OCR thật trên emulator: dòng không có nét thấp có khung thấp hơn
    /// (28px so với 36px) nên khoảng cách trông lớn hơn; OCR đọc nhầm "sociaux" thành "SOciaux".
    func testRealOcrQuirksStillMerge() {
        let lines = [
            line("que son univers visuel et son identité", 189, 1000, 1000, 1036),
            line("musicale continuent", 189, 1060, 600, 1088), // không có nét thấp
            line("d'attirer un public toujours plus large.", 189, 1112, 980, 1148),
            line("Situation en 2026: Au milieu de l'année", 189, 1164, 990, 1200),
            line("alors que sa popularité sur les réseaux", 189, 1216, 1010, 1252),
            line("SOciaux ne cesse de grandir.", 189, 1268, 760, 1304),
        ]
        let paras = ParagraphBuilder.build(lines)
        XCTAssertEqual(2, paras.count, dump(paras))
        guard paras.count == 2 else { return }
        XCTAssertEqual(
            "que son univers visuel et son identité musicale continuent d'attirer un public toujours plus large.",
            paras[0].text
        )
        XCTAssertTrue(paras[1].text.hasSuffix("sur les réseaux sociaux ne cesse de grandir."), paras[1].text)
    }

    func testFixOcrCase() {
        XCTAssertEqual("les réseaux sociaux ne", ParagraphBuilder.fixOcrCase("les réseaux SOciaux ne"))
        XCTAssertEqual("Fin. Sociaux", ParagraphBuilder.fixOcrCase("Fin. SOciaux"))
        XCTAssertEqual("État", ParagraphBuilder.fixOcrCase("ÉTat"))
        XCTAssertEqual("NASA USA OK", ParagraphBuilder.fixOcrCase("NASA USA OK"))
        XCTAssertEqual("McDonald iPhone", ParagraphBuilder.fixOcrCase("McDonald iPhone"))
    }

    /// Bảng từ vựng trong video (ảnh người dùng gửi): mỗi hàng "1 。好的 | hảo tơ | Vâng !" và pinyin
    /// nhỏ phía trên chữ Hán. Mỗi ô phải là một đoạn riêng, pinyin bị bỏ qua.
    func testVocabularyTableRowsAreNotMerged() {
        let rows = [
            ("好的", "hảo tơ", "Vâng !"), ("好吧", "hảo ba", "Được thôi !"),
            ("不是", "pú sư", "Không phải"), ("不對", "pú tuây", "Không đúng"),
            ("沒有", "mấy dẩu", "Không có"), ("可以", "khửa i", "Có thể"),
        ]
        let pinyin = ["hǎo de", "hǎo ba", "bù shì", "bù duì", "méi yǒu", "kě yǐ"]
        var lines: [TextLine] = []
        lines.append(line("Từ cơ bản hay dùng", 240, 245, 655, 295))
        for (i, row) in rows.enumerated() {
            let (han, phon, mean) = row
            let y = 385 + i * 103
            lines.append(line("\(i + 1) 。", 22, y, 120, y + 55))
            lines.append(line(pinyin[i], 168, y - 28, 298, y - 6))
            lines.append(line(han, 165, y, 305, y + 58))
            lines.append(line(phon, 360, y + 8, 530, y + 52))
            lines.append(line(mean, 582, y + 2, 800, y + 54))
        }
        let texts = ParagraphBuilder.build(lines).map { $0.text }
        for (han, phon, mean) in rows {
            XCTAssertTrue(texts.contains(han), "\(han) must be its own unit: \(texts)")
            XCTAssertTrue(texts.contains(phon), "\(phon) must be its own unit: \(texts)")
            XCTAssertTrue(texts.contains(mean), "\(mean) must be its own unit: \(texts)")
        }
        for p in pinyin {
            XCTAssertFalse(texts.contains { $0.contains(p) }, "pinyin '\(p)' must be skipped: \(texts)")
        }
        XCTAssertTrue(texts.contains("Từ cơ bản hay dùng"))
    }

    /// Đoạn văn dài có nút bấm ngang hàng ("Lưu", "720") vẫn phải được ghép trọn đoạn.
    func testParagraphNextToButtonsStillMerges() throws {
        let lines = [
            line("Но за несколько дней до свадьбы раздался", 90, 960, 790, 995),
            line("звонок. Жанна Болотова, дружившая с", 120, 1023, 760, 1058),
            line("720", 810, 1065, 870, 1100), // nút "thích" ngang hàng dòng 3
            line("студенческих лет, позвонила сопернице и", 100, 1060, 780, 1095),
            line("Lưu", 795, 1360, 850, 1395),
        ]
        let paras = ParagraphBuilder.build(lines)
        let main = try XCTUnwrap(paras.first { $0.text.hasPrefix("Но за") })
        XCTAssertEqual(3, main.lines, dump(paras))
        XCTAssertTrue(paras.contains { $0.text == "720" })
        XCTAssertTrue(paras.contains { $0.text == "Lưu" })
    }

    /// Khung chữ căn giữa trong video tiếng Nga: dòng dài ngắn khác nhau nhưng là một đoạn.
    func testCenteredParagraphKeepsNamesTogether() {
        let texts = [
            ("Николай Губенко готовился жениться на", 760),
            ("актрисе Марианне Вертинской. Заявление", 800),
            ("подали, свидетелем должен был стать сам", 780),
            ("Владимир Высоцкий. Но за несколько дней", 890),
            ("до свадьбы раздался звонок. Жанна", 690),
            ("Болотова, дружившая с Губенко ещё со", 760),
            ("студенческих лет, позвонила сопернице и", 820),
        ]
        let lines = texts.enumerated().map { i, item -> TextLine in
            let left = 540 - item.1 / 2
            return line(item.0, left, 300 + i * 46, left + item.1, 334 + i * 46)
        }
        let paras = ParagraphBuilder.build(lines)
        XCTAssertEqual(1, paras.count, dump(paras))
        XCTAssertTrue(paras[0].text.contains("звонок. Жанна Болотова, дружившая"))
    }

    /// Bộ chữ Trung gộp 2 hàng bảng thành một dòng: dựng lại từ từng từ, tách hàng và tách ô.
    func testGroupRowsSplitsMergedTableRows() {
        let els = [
            line("4", 22, 700, 60, 770), line("。", 100, 740, 125, 765),
            line("不對", 198, 700, 366, 770),
            line("pú", 445, 712, 520, 760), line("tuây", 535, 712, 655, 760),
            line("5", 22, 823, 60, 893), line("。", 100, 863, 125, 888),
            line("沒有", 198, 823, 366, 893),
            line("mấy", 420, 835, 520, 883), line("dẩu", 535, 835, 650, 883),
        ]
        let rows = ParagraphBuilder.groupRows(els).map { $0.text }
        for x in ["不對", "沒有", "pú tuây", "mấy dẩu"] {
            XCTAssertTrue(rows.contains(x), "\(x): \(rows)")
        }
        XCTAssertFalse(rows.contains { $0.contains("不對") && $0.contains("沒有") }, "\(rows)")
    }

    func testGroupRowsKeepsSentenceTogether() {
        let words = "The quick brown fox jumps".split(separator: " ").map(String.init)
        var x = 20
        let els = words.map { w -> TextLine in
            let e = line(w, x, 100, x + w.count * 22, 140)
            x = Int(e.right) + 12
            return e
        }
        XCTAssertEqual(["The quick brown fox jumps"], ParagraphBuilder.groupRows(els).map { $0.text })
        // Chữ Trung trộn chữ La-tinh trong cùng câu (khoảng cách nhỏ) vẫn là một dòng
        let mixed = [line("我喜欢", 20, 100, 200, 160), line("iPhone", 212, 105, 330, 155)]
        XCTAssertEqual(["我喜欢iPhone"], ParagraphBuilder.groupRows(mixed).map { $0.text })
    }

    /// Bộ chữ Trung dính chữ Hán với phiên âm bên cạnh: tách theo bộ chữ, ước lượng vị trí.
    func testSplitByScriptSeparatesHanAndPhonetic() {
        let pieces = ParagraphBuilder.splitByScript(line("1。好的hao to", 22, 400, 655, 470))
        XCTAssertEqual(["1。好的", "hao to"], pieces.map { $0.text })
        guard pieces.count == 2 else { return }
        XCTAssertTrue(pieces[0].right <= pieces[1].left)
        XCTAssertTrue((330...400).contains(pieces[0].right), "Han piece should end near x=366: \(pieces[0])")
        let merged = ParagraphBuilder.splitByScript(line("5。沒有my diu Khóngc6可以khrai Cóthé", 22, 800, 960, 990))
        XCTAssertEqual(["5。沒有", "my diu Khóngc6", "可以", "khrai Cóthé"], merged.map { $0.text })
        XCTAssertEqual(["Xin chào"], ParagraphBuilder.splitByScript(line("Xin chào", 0, 0, 100, 20)).map { $0.text })
    }

    func testRubyElementsAreRemoved() {
        let han = [line("好的", 198, 460, 366, 530)]
        let els = [
            line("hǎo", 200, 430, 250, 456), line("de", 310, 430, 350, 456), // pinyin
            line("hảo tơ", 445, 472, 655, 520), // phiên âm Việt cùng hàng: giữ
        ]
        XCTAssertEqual(["hảo tơ"], ParagraphBuilder.removeRuby(els, hanBoxes: han).map { $0.text })
    }

    func testFuriganaIsSkipped() {
        let lines = [
            line("にほんご", 100, 70, 260, 92),
            line("日本語を勉強します", 90, 100, 520, 160),
        ]
        XCTAssertEqual(["日本語を勉強します"], ParagraphBuilder.build(lines).map { $0.text })
    }

    func testSeparatedLinesStaySeparate() {
        // Các dòng cách xa nhau (mỗi dòng một mục) không được ghép
        let lines = ["Hello world", "Good morning", "Thank you very much"]
            .enumerated().map { i, t in line(t, 190, 400 + i * 160, 900, 460 + i * 160) }
        XCTAssertEqual(3, ParagraphBuilder.build(lines).count)
    }

    func testSideBySideColumnsAreNotMerged() {
        let lines = [
            line("left column first line", 20, 100, 500, 140),
            line("right column first line", 560, 100, 1060, 140),
            line("left column second line", 20, 154, 500, 194),
            line("right column second line", 560, 154, 1060, 194),
        ]
        let paras = ParagraphBuilder.build(lines)
        XCTAssertEqual(2, paras.count)
        guard paras.count == 2 else { return }
        XCTAssertEqual("left column first line left column second line", paras[0].text)
        XCTAssertEqual("right column first line right column second line", paras[1].text)
    }

    func testCenteredTextIsMerged() {
        let lines = [
            line("this sentence is centered and", 100, 100, 980, 140),
            line("continues here", 330, 154, 750, 194),
        ]
        let paras = ParagraphBuilder.build(lines)
        XCTAssertEqual(1, paras.count)
        XCTAssertEqual("this sentence is centered and continues here", paras[0].text)
    }

    func testDifferentFontSizesAreNotMerged() {
        let lines = [
            line("Big title", 20, 100, 600, 180),
            line("small body text that follows", 20, 200, 700, 236),
        ]
        XCTAssertEqual(2, ParagraphBuilder.build(lines).count)
    }

    func testBulletsStartNewParagraph() {
        let lines = [
            line("• first item of the list here", 20, 100, 700, 140),
            line("• second item of the list", 20, 154, 650, 194),
        ]
        XCTAssertEqual(2, ParagraphBuilder.build(lines).count)
    }

    func testJoinHandlesHyphenAndCjk() {
        XCTAssertEqual("translation works", ParagraphBuilder.joinLines(["transla-", "tion works"]))
        XCTAssertEqual("Jean-Pierre", ParagraphBuilder.joinLines(["Jean-", "Pierre"]))
        XCTAssertEqual("今天天气很好我们去公园", ParagraphBuilder.joinLines(["今天天气很好", "我们去公园"]))
        XCTAssertEqual("a b", ParagraphBuilder.joinLines([" a ", "b"]))
    }

    func testTranslatableText() {
        XCTAssertFalse(ParagraphBuilder.isTranslatable("Q2.983"))
        XCTAssertFalse(ParagraphBuilder.isTranslatable("6:23 • 40%"))
        XCTAssertFalse(ParagraphBuilder.isTranslatable("4 。"))
        XCTAssertTrue(ParagraphBuilder.isTranslatable("OK"))
        XCTAssertTrue(ParagraphBuilder.isTranslatable("好"))
    }

    func testSentenceEndDetection() {
        XCTAssertTrue(ParagraphBuilder.endsSentence("génération. \"—"))
        XCTAssertTrue(ParagraphBuilder.endsSentence("Hello!”"))
        XCTAssertFalse(ParagraphBuilder.endsSentence("productions puissantes et"))
    }
}
