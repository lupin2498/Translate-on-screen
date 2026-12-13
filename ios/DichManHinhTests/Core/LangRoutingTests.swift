import XCTest
@testable import DichManHinh

final class LangRoutingTests: XCTestCase {
    private typealias Action = LangRouting.Action


    func testMixedVietnameseChineseScreen() {
        // Màn hình video học tiếng Trung: chữ Hán phải dịch từ tiếng Trung, tiếng Việt bỏ qua
        XCTAssertEqual(Action.translate(sl: "zh-CN"), LangRouting.decide(detected: "zh", source: "auto", target: "vi"))
        XCTAssertEqual(Action.skipTarget, LangRouting.decide(detected: "vi", source: "auto", target: "vi"))
        XCTAssertEqual(Action.skipRomanized, LangRouting.decide(detected: "zh-Latn", source: "auto", target: "vi"))
        XCTAssertEqual(Action.translate(sl: "auto"), LangRouting.decide(detected: "und", source: "auto", target: "vi"))
    }

    func testFixedSourceLanguage() {
        XCTAssertEqual(Action.translate(sl: "fr"), LangRouting.decide(detected: "fr", source: "fr", target: "vi"))
        XCTAssertEqual(Action.translate(sl: "fr"), LangRouting.decide(detected: "und", source: "fr", target: "vi"))
        // Nguồn đặt là tiếng Pháp nhưng đoạn chữ là tiếng Nga: dịch từ tiếng Nga
        XCTAssertEqual(Action.translate(sl: "ru"), LangRouting.decide(detected: "ru", source: "fr", target: "vi"))
        XCTAssertEqual(Action.skipTarget, LangRouting.decide(detected: "vi", source: "fr", target: "vi"))
    }

    func testCodeMapping() {
        XCTAssertEqual(Action.translate(sl: "iw"), LangRouting.decide(detected: "he", source: "auto", target: "vi"))
        XCTAssertEqual(Action.translate(sl: "jw"), LangRouting.decide(detected: "jv", source: "auto", target: "vi"))
        XCTAssertEqual(Action.skipTarget, LangRouting.decide(detected: "zh", source: "auto", target: "zh-TW"))
        XCTAssertEqual(Action.translate(sl: "auto"), LangRouting.decide(detected: "xx", source: "auto", target: "vi"))
        XCTAssertEqual("ja", LangRouting.scriptLanguage("日本語を勉強します"))
        XCTAssertEqual("ko", LangRouting.scriptLanguage("안녕하세요"))
        XCTAssertEqual("zh", LangRouting.scriptLanguage("謝謝"))
        XCTAssertNil(LangRouting.scriptLanguage("Xin chào"))
        // Ký tự Hán lạc trong chữ rác (OCR chữ Nga) không biến cả dòng thành tiếng Trung
        XCTAssertNil(LangRouting.scriptLanguage("pa3Aanc月 3BOHOK. KaHHa 5onoroBa, ApyKMBEa月 C"))
        XCTAssertEqual("zh", LangRouting.scriptLanguage("1 。好的"))
    }
}
