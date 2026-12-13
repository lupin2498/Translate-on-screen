import UIKit
import Vision
import XCTest
@testable import DichManHinh

/// Nhận dạng chữ thật bằng Vision trên hai ảnh mẫu, rồi chạy trọn tuyến tới bước vẽ bản dịch.
final class VisionFixtureTests: XCTestCase {
    private func letters(_ text: String) -> [Character] { text.filter { $0.isAlpha } }

    func testVisionSupportsTheScriptsWeNeed() {
        let supported = VisionOcrEngine.supportedLanguages()
        TestReport.write("vision-languages.txt", lines: supported)
        for language in ["en-US", "zh-Hans", "zh-Hant", "ja-JP", "ko-KR", "ru-RU", "uk-UA"] {
            XCTAssertTrue(supported.contains(language), "Vision không hỗ trợ \(language): \(supported)")
        }
    }

    func testLanguageDetectionOnDevice() {
        let detector = NLLanguageDetector()
        XCTAssertEqual(detector.detect("好的"), "zh")
        XCTAssertEqual(detector.detect("Николай Губенко готовился жениться на актрисе Марианне Вертинской."), "ru")
        // Dòng tiếng Nga ngắn có tên riêng hay bị nhận là tiếng Kazakh
        XCTAssertEqual(detector.detect("Николай Губенко готовился жениться на"), "ru")
        XCTAssertEqual(detector.detect("Không có"), "vi")
        XCTAssertEqual(detector.detect("Được thôi !"), "vi")
        XCTAssertEqual(detector.detect("The quick brown fox jumps over the lazy dog."), "en")
    }

    // MARK: - Ảnh chữ Nga

    /// Ba khối chữ Kirin của ảnh mẫu, từ trên xuống: tiêu đề, thân bài, lời kêu gọi.
    private func russianBlocks(_ blocks: [OcrBlock]) -> [OcrBlock] {
        blocks.filter { b in
            let l = letters(b.text)
            return !l.isEmpty && 2 * l.filter { $0.isCyrillic }.count >= l.count
        }.sorted { $0.rect.minY < $1.rect.minY }
    }

    func testRussianVideoTextIsReadAsCyrillic() throws {
        let run = try Fixtures.run(Fixtures.russianText)
        let blocks = run.result.blocks
        let all = blocks.map { $0.text }.joined(separator: "\n")
        let russian = russianBlocks(blocks)
        XCTAssertEqual(russian.count, 3, "chờ ba khối: tiêu đề, thân bài, lời kêu gọi\n\(all)")
        guard russian.count == 3 else { return }
        let headline = russian[0]
        let body = russian[1]
        let call = russian[2]

        // Tiêu đề: đủ ba dòng IN HOA thành một đoạn, không lẫn thân bài
        XCTAssertEqual(headline.lines, 3, headline.text)
        XCTAssertTrue(headline.text.hasPrefix("ОНА ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО ПЕРЕД СВАДЬБОЙ"), headline.text)
        XCTAssertTrue(headline.text.hasSuffix("И ЖИЗНЬ ИЗМЕНИЛАСЬ НА 57 ЛЕТ"), headline.text)
        XCTAssertTrue(TextPrep.isAllCaps(headline.text), headline.text)
        XCTAssertFalse(headline.text.contains("Николай"), headline.text)

        // Thân bài: một đoạn văn liền mạch từ câu đầu tới câu cuối
        XCTAssertGreaterThanOrEqual(body.lines, 14, body.text)
        XCTAssertTrue(body.text.hasPrefix(
            "Николай Губенко готовился жениться на актрисе Марианне Вертинской. Заявление подали, "
                + "свидетелем должен был стать сам Владимир Высоцкий."), body.text)
        XCTAssertTrue(body.text.contains("Но за несколько дней до свадьбы раздался звонок. Жанна Болотова, дружившая с Губенко ещё со студенческих лет, позвонила сопернице"), body.text)
        XCTAssertTrue(body.text.contains("произнесла одну фразу: как он может жениться, если у нас любовь? Свадьба сорвалась. Так начался роман, который продлился пятьдесят семь лет."), body.text)
        XCTAssertTrue(body.text.contains("Губенко начинался в одесских катакомбах, где он потерял мать. Детдомовец, мечтавший об актёрстве,"), body.text)
        XCTAssertTrue(body.text.hasSuffix("стал последним министром культуры СССР."), body.text)
        XCTAssertFalse(body.text.contains("ПОСТАВЬТЕ"), body.text)

        // Lời kêu gọi: dòng đầu bị hình trái tim cắt đôi vẫn được nối lại thành một câu
        XCTAssertEqual(call.lines, 3, call.text)
        XCTAssertEqual(
            call.text,
            "ПОСТАВЬТЕ ЛАЙК, если ВЫ считаете, что настоящую любовь стоит отстаивать, даже когда кажется, что уже слишком поздно.")

        // Vị trí: tiêu đề trên băng đỏ đầu ảnh, thân bài ở giữa, lời kêu gọi ở cuối
        XCTAssertLessThan(headline.rect.maxY, 260, "\(headline.rect)")
        XCTAssertGreaterThan(body.rect.minY, 250, "\(body.rect)")
        XCTAssertGreaterThan(call.rect.minY, 900, "\(call.rect)")

        // Chữ Kirin thật, không phải chữ La-tinh trông giống
        let text = russian.map { $0.text }.joined(separator: " ")
        let cyrillic = letters(text).filter { $0.isCyrillic }.count
        XCTAssertGreaterThanOrEqual(Double(cyrillic), 0.99 * Double(letters(text).count), text)
        let detector = NLLanguageDetector()
        XCTAssertEqual(detector.detect(body.text), "ru")
        XCTAssertEqual(detector.detect(call.text), "ru")
        XCTAssertEqual(detector.detect(TextPrep.toSentenceCase(headline.text)), "ru")
    }

    // MARK: - Bảng từ tiếng Trung

    /// Các ô tiếng Việt của bảng mà Vision đọc đúng nguyên văn (có dấu).
    private let vietnameseCells = [
        "Từ cơ bản hay dùng", "Vâng !", "Được thôi !", "Không phải", "Cám ơn !", "Không cần", "Thật đấy", "hảo tơ", "hảo ba",
    ]

    func testChineseTableCellsAreRead() throws {
        let run = try Fixtures.run(Fixtures.chineseTable)
        let blocks = run.result.blocks
        let all = blocks.map { $0.text }.joined(separator: "\n")
        let han = blocks.filter { OcrMerger.hasCjkLetter($0.text) }.sorted { $0.rect.minY < $1.rect.minY }
        let hanTexts = han.map { TextPrep.clean($0.text) }
        let found = Fixtures.chineseWords.filter { hanTexts.contains($0) }
        let missing = Fixtures.chineseWords.filter { !hanTexts.contains($0) }
        TestReport.write("ocr-\(Fixtures.chineseTable)-words.txt", lines: [
            "đọc đúng \(found.count)/\(Fixtures.chineseWords.count) ô chữ Hán thành khối riêng: \(found.joined(separator: " "))",
            "thiếu: \(missing.isEmpty ? "-" : missing.joined(separator: " "))",
            "các khối có chữ Hán (\(han.count)): " + han.map { "\"\($0.text)\" \(VisionOcrEngine.describe($0.rect))" }.joined(separator: "; "),
        ])
        // Đủ (hoặc chỉ thiếu một) trong 12 từ, mỗi từ là một khối riêng, đúng thứ tự hàng
        XCTAssertGreaterThanOrEqual(found.count, 11, "thiếu \(missing)\n\(all)")
        XCTAssertEqual(hanTexts.filter { Fixtures.chineseWords.contains($0) }, found, "sai thứ tự hàng hoặc trùng: \(hanTexts)")
        XCTAssertLessThanOrEqual(han.count, 12, "mỗi hàng chỉ có một khối chữ Hán: \(hanTexts)")
        for (text, block) in zip(hanTexts, han) {
            // Không dính số thứ tự ("1。"), phiên âm pinyin hay ô phiên âm tiếng Việt bên cạnh
            XCTAssertTrue(text.allSatisfy { $0.isHan }, "khối chữ Hán lẫn ký tự khác: \"\(block.text)\"")
            XCTAssertEqual(block.lines, 1, block.text)
            // Khung nằm gọn trong cột chữ Hán: không trùm sang số thứ tự bên trái, ô phiên âm bên phải
            XCTAssertGreaterThanOrEqual(block.rect.minX, 170, "\(block.text) \(block.rect)")
            XCTAssertLessThanOrEqual(block.rect.maxX, 420, "\(block.text) \(block.rect)")
        }
        // Pinyin in nhỏ phía trên chữ Hán không thành khối riêng
        let pinyin: Set<String> = ["hão", "hǎo", "de", "ba", "bù", "shì", "dui", "duì", "méi", "yõu", "yǒu", "xiè", "zhen", "zhēn", "yòng", "xíng"]
        XCTAssertEqual(blocks.map { $0.text.lowercased() }.filter { pinyin.contains($0) }, [], all)
        // Các ô tiếng Việt được đọc đúng, có dấu, mỗi ô một khối
        for cell in vietnameseCells {
            XCTAssertTrue(blocks.contains { $0.text == cell }, "thiếu ô \"\(cell)\"\n\(all)")
        }
        XCTAssertTrue(all.contains("Không có"), all)
    }

    // MARK: - Trọn tuyến

    private func render(_ outcome: TranslationOutcome, on run: Fixtures.Run, name: String) throws -> RenderedOverlay {
        let rendered = OverlayRenderer.render(
            image: run.image, blocks: outcome.blocks, style: OverlayStyle(), pixels: ImageUtils.pixels(of: run.image))
        TestReport.writeImage(name, rendered.image)
        XCTAssertEqual(rendered.laid.count, outcome.blocks.count)
        XCTAssertEqual(rendered.image.size.width * rendered.image.scale, CGFloat(run.image.width))
        XCTAssertEqual(rendered.image.size.height * rendered.image.scale, CGFloat(run.image.height))
        let bounds = CGRect(x: 0, y: 0, width: run.image.width, height: run.image.height).insetBy(dx: -1, dy: -1)
        let minText = OverlayMetrics(imageSize: CGSize(width: run.image.width, height: run.image.height)).minText
        for (index, item) in rendered.laid.enumerated() {
            XCTAssertTrue(bounds.contains(item.rect), "khối \(index) tràn khỏi ảnh: \(item.rect)")
            XCTAssertGreaterThanOrEqual(item.fontSize, minText)
            XCTAssertGreaterThan(item.rect.width, 0)
            XCTAssertGreaterThan(item.rect.height, 0)
            // Bản dịch nằm gọn trong khung nền của nó
            XCTAssertLessThanOrEqual(item.textHeight, item.rect.height - 2 * item.padding + 0.5, "khối \(index)")
        }
        return rendered
    }

    private func fakeRun(_ name: String) async throws -> (run: Fixtures.Run, outcome: TranslationOutcome, translator: RecordingTranslator) {
        let run = try Fixtures.run(name)
        let translator = RecordingTranslator()
        translator.reply = { "Bản dịch của: \($0)" }
        let outcome = try await TranslationPipeline.run(
            ocr: run.result.blocks, unreadable: run.result.unreadable, source: Languages.auto, target: "vi",
            detector: NLLanguageDetector(), translator: translator)
        TestReport.write("pipeline-\(name)-fake.txt", lines: Fixtures.describe(outcome))
        XCTAssertEqual(outcome.status, .ok, name)
        XCTAssertEqual(translator.calls, 1)
        // Mọi đoạn gửi đi đều có bản dịch khác bản gốc nên đều được vẽ
        XCTAssertEqual(outcome.blocks.count, translator.texts.count, name)
        XCTAssertEqual(outcome.todoCount, translator.texts.count, name)
        XCTAssertEqual(outcome.failedCount, 0)
        XCTAssertNil(outcome.message)
        return (run, outcome, translator)
    }

    func testEndToEndChineseTableWithFakeTranslator() async throws {
        let (run, outcome, translator) = try await fakeRun(Fixtures.chineseTable)
        // Từng ô chữ Hán là một đơn vị dịch riêng, nguồn là tiếng Trung
        let words = Fixtures.chineseWords
        let hanUnits = outcome.units.filter { OcrMerger.hasCjkLetter($0.original) }
        let sentWords = words.filter { translator.texts.contains($0) }
        XCTAssertGreaterThanOrEqual(sentWords.count, 11, "\(translator.texts)")
        for unit in hanUnits {
            XCTAssertEqual(unit.lang, "zh", unit.original)
            XCTAssertEqual(unit.action, .translate(sl: "zh-CN"), unit.original)
            XCTAssertEqual(unit.translated, "Bản dịch của: \(unit.original)")
        }
        for (text, source) in zip(translator.texts, translator.sources) where OcrMerger.hasCjkLetter(text) {
            XCTAssertEqual(source, "zh-CN", text)
        }
        // Chữ tiếng Việt đã ở ngôn ngữ đích: không gửi đi dịch, không vẽ đè
        for cell in vietnameseCells {
            let unit = try XCTUnwrap(outcome.units.first { $0.original == cell }, "thiếu ô \"\(cell)\"")
            XCTAssertEqual(unit.lang, "vi", cell)
            XCTAssertEqual(unit.action, .skipTarget, cell)
            XCTAssertNil(unit.translated, cell)
            XCTAssertFalse(translator.texts.contains(cell), cell)
        }
        let vietnameseOnly = Set("ăđơưĂĐƠƯ")
        let sentOther = translator.texts.filter { !OcrMerger.hasCjkLetter($0) }
        XCTAssertLessThanOrEqual(sentOther.count, 2, "ngoài chữ Hán chỉ còn ô phiên âm đọc sai: \(sentOther)")
        for text in sentOther {
            XCTAssertFalse(text.contains { vietnameseOnly.contains($0) || (0x1EA0...0x1EF9).contains($0.code) },
                           "chữ tiếng Việt bị gửi đi dịch: \(text)")
        }
        // Mỗi ô chữ Hán có một khối vẽ, nằm trong cột chữ Hán
        let rendered = try render(outcome, on: run, name: "overlay-\(Fixtures.chineseTable)-fake.jpeg")
        let hanDrawn = outcome.blocks.indices.filter { OcrMerger.hasCjkLetter(outcome.blocks[$0].original) }
        XCTAssertEqual(hanDrawn.count, hanUnits.count)
        XCTAssertGreaterThanOrEqual(hanDrawn.count, 11)
        for i in hanDrawn {
            let frame = rendered.laid[i].rect
            XCTAssertGreaterThanOrEqual(frame.minX, 150, "\(outcome.blocks[i].original) \(frame)")
            XCTAssertLessThanOrEqual(frame.maxX, 440, "\(outcome.blocks[i].original) \(frame)")
        }
    }

    func testEndToEndRussianTextWithFakeTranslator() async throws {
        let (run, outcome, translator) = try await fakeRun(Fixtures.russianText)
        // Ba đoạn chữ Nga được gửi đi với nguồn "ru"; tiêu đề IN HOA gửi ở dạng chữ thường
        let russianSent = zip(translator.texts, translator.sources).filter { pair in pair.0.contains { $0.isCyrillic } }
        XCTAssertEqual(russianSent.count, 3, "\(translator.texts)")
        XCTAssertTrue(russianSent.allSatisfy { $0.1 == "ru" }, "\(translator.sources)")
        XCTAssertTrue(translator.texts.contains { $0.hasPrefix("Она позвонила сопернице прямо перед свадьбой") }, "\(translator.texts)")
        XCTAssertLessThanOrEqual(translator.texts.count, 4, "\(translator.texts)")
        let drawn = outcome.blocks.filter { b in b.original.contains { $0.isCyrillic } }.sorted { $0.rect.minY < $1.rect.minY }
        XCTAssertEqual(drawn.count, 3)
        guard drawn.count == 3 else { return }
        // Bản dịch của tiêu đề được in hoa lại
        XCTAssertEqual(drawn[0].translated, drawn[0].translated.uppercased())
        XCTAssertTrue(drawn[0].translated.hasPrefix("BẢN DỊCH CỦA: ОНА ПОЗВОНИЛА"), drawn[0].translated)
        XCTAssertEqual(drawn[0].lines, 3)
        XCTAssertTrue(drawn[1].translated.hasPrefix("Bản dịch của: Николай Губенко"), drawn[1].translated)
        XCTAssertTrue(drawn[2].translated.hasPrefix("Bản dịch của: ПОСТАВЬТЕ ЛАЙК, если ВЫ считаете"), drawn[2].translated)
        // Ba khung nền xếp từ trên xuống, không khung nào che chữ của khung khác
        let rendered = try render(outcome, on: run, name: "overlay-\(Fixtures.russianText)-fake.jpeg")
        let frames = outcome.blocks.indices
            .filter { i in outcome.blocks[i].original.contains { $0.isCyrillic } }
            .map { rendered.laid[$0].rect }
            .sorted { $0.minY < $1.minY }
        XCTAssertLessThanOrEqual(frames[0].maxY, frames[1].minY + 0.5, "\(frames)")
        XCTAssertLessThanOrEqual(frames[1].maxY, frames[2].minY + 0.5, "\(frames)")
    }

    /// Gọi Google Dịch thật để có ảnh bản dịch thật; tự bỏ qua khi mạng lỗi hoặc bị giới hạn.
    func testEndToEndWithGoogleTranslate() async throws {
        for name in [Fixtures.chineseTable, Fixtures.russianText] {
            let run = try Fixtures.run(name)
            let outcome: TranslationOutcome
            do {
                outcome = try await TranslationPipeline.run(
                    ocr: run.result.blocks, unreadable: run.result.unreadable, source: Languages.auto, target: "vi",
                    detector: NLLanguageDetector(), translator: GoogleTranslator())
            } catch {
                throw XCTSkip("Không gọi được Google Dịch: \(error)")
            }
            TestReport.write("pipeline-\(name)-live.txt", lines: Fixtures.describe(outcome))
            if outcome.status == .failed || outcome.failedCount > 0 {
                throw XCTSkip("Google Dịch không trả lời đủ: \(outcome.message ?? "")")
            }
            XCTAssertEqual(outcome.status, .ok, name)
            _ = try render(outcome, on: run, name: "overlay-\(name)-live.jpeg")
        }
    }
}
