import XCTest
@testable import DichManHinh
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class TranslationPipelineTests: XCTestCase {
    private func block(_ text: String, _ left: Int, _ top: Int, w: Int = 300, h: Int = 40, lines: Int = 1) -> OcrBlock {
        OcrBlock(text: text, rect: CGRect(x: left, y: top, width: w, height: h), lines: lines)
    }

    private func run(
        _ blocks: [OcrBlock], _ translator: Translator, source: String = "auto", target: String = "vi",
        unreadable: Bool = false
    ) async throws -> TranslationOutcome {
        try await TranslationPipeline.run(
            ocr: blocks, unreadable: unreadable, source: source, target: target,
            detector: ScriptDetector(), translator: translator
        )
    }

    /// Màn hình trộn tiếng Trung + tiếng Việt + tiếng Nga + tiếng Anh: mỗi đoạn đi theo ngôn ngữ của nó.
    func testMixedScreenIsRoutedPerParagraph() async throws {
        let tr = RecordingTranslator()
        let blocks = [
            block("不 是", 200, 100),
            block("pú sư", 450, 100),
            block("Không phải", 700, 100),
            block("ОНА ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО ПЕРЕД СВАДЬБОЙ", 100, 300, w: 800),
            block("Thank you very much", 100, 500),
            block("9:41 • 40%", 100, 20),
        ]
        let out = try await run(blocks, tr)
        XCTAssertEqual(1, tr.calls)
        XCTAssertEqual(["不是", "Она позвонила сопернице прямо перед свадьбой", "Thank you very much"], tr.texts)
        XCTAssertEqual(["zh-CN", "ru", "en"], tr.sources)
        XCTAssertEqual("vi", tr.target)
        XCTAssertEqual(.ok, out.status)
        XCTAssertNil(out.message)
        XCTAssertEqual(
            ["VI(不是)", "VI(ОНА ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО ПЕРЕД СВАДЬБОЙ)", "VI(Thank you very much)"],
            out.blocks.map { $0.translated }
        )
        XCTAssertEqual(["不是", "ОНА ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО ПЕРЕД СВАДЬБОЙ", "Thank you very much"], out.blocks.map { $0.original })
        XCTAssertEqual(CGRect(x: 200, y: 100, width: 300, height: 40), out.blocks[0].rect)
        // "9:41 • 40%" không đáng dịch nên không thành đoạn; tiếng Việt bị bỏ qua
        XCTAssertEqual(5, out.units.count)
        XCTAssertEqual(
            ["translate:zh-CN", "skip-target", "skip-target", "translate:ru", "translate:en"],
            out.units.map { $0.action.name }
        )
        XCTAssertEqual(3, out.todoCount)
        XCTAssertEqual(0, out.failedCount)
    }

    func testNoTextAndUnreadable() async throws {
        let tr = RecordingTranslator()
        let empty = try await run([], tr)
        XCTAssertEqual(.noText, empty.status)
        XCTAssertEqual(L10n.noText, empty.message)
        let symbols = try await run([block("12:30", 0, 0), block("•", 50, 0)], tr)
        XCTAssertEqual(.noText, symbols.status)
        let garbage = try await run([], tr, unreadable: true)
        XCTAssertEqual(L10n.unreadableText, garbage.message)
        XCTAssertEqual(0, tr.calls)
    }

    func testEverythingAlreadyInTargetLanguage() async throws {
        let tr = RecordingTranslator()
        let out = try await run([block("Trang chủ", 0, 0), block("Xin chào các bạn", 0, 100)], tr)
        XCTAssertEqual(.nothingToTranslate, out.status)
        XCTAssertEqual("Đọc được 2 đoạn chữ nhưng đều là \(Languages.name(of: "vi")) hoặc không cần dịch", out.message)
        XCTAssertTrue(out.blocks.isEmpty)
        XCTAssertEqual(0, tr.calls, "không gửi gì đi dịch")
    }

    func testRateLimitMessage() async throws {
        let tr = RecordingTranslator()
        tr.error = TranslateError(message: "Google Translate HTTP 429", rateLimited: true, status: 429)
        let out = try await run([block("Thank you very much", 0, 0)], tr)
        XCTAssertEqual(.failed, out.status)
        XCTAssertEqual(L10n.rateLimited, out.message)
        XCTAssertEqual(1, out.failedCount)
    }

    func testNetworkErrorMessage() async throws {
        let tr = RecordingTranslator()
        tr.error = URLError(.notConnectedToInternet)
        let out = try await run([block("Thank you very much", 0, 0)], tr)
        XCTAssertEqual(.failed, out.status)
        XCTAssertEqual(L10n.networkError, out.message)
        tr.error = TranslateError(message: "Google Translate HTTP 500", status: 500)
        let server = try await run([block("Thank you very much", 0, 0)], tr)
        XCTAssertEqual(L10n.networkError, server.message)
    }

    func testPartialFailureStillShowsTheRest() async throws {
        let tr = RecordingTranslator()
        tr.reply = { $0.hasPrefix("Thank") ? nil : "Chào buổi sáng" }
        let out = try await run([block("Thank you very much", 0, 0), block("Good morning everyone", 0, 100)], tr)
        XCTAssertEqual(.ok, out.status)
        XCTAssertEqual(["Chào buổi sáng"], out.blocks.map { $0.translated })
        XCTAssertEqual(L10n.partialFailed(1, 2), out.message)
        XCTAssertEqual("1/2 đoạn chưa dịch được (lỗi mạng hoặc Google tạm giới hạn)", out.message)
    }

    /// Bản dịch giống hệt bản gốc (tên riêng, số) thì không vẽ đè.
    func testUnchangedTranslationIsNotShown() async throws {
        let tr = RecordingTranslator()
        tr.reply = { $0 == "iPhone Pro Max" ? "iPhone  Pro max." : "Chào buổi sáng" }
        let out = try await run([block("iPhone Pro Max", 0, 0), block("Good morning everyone", 0, 100)], tr)
        XCTAssertEqual(["Chào buổi sáng"], out.blocks.map { $0.translated })
        XCTAssertNil(out.message)
        tr.reply = { $0 }
        let same = try await run([block("iPhone Pro Max", 0, 0)], tr)
        XCTAssertEqual(.nothingToTranslate, same.status)
        XCTAssertTrue(TranslationPipeline.sameText("Hello, World!", "hello world"))
        XCTAssertFalse(TranslationPipeline.sameText("Hello", "Xin chào"))
    }

    /// Thanh điều hướng đã Việt hoá: "Shorts" là tên riêng, không gửi đi dịch.
    func testProperNameLabelIsKept() async throws {
        let tr = RecordingTranslator()
        let blocks = [
            block("Trang chủ", 40, 2300, w: 180), block("Shorts", 280, 2302, w: 120),
            block("Kênh đăng ký", 620, 2300, w: 240), block("Bạn", 940, 2301, w: 60),
            block("The weather is beautiful today", 100, 600, w: 700),
        ]
        let out = try await run(blocks, tr)
        XCTAssertEqual(["The weather is beautiful today"], tr.texts)
        XCTAssertEqual("skip-label", out.units[1].action.name)
        XCTAssertEqual(1, out.blocks.count)
    }

    func testFixedSourceLanguage() async throws {
        let tr = RecordingTranslator()
        _ = try await run([block("Bonjour tout le monde", 0, 0), block("OK", 0, 100)], tr, source: "fr")
        // Bộ nhận diện giả coi chữ La-tinh là "en": khác nguồn đã chọn nên dịch từ ngôn ngữ nhận diện được;
        // đoạn không xác định được ("OK") thì dùng nguồn đã chọn.
        XCTAssertEqual(["en", "fr"], tr.sources)
    }

    func testCancellationIsPropagated() async {
        let tr = RecordingTranslator()
        tr.error = CancellationError()
        do {
            _ = try await run([block("Thank you very much", 0, 0)], tr)
            XCTFail("phải ném CancellationError")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
    }
}
