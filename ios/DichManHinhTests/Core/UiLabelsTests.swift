import XCTest
@testable import DichManHinh

final class UiLabelsTests: XCTestCase {
    private func item(
        _ text: String, _ left: Int, _ top: Int, _ target: Bool, h: Int = 40, lines: Int = 1
    ) -> UiLabels.Item {
        let rect = CGRect(x: left, y: top, width: text.utf16.count * 20, height: h)
        return UiLabels.Item(text: text, rect: rect, lines: lines, isTarget: target)
    }

    func testKnownFeatureNamesAreKept() {
        XCTAssertTrue(UiLabels.isKnownName("Shorts"))
        XCTAssertTrue(UiLabels.isKnownName("REELS"))
        XCTAssertTrue(UiLabels.isKnownName(" Messenger "))
        XCTAssertFalse(UiLabels.isKnownName("Files"), "từ thường của tiếng Anh vẫn phải dịch")
        XCTAssertFalse(UiLabels.isKnownName("shorts"), "động từ thường, không phải tên nút")
        XCTAssertFalse(UiLabels.isKnownName("Shorts are fun"))
        XCTAssertFalse(UiLabels.isKnownName("Home"))
    }

    /// Thanh điều hướng YouTube tiếng Việt: "Shorts" không được dịch thành "quần short".
    func testBrandLabelInLocalizedNavBarIsKept() {
        let items = [
            item("Trang chủ", 40, 2300, true),
            item("Shorts", 280, 2302, false),
            item("Kênh đăng ký", 620, 2300, true),
            item("Bạn", 940, 2301, true),
            item("The weather is beautiful today", 100, 600, false),
        ]
        XCTAssertEqual([1], UiLabels.keep(items))
    }

    /// Tên riêng chưa có trong danh sách vẫn được giữ khi cả hàng nhãn đã Việt hoá.
    func testUnknownCapitalizedNameInLocalizedRowIsKept() {
        let items = [
            item("Trang chủ", 40, 100, true),
            item("Lotus", 300, 100, false),
            item("Tin nhắn", 560, 100, true),
        ]
        XCTAssertEqual([1], UiLabels.keep(items))
    }

    /// Màn hình tiếng nước ngoài: hàng nhãn toàn tiếng Anh thì vẫn dịch bình thường.
    func testForeignRowIsStillTranslated() {
        let items = [
            item("Home", 40, 100, false),
            item("Search", 300, 100, false),
            item("Library", 560, 100, false),
        ]
        XCTAssertTrue(UiLabels.keep(items).isEmpty)
    }

    /// Chỉ có một nhãn tiếng Việt bên cạnh: chưa đủ bằng chứng, vẫn dịch.
    func testOneTargetSiblingIsNotEnough() {
        let items = [item("Trang chủ", 40, 100, true), item("Search", 300, 100, false)]
        XCTAssertTrue(UiLabels.keep(items).isEmpty)
    }

    /// Hàng có câu chữ nước ngoài khác thì không coi là thanh điều hướng đã Việt hoá.
    func testRowWithForeignPhraseIsStillTranslated() {
        let items = [
            item("Trang chủ", 40, 100, true),
            item("Search", 300, 100, false),
            item("Tin nhắn", 560, 100, true),
            item("latest news", 800, 100, false),
        ]
        XCTAssertTrue(UiLabels.keep(items).isEmpty)
    }

    /// Từ thường viết thường, cụm nhiều từ, đoạn nhiều dòng, nhãn khác hàng: không thuộc luật này.
    func testOnlySingleCapitalizedWordsOnTheSameRow() {
        let row = [item("Trang chủ", 40, 100, true), item("Tin nhắn", 560, 100, true)]
        XCTAssertTrue(UiLabels.keep(row + [item("search", 300, 100, false)]).isEmpty)
        XCTAssertTrue(UiLabels.keep(row + [item("Search more", 300, 100, false)]).isEmpty)
        XCTAssertTrue(UiLabels.keep(row + [item("Search", 300, 100, false, lines: 2)]).isEmpty)
        XCTAssertTrue(UiLabels.keep(row + [item("Search", 300, 400, false)]).isEmpty, "khác hàng")
        XCTAssertTrue(UiLabels.keep(row + [item("Search", 300, 80, false, h: 90)]).isEmpty, "cỡ chữ khác hẳn")
    }

    /// Tên quen thuộc đứng một mình (tiêu đề trang Shorts) được giữ dù không nằm trong hàng nhãn.
    func testKnownNameAloneIsKept() {
        let items = [item("Shorts", 40, 100, false), item("Xin chào các bạn", 40, 600, true)]
        XCTAssertEqual([0], UiLabels.keep(items))
    }
}
