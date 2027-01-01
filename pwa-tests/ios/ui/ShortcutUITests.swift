import XCTest

/// Làm đúng các bước trong hướng dẫn cài Phím tắt, trên giao diện tiếng Việt, rồi chạy Phím tắt vừa tạo.
/// Mỗi bước lưu một ảnh và cây giao diện vào OUT_DIR để đối chiếu với hướng dẫn.
final class ShortcutUITests: XCTestCase {
    private let env = ProcessInfo.processInfo.environment
    private lazy var out = env["OUT_DIR"] ?? "/tmp/phimtat"
    private lazy var page = env["PAGE_URL"] ?? "http://localhost:8123/#"
    private let app = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    private let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var step = 0

    override func setUp() { continueAfterFailure = true }

    private func log(_ text: String) {
        let line = text + "\n"
        let path = out + "/steps.log"
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(Data(line.utf8)); h.closeFile() }
        else { try? line.write(toFile: path, atomically: true, encoding: .utf8) }
    }

    private func note(_ name: String, tree: Bool = true) {
        step += 1
        let tag = String(format: "%02d-%@", step, name)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(out)/\(tag).png"))
        if tree { try? app.debugDescription.write(toFile: "\(out)/\(tag).txt", atomically: true, encoding: .utf8) }
        log("[\(tag)]")
    }

    private func find(_ label: String, contains: Bool = false, in root: XCUIApplication? = nil, timeout: TimeInterval = 6, last: Bool = false) -> XCUIElement? {
        let p = NSPredicate(format: contains ? "label CONTAINS[c] %@ OR placeholderValue CONTAINS[c] %@ OR value CONTAINS[c] %@"
                                             : "label ==[c] %@ OR placeholderValue ==[c] %@ OR value ==[c] %@", label, label, label)
        let end = Date().addingTimeInterval(timeout)
        repeat {
            let all = (root ?? app).descendants(matching: .any).matching(p).allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
            if let e = last ? all.last : all.first { return e }
            usleep(300_000)
        } while Date() < end
        return nil
    }

    @discardableResult
    private func tap(_ labels: [String], contains: Bool = false, timeout: TimeInterval = 6, last: Bool = false) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            for l in labels {
                if let e = find(l, contains: contains, timeout: 0.1, last: last) { e.tap(); log("chạm “\(l)”"); return true }
            }
            usleep(300_000)
        } while Date() < end
        log("KHÔNG THẤY \(labels)")
        return false
    }

    private func addAction(_ name: String, search: String) {
        if !tap(["Tìm kiếm tác vụ", "Tìm kiếm ứng dụng và tác vụ"], contains: true, timeout: 8, last: true) { note("khong-thay-o-tim") }
        sleep(1)
        let field = app.searchFields.allElementsBoundByIndex.last(where: { $0.isHittable }) ?? app.textFields.allElementsBoundByIndex.last(where: { $0.isHittable })
        if let f = field { f.tap(); f.typeText(search) } else { app.typeText(search) }
        sleep(2)
        note("tim-\(step)")
        if !tap([name], timeout: 5, last: true) { tap([name], contains: true, timeout: 3, last: true) }
        sleep(2)
        note("da-them-\(step)")
    }

    /// Chạy các Phím tắt có sẵn (RUN="tên|tên"), bấm đồng ý ở hộp hỏi quyền lần đầu.
    func testChayPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let agree = ["Always Allow", "Luôn cho phép", "Allow", "Cho phép"]
        let hosts = [board, app, XCUIApplication(bundleIdentifier: "com.apple.ShortcutsUI")]
        for name in (env["RUN"] ?? "").split(separator: "|").map(String.init) {
            guard #available(iOS 16.4, *) else { return }
            let query = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
            log("== chạy \(name) \(Date())")
            XCUIDevice.shared.system.open(URL(string: "shortcuts://run-shortcut?name=\(query)")!)
            let end = Date().addingTimeInterval(Double(env["RUN_SECONDS"] ?? "") ?? 22)
            var seen = false
            var settled = false
            // Sau "Luôn cho phép" không còn hộp hỏi nào: thôi dò giao diện để không làm chậm Safari
            while Date() < end && !settled {
                for host in hosts where host.state != .notRunning && host.state != .unknown {
                    for label in agree {
                        let b = host.buttons[label].firstMatch
                        guard b.exists else { continue }
                        if !seen { note("hoi-quyen-\(name)", tree: false); seen = true }
                        b.tap()
                        log("bấm “\(label)” \(Date())")
                        if label == "Always Allow" || label == "Luôn cho phép" { settled = true }
                    }
                }
                usleep(400_000)
            }
            while Date() < end { usleep(200_000) }
            note("sau-khi-chay-\(name)", tree: false)
        }
    }

    func testTaoPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app.launch()
        sleep(4)
        tap(["Tiếp tục"], timeout: 3)
        note("mo-ung-dung")
        if !tap(["Tạo phím tắt", "Phím tắt mới", "Thêm"], timeout: 4) {
            if #available(iOS 16.4, *) { XCUIDevice.shared.system.open(URL(string: "shortcuts://create-shortcut")!) }
        }
        sleep(3)
        note("trinh-sua-trong")
        addAction("Chụp ảnh màn hình", search: "Chụp ảnh màn hình")
        addAction("Định cỡ lại hình ảnh", search: "Định cỡ lại")
        addAction("Chuyển đổi hình ảnh", search: "Chuyển đổi hình ảnh")
        addAction("Mã hóa Base64", search: "Base64")
        addAction("Văn bản", search: "Văn bản")
        addAction("Mở URL", search: "Mở URL")
        note("du-tac-vu")
        log("xong phần thêm tác vụ")
    }
}
