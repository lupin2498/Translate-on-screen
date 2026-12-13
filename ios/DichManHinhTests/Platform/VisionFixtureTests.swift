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

    func testRussianVideoTextIsReadAsCyrillic() throws {
        let run = try Fixtures.run(Fixtures.russianText)
        let blocks = run.result.blocks
        let all = blocks.map { $0.text }.joined(separator: "\n")

        let headline = try XCTUnwrap(blocks.first { $0.text.contains("ОНА ПОЗВОНИЛА СОПЕРНИЦЕ") }, "không thấy tiêu đề: \(all)")
        XCTAssertTrue(headline.text.contains("ОНА ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО ПЕРЕД СВАДЬБОЙ"), headline.text)
        XCTAssertTrue(headline.text.contains("И ЖИЗНЬ ИЗМЕНИЛАСЬ НА 57 ЛЕТ"), headline.text)

        let body = try XCTUnwrap(blocks.first { $0.text.contains("Николай Губенко") }, "không thấy thân bài: \(all)")
        XCTAssertTrue(body.text.contains(
            "Николай Губенко готовился жениться на актрисе Марианне Вертинской. Заявление подали, "
                + "свидетелем должен был стать сам Владимир Высоцкий."), body.text)
        XCTAssertTrue(body.text.contains("Свадьба сорвалась. Так начался роман, который продлился пятьдесят семь лет."), body.text)
        XCTAssertTrue(body.text.contains("мечтавший об актёрстве, стал последним министром культуры СССР."), body.text)
        XCTAssertTrue(all.contains("настоящую любовь стоит отстаивать, даже когда кажется, что уже слишком поздно."), all)

        // Chữ Kirin thật, không phải chữ La-tinh trông giống
        let cyrillic = letters(all).filter { $0.isCyrillic }.count
        XCTAssertGreaterThanOrEqual(Double(cyrillic), 0.97 * Double(letters(all).count), all)
        XCTAssertEqual(NLLanguageDetector().detect(body.text), "ru")
        XCTAssertEqual(NLLanguageDetector().detect(TextPrep.toSentenceCase(headline.text)), "ru")
    }

    // MARK: - Bảng từ tiếng Trung

    func testChineseTableCellsAreRead() throws {
        let run = try Fixtures.run(Fixtures.chineseTable)
        let blocks = run.result.blocks
        let all = blocks.map { $0.text }.joined(separator: "\n")
        let cleaned = blocks.map { TextPrep.clean($0.text) }
        let found = Fixtures.chineseWords.filter { cleaned.contains($0) }
        let missing = Fixtures.chineseWords.filter { !cleaned.contains($0) }
        TestReport.write("ocr-\(Fixtures.chineseTable)-words.txt", lines: [
            "đọc đúng \(found.count)/\(Fixtures.chineseWords.count) ô chữ Hán thành khối riêng: \(found.joined(separator: " "))",
            "thiếu: \(missing.joined(separator: " "))",
        ])
        XCTAssertGreaterThanOrEqual(found.count, 1, all)
        // Các ô tiếng Việt được đọc có dấu
        XCTAssertTrue(all.contains("Vâng"), all)
        XCTAssertTrue(all.contains("Không có"), all)
        XCTAssertTrue(all.contains("Từ cơ bản hay dùng"), all)
    }

    // MARK: - Trọn tuyến

    private func render(_ outcome: TranslationOutcome, on run: Fixtures.Run, name: String) throws {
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
        }
    }

    func testEndToEndWithFakeTranslator() async throws {
        for name in [Fixtures.chineseTable, Fixtures.russianText] {
            let run = try Fixtures.run(name)
            let translator = RecordingTranslator()
            translator.reply = { "Bản dịch của: \($0)" }
            let outcome = try await TranslationPipeline.run(
                ocr: run.result.blocks, unreadable: run.result.unreadable, source: Languages.auto, target: "vi",
                detector: NLLanguageDetector(), translator: translator)
            TestReport.write("pipeline-\(name)-fake.txt", lines: Fixtures.describe(outcome))
            XCTAssertEqual(outcome.status, .ok, name)
            XCTAssertEqual(translator.calls, 1)
            XCTAssertFalse(translator.texts.isEmpty, name)
            // Mọi đoạn gửi đi đều có bản dịch khác bản gốc nên đều được vẽ
            XCTAssertEqual(outcome.blocks.count, translator.texts.count, name)
            XCTAssertEqual(outcome.failedCount, 0)
            XCTAssertNil(outcome.message)
            try render(outcome, on: run, name: "overlay-\(name)-fake.jpeg")
        }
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
            try render(outcome, on: run, name: "overlay-\(name)-live.jpeg")
        }
    }
}
