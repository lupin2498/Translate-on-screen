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
        if tree {
            // Chỉ giữ những dòng có chữ người dùng thấy được
            let lines = app.debugDescription.components(separatedBy: "\n").filter { $0.contains("label: ") || $0.contains("value: ") }
            try? ("== \(tag)\n" + lines.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n") + "\n")
                .write(toFile: "\(out)/\(tag).txt", atomically: true, encoding: .utf8)
        }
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

    /// Chạm theo toạ độ: phần tử tìm theo thứ tự có thể đổi chỗ giữa lúc tìm và lúc chạm.
    private func tapPoint(_ x: CGFloat, _ y: CGFloat, in root: XCUIApplication? = nil) {
        (root ?? app).coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
    }

    private func tapCentre(_ e: XCUIElement) { let f = e.frame; tapPoint(f.midX, f.midY) }

    /// Gõ chữ. Chưa có con trỏ nhập thì chỉ ghi lại: gõ hụt làm dừng cả bài thử.
    @discardableResult
    private func enter(_ text: String) -> Bool {
        let focus = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == 1"))
        let end = Date().addingTimeInterval(8)
        while focus.count == 0 {
            if Date() > end { log("KHÔNG CÓ con trỏ để gõ “\(text.suffix(24))”"); return false }
            usleep(400_000)
        }
        app.typeText(text)
        return true
    }

    /// Bấm từng phím trên bàn phím số. Ô nhập trong tác vụ của iOS 26 không hiện ra với bài thử nên không gõ thẳng được.
    private func press(_ labels: [String]) -> Bool {
        for l in labels {
            let key = app.keys[l].firstMatch
            guard key.waitForExistence(timeout: 4) else { log("KHÔNG THẤY phím “\(l)”"); return false }
            tapCentre(key)
            usleep(250_000)
        }
        return true
    }

    /// Dán link đã chép (guide.sh chép sẵn vào máy): chạm vào con trỏ hoặc giữ lâu rồi bấm Dán.
    private func paste(_ x: CGFloat, _ y: CGFloat) -> Bool {
        for hold in [0.05, 1.2] {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).press(forDuration: hold)
            if let p = find("Dán", timeout: 4) { note("bang-dan", tree: false); tapCentre(p); log("bấm Dán"); sleep(2); return true }
        }
        note("khong-thay-dan")
        return false
    }

    /// Số tác vụ trong trình sửa: mỗi tác vụ có một nút xoá.
    private var actionCount: Int { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Xóa tác vụ")).count }

    /// Bước "tìm và thêm" trong hướng dẫn: gõ tên tác vụ vào ô tìm kiếm rồi chạm vào kết quả.
    /// Máy mô phỏng mới khởi động có khi vài phút sau mới liệt kê tác vụ.
    private func addAction(_ name: String) -> Bool {
        let before = actionCount
        let end = Date().addingTimeInterval(before == 0 ? 420 : 90)
        repeat {
            if search(name), actionCount > before { log("thêm “\(name)”"); note("da-them-\(name)", tree: false); return true }
            log("CHƯA THÊM ĐƯỢC “\(name)”")
        } while Date() < end
        note("chua-them-\(name)")
        return false
    }

    private func search(_ name: String) -> Bool {
        // Ô link của tác vụ URL tự bật bàn phím, che mất ô tìm kiếm
        closeKeyboard()
        // Ô tìm đang thu nhỏ là một hình có nhãn "Tìm kiếm"; iOS 26 là ô tìm thật
        guard let g = app.images.matching(identifier: "magnifyingglass").allElementsBoundByIndex.last, g.exists else { log("KHÔNG THẤY ô tìm kiếm"); return false }
        tapPoint(g.frame.maxX + 60, g.frame.midY)
        sleep(2)
        for label in ["Tiếp tục", "Xóa văn bản"] {
            let b = app.buttons[label].firstMatch
            if b.exists && b.isHittable { b.tap(); sleep(1) }
        }
        guard enter(name) else { return false }
        // Kết quả là mọi thứ mang đúng tên đó, trừ chính ô tìm kiếm
        let p = NSPredicate(format: "label ==[c] %@ AND elementType != %lu", name, XCUIElement.ElementType.searchField.rawValue)
        let end = Date().addingTimeInterval(12)
        var at: CGRect?
        repeat {
            sleep(1)
            at = app.descendants(matching: .any).matching(p).allElementsBoundByIndex.map { $0.frame }.first { $0.minY > 110 && $0.maxY < 520 && $0.width > 10 }
        } while at == nil && Date() < end
        note("tim-\(name)", tree: false)
        guard let f = at else { return false }
        tapPoint(f.midX, f.midY)
        sleep(3)
        return true
    }

    /// Khung của một tác vụ trong trình sửa, nhận theo phần đầu câu mô tả ("Mã hóa, …").
    private func action(_ start: String) -> CGRect? {
        app.otherElements.matching(NSPredicate(format: "label BEGINSWITH %@", start)).allElementsBoundByIndex.map { $0.frame }.first { $0.height > 20 }
    }

    /// Cuộn tới khi cả tác vụ nằm trong vùng nhìn thấy, không bị ô tìm kiếm che.
    private func reveal(_ start: String) -> CGRect? {
        for _ in 0..<8 {
            guard let f = action(start) else { app.swipeDown(); sleep(1); continue }
            if f.minY >= 110 && f.maxY <= 660 { return f }
            let (from, to): (CGFloat, CGFloat) = f.minY < 110 ? (0.35, 0.55) : (0.55, 0.35)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)))
            sleep(1)
        }
        log("KHÔNG CUỘN TỚI “\(start)”")
        return action(start)
    }

    /// Nút đóng bàn phím: iOS 18 là Xong, iOS 26 là dấu nhân (không phải nút Xong ở góc trên, nút đó đóng trình sửa).
    private func closeKeyboard() {
        let all = app.buttons.matching(NSPredicate(format: "label ==[c] %@ OR identifier == %@", "Xong", "xmark")).allElementsBoundByIndex.map { $0.frame }
        if let f = all.last(where: { $0.minY > 300 }) { tapPoint(f.midX, f.midY); log("đóng bàn phím"); sleep(1) }
    }

    /// Mở rộng hai tác vụ có mũi tên: Chất lượng của JPEG và Dấu xuống dòng của Base64.
    private func expandOptions() {
        if let f = reveal("Chuyển đổi ,") { tapPoint(f.minX + 0.277 * f.width, f.minY + 0.83 * f.height); sleep(2); note("mo-rong-jpeg") } else { log("KHÔNG THẤY tác vụ Chuyển đổi") }
        let slider = app.sliders.firstMatch
        if slider.exists { log("thanh trượt: \(slider.label) = \(slider.value ?? "")"); dragToMiddle(slider); note("chat-luong-giua", tree: false) } else { log("KHÔNG THẤY thanh Chất lượng") }
        if let f = reveal("Mã hóa,") { tapPoint(f.minX + 0.288 * f.width, f.minY + 0.83 * f.height); sleep(2); note("mo-rong-base64") } else { log("KHÔNG THẤY tác vụ Mã hóa") }
        if let b = find("Mỗi 76 ký tự", contains: true, timeout: 3) {
            tapCentre(b); sleep(2); note("chon-dau-xuong-dong")
            if let none = find("Không có", timeout: 4, last: true) { tapCentre(none); sleep(1); log("chọn Không có") } else { log("KHÔNG THẤY “Không có”") }
            note("da-chon-khong-co")
        } else { log("KHÔNG THẤY Mỗi 76 ký tự") }
    }

    private func dragToMiddle(_ slider: XCUIElement) {
        let before = "\(slider.value ?? "")"
        slider.adjust(toNormalizedSliderPosition: 0.5)
        sleep(1)
        if "\(slider.value ?? "")" == before {
            let f = slider.frame
            let now = (Double(before.filter { $0.isNumber }) ?? 75) / 100
            let root = app.coordinate(withNormalizedOffset: .zero)
            root.withOffset(CGVector(dx: f.minX + CGFloat(now) * f.width - 5, dy: f.midY))
                .press(forDuration: 0.05, thenDragTo: root.withOffset(CGVector(dx: f.midX, dy: f.midY)), withVelocity: .slow, thenHoldForDuration: 0.1)
            sleep(1)
        }
        log("kéo về giữa: \(slider.value ?? "")")
    }

    private func list(_ key: String) -> [String] { (env[key] ?? "").split(separator: "|").map(String.init) }
    private var runSeconds: Double { Double(env["RUN_SECONDS"] ?? "") ?? 22 }

    private func open(_ url: String) {
        if #available(iOS 16.4, *) { XCUIDevice.shared.system.open(URL(string: url)!) }
    }

    private func startShortcut(_ name: String) {
        log("== chạy \(name) \(Date())")
        open("shortcuts://run-shortcut?name=" + name.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)
    }

    /// Các nút đang hiện của một ứng dụng. Ứng dụng vừa bị tạm dừng thì trả về rỗng, không làm hỏng bài thử.
    private func buttons(in host: XCUIApplication) -> [(label: String, x: CGFloat, y: CGFloat)] {
        guard let root = try? host.snapshot() else { return [] }
        var queue: [XCUIElementSnapshot] = [root]
        var found: [(label: String, x: CGFloat, y: CGFloat)] = []
        while !queue.isEmpty {
            let e = queue.removeFirst()
            if e.elementType == .button && e.frame.width > 10 { found.append((label: e.label, x: e.frame.midX, y: e.frame.midY)) }
            queue.append(contentsOf: e.children)
        }
        return found
    }

    /// Các ứng dụng có thể đang giữ hộp hỏi hoặc bảng kết quả của Phím tắt.
    private var hosts: [XCUIApplication] {
        let sheet = XCUIApplication(bundleIdentifier: "com.apple.ShortcutsUI")
        return [board] + (sheet.state.rawValue >= XCUIApplication.State.runningBackground.rawValue ? [sheet] : [])
            + (app.state == .runningForeground ? [app] : [])
    }

    /// Bảng kết quả ("Hiển thị nội dung", Xem nhanh) nằm trên mọi ứng dụng tới khi bấm Xong.
    private func closePanel() {
        for host in hosts {
            let all = buttons(in: host)
            log("nút đang hiện: " + all.map { $0.label }.filter { !$0.isEmpty }.prefix(12).joined(separator: " · "))
            if let b = all.first(where: { ["Xong", "Done"].contains($0.label) }) { tapPoint(b.x, b.y, in: board); log("bấm “\(b.label)”"); sleep(2); return }
        }
    }

    /// Bấm đồng ý ở các hộp hỏi quyền hiện ra trong khoảng thời gian cho trước.
    private func agree(_ name: String, seconds: Double) {
        let always = ["Always Allow", "Luôn cho phép"], once = ["Allow", "Cho phép", "OK"]
        let end = Date().addingTimeInterval(seconds)
        var quiet = Date().addingTimeInterval(20)
        var seen = 0
        // Có thể hỏi vài lần liền (gửi ảnh, mở link, trả kết quả). Hết hộp hỏi thì thôi dò giao diện để không làm chậm Safari
        while Date() < end && Date() < quiet {
            for host in hosts {
                let all = buttons(in: host)
                guard let b = all.first(where: { always.contains($0.label) }) ?? all.first(where: { once.contains($0.label) }) else { continue }
                seen += 1
                note("hoi-quyen-\(name)-\(seen)", tree: false)
                tapPoint(b.x, b.y, in: board)
                log("bấm “\(b.label)” \(Date())")
                quiet = Date().addingTimeInterval(10)
                sleep(1)
                break
            }
            usleep(700_000)
        }
        while Date() < end { usleep(200_000) }
    }

    /// Chạy các Phím tắt có sẵn (RUN="tên|tên"), bấm đồng ý ở hộp hỏi quyền lần đầu.
    func testChayPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for name in list("RUN") {
            startShortcut(name)
            agree(name, seconds: runSeconds)
            note("sau-khi-chay-\(name)", tree: false)
            closePanel()
        }
    }

    /// Phím tắt (có chờ vài giây) chụp các màn hình mẫu đang mở trong Safari: SCREENS="ru_chat|zh_chat".
    func testManHinhMau() throws {
        for name in list("SCREENS") {
            startShortcut(env["WAITING"] ?? "Cho roi dich")
            sleep(2)
            open("http://localhost:8123/screens.html?\(name)")
            sleep(3)
            note("man-hinh-\(name)", tree: false)
            agree(name, seconds: runSeconds)
            note("da-dich-\(name)", tree: false)
        }
    }

    /// Mở một Phím tắt có sẵn trong trình sửa, mở rộng các tác vụ rồi chạm vào link: ảnh đối chiếu cho hướng dẫn.
    func testXemPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        open("shortcuts://open-shortcut?name=" + (env["OPEN"] ?? "Dịch màn hình").addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)
        sleep(8)
        note("trinh-sua")
        app.swipeUp()
        sleep(1)
        note("cuon-xuong", tree: false)
        if env["LOOK"] != nil { return }
        app.swipeDown()
        sleep(1)
        expandOptions()
        if let f = reveal("https://") { tapPoint(f.minX + 0.5 * f.width, f.minY + 0.2 * f.height); sleep(3); note("sua-link") } else { log("KHÔNG THẤY link") }
    }

    /// Làm đúng hướng dẫn từ đầu tới cuối.
    func testTaoPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        // launch() tắt ứng dụng rồi mở lại, máy mô phỏng đang bận thì quá giờ; guide.sh đã mở sẵn
        app.activate()
        _ = app.wait(for: .runningForeground, timeout: 60)
        sleep(5)
        // Lượt trước dừng giữa chừng thì trình sửa còn mở
        if app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Menu Tác vụ")).count > 0 { tap(["Quay lại"], timeout: 3); sleep(2) }
        note("mo-ung-dung")
        tap(["Tạo phím tắt", "Phím tắt mới", "Thêm"], timeout: 5)
        sleep(3)
        note("trinh-sua-trong")
        for name in ["Chụp ảnh màn hình", "Định cỡ lại hình ảnh", "Chuyển đổi hình ảnh", "Mã hóa Base64", "URL", env["LAST"] ?? "Mở URL"] {
            if !addAction(name) { return XCTFail("không thêm được \(name)") }
        }
        note("du-tac-vu")

        // Chiều rộng: chạm 640, xoá, gõ 828
        if let f = reveal("Định cỡ lại ,") {
            tapPoint(f.minX + 0.11 * f.width, f.minY + 0.83 * f.height)
            sleep(2)
            note("sua-chieu-rong")
            if press(["Xóa", "Xóa", "Xóa", "Xóa", "8", "2", "8"]) { log("gõ 828") }
            sleep(1)
            closeKeyboard()
            note("da-sua-chieu-rong", tree: false)
        } else { log("KHÔNG THẤY tác vụ Định cỡ lại") }

        expandOptions()

        // Link và biến: chạm ô link, dán, rồi chọn biến ở thanh trên bàn phím
        if let f = reveal("URL") {
            note("truoc-khi-dan-link")
            tapPoint(f.minX + 0.3 * f.width, f.midY)
            sleep(2)
            note("o-link")
            let now = action("URL") ?? f
            if !paste(now.minX + 0.3 * now.width, now.midY) { enter(page) }
            note("da-dan-link")
            log(find(page, contains: true, timeout: 3) == nil ? "CHƯA THẤY link trong ô" : "link đã vào ô")
            if find("Đã mã hóa Base64", timeout: 2) == nil {
                if let v = find("Chọn biến", timeout: 4) { tapCentre(v); log("chạm “\(v.label)”") } else { log("KHÔNG THẤY Chọn biến") }
                sleep(3)
                note("chon-bien")
            }
            if let v = find("Đã mã hóa Base64", timeout: 4, last: true) { tapCentre(v); log("chọn biến “\(v.label)”") } else { log("KHÔNG THẤY biến") }
            sleep(2)
            closeKeyboard()
            note("da-chen-bien")
        } else { log("KHÔNG THẤY tác vụ URL") }

        // Đổi tên: chạm tên ở đầu màn hình
        if let t = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Menu Tác vụ")).allElementsBoundByIndex.first {
            tapCentre(t)
            sleep(2)
            note("menu-ten")
            if tap(["Đổi tên"], timeout: 4) {
                sleep(2)
                enter(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30) + "Dịch màn hình\n")
                sleep(2)
                note("da-doi-ten")
            }
        } else { log("KHÔNG THẤY tên phím tắt") }
        tap(["Xong", "Quay lại"], timeout: 4)
        sleep(2)
        note("thu-vien")
    }

    /// Chạy Phím tắt vừa tạo. Ứng dụng Phím tắt hiện chữ tiếng Anh để màn hình chụp được có chữ cần dịch.
    func testDungPhimTat() throws {
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        sleep(5)
        note("thu-vien-tieng-anh")
        if let b = buttons(in: app).first(where: { $0.label == "Dịch màn hình" }) { tapPoint(b.x, b.y); log("bấm “\(b.label)” trong thư viện \(Date())") }
        else { startShortcut("Dịch màn hình") }
        agree("dung", seconds: 75)
        note("ban-dich", tree: false)
    }
}
