import XCTest
@testable import DichManHinh

final class TextPrepTests: XCTestCase {

    func testSpacesBetweenHanAreRemoved() {
        // "不 是" bị Google dịch thành "không, nó đấy"; "不是" mới là "không phải"
        XCTAssertEqual("不是", TextPrep.clean("不 是"))
        XCTAssertEqual("1。好的", TextPrep.clean("1。 好的"))
        XCTAssertEqual("ありがとうございます", TextPrep.clean("ありがとう ございます"))
        XCTAssertEqual("好的 OK", TextPrep.clean("好的 OK"))
        // Tiếng Hàn có dấu cách giữa các từ: giữ nguyên
        XCTAssertEqual("안녕 하세요", TextPrep.clean("안녕 하세요"))
    }

    func testMixedScriptLookalikesAreFixed() {
        // ML Kit đọc vài chữ Kirin thành chữ La-tinh giống hệt (p, e, a): máy dịch không nhận ra từ
        XCTAssertEqual("Привет, как дела?", TextPrep.clean("Пpивeт, кaк дeлa?"))
        XCTAssertEqual("СЕГОДНЯ", TextPrep.fixMixedScript("СЕГOДНЯ"))
        // Chữ Kirin lẫn vào từ La-tinh
        XCTAssertEqual("Hello world", TextPrep.fixMixedScript("Hеllo wоrld"))
        // Từ thuần một bộ chữ, hoặc chữ lẫn không có cặp giống hệt: giữ nguyên
        XCTAssertEqual("Привет Mike, iPhone 15", TextPrep.fixMixedScript("Привет Mike, iPhone 15"))
        XCTAssertEqual("Пrивет", TextPrep.fixMixedScript("Пrивет"))
        XCTAssertEqual("Москва", TextPrep.fixMixedScript("Москва"))
    }

    func testRussianVideoNoiseIsRemoved() {
        // Chữ Tesseract đọc từ video tiếng Nga (viền chữ, khuôn mặt bị đọc thành ký tự)
        XCTAssertEqual(
            "ОНА ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО ПЕРЕД СВАДЬБОЙ —И",
            TextPrep.clean("ОНА\\` ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО).ПЕРЕД СВАДЬБОЙ —И")
        )
        XCTAssertEqual("Жанна Болотова, дружившая", TextPrep.clean("Жанна © Болотова, дружившая"))
        XCTAssertEqual("позвонила сопернице и произнесла", TextPrep.clean("позвонила сопернице и//)1 произнесла"))
        XCTAssertEqual("слишком поздно.", TextPrep.clean("слишком поздно)."))
    }

    func testLegitimateTextIsKept() {
        let keep = [
            "Xin chào (tiếng Việt)",
            "1) Mở ứng dụng 2) Chọn ngôn ngữ",
            "a) b) c)",
            "Cảm ơn :)",
            "https://example.com/a/b",
            "km/h và 50/50",
            "© 2024 Google",
            "C:\\Users\\Public",
            "TCP/IP and/or UDP",
            "Hello | World",
            "Brand™ Name",
            "[OK] {x}",
            "MP3 A4 H2O",
        ]
        for s in keep { XCTAssertEqual(s, TextPrep.clean(s)) }
    }

    func testAllCapsDetection() {
        XCTAssertTrue(TextPrep.isAllCaps("ОНА ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО ПЕРЕД СВАДЬБОЙ"))
        XCTAssertTrue(TextPrep.isAllCaps("BREAKING NEWS TODAY"))
        XCTAssertFalse(TextPrep.isAllCaps("Breaking news today"))
        XCTAssertFalse(TextPrep.isAllCaps("NASA")) // một từ: có thể là tên viết tắt
        XCTAssertFalse(TextPrep.isAllCaps("OK GO")) // quá ít chữ
        XCTAssertFalse(TextPrep.isAllCaps("好的 不是"))
        XCTAssertFalse(TextPrep.isAllCaps("The USA and the UK are allies"))
    }

    func testSentenceCase() {
        XCTAssertEqual(
            "Она позвонила сопернице прямо перед свадьбой — и",
            TextPrep.toSentenceCase("ОНА ПОЗВОНИЛА СОПЕРНИЦЕ ПРЯМО ПЕРЕД СВАДЬБОЙ — И")
        )
        XCTAssertEqual("Big sale. Buy now! Only 3.5 kg", TextPrep.toSentenceCase("BIG SALE. BUY NOW! ONLY 3.5 KG"))
    }
}
