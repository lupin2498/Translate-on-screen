import XCTest
@testable import DichManHinh
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Kiểm thử phần chia lô/chia đoạn (cùng dữ liệu với bản Android).
final class GoogleTranslatorTests: XCTestCase {
    /// Độ dài sau khi mã hoá kiểu form (cách tính độc lập với mã chính).
    private func enc(_ s: String) -> Int {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-*_ ")
        return (s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s).count
    }

    func testEncodingMatchesFormEncoding() {
        XCTAssertEqual("Hello+world", GoogleTranslator.enc("Hello world"))
        XCTAssertEqual("a.b-c*d_e", GoogleTranslator.enc("a.b-c*d_e"))
        XCTAssertEqual("%E4%B8%8D%E6%98%AF", GoogleTranslator.enc("不是"))
        XCTAssertEqual("Xin+ch%C3%A0o%0A%26%3D%2B%7E", GoogleTranslator.enc("Xin chào\n&=+~"))
        for s in ["Xin chào các bạn!", "不是 不對", "слово слово", "a+b=c&d", "😀 ok"] {
            XCTAssertEqual(enc(s), GoogleTranslator.enc(s).count, s)
            XCTAssertEqual(enc(s), GoogleTranslator.encodedLength(s), s)
        }
    }

    func testBatchesStayUnderGetLimit() {
        let texts = (0..<40).map { "不是 不對 沒有 謝謝 可以 不要 不想 真的 不用 不行 \($0)" }
        let batches = GoogleTranslator.packBatches(Array(texts.indices), texts, GoogleTranslator.maxQ)
        XCTAssertEqual(Array(texts.indices), batches.flatMap { $0 })
        for b in batches {
            let q = b.map { texts[$0] }.joined(separator: "\n")
            XCTAssertTrue(enc(q) <= GoogleTranslator.maxQ, "batch too long: \(enc(q))")
        }
        XCTAssertTrue(batches.count > 1)
    }

    func testLongTextIsSplitAtSentences() {
        let sentence = "Николай Губенко готовился жениться на актрисе Марианне Вертинской. "
        let text = String(repeating: sentence, count: 20).trimmed
        let parts = GoogleTranslator.splitForRequest(text, GoogleTranslator.maxQ)
        XCTAssertTrue(parts.count > 1)
        for p in parts {
            XCTAssertTrue(enc(p) <= GoogleTranslator.maxQ)
            XCTAssertTrue(p.trimmed.hasSuffix("."), "must end at a sentence boundary: \(p)")
        }
        XCTAssertEqual(
            text.replacingOccurrences(of: " ", with: ""),
            parts.joined().replacingOccurrences(of: " ", with: "")
        )
    }

    func testHugeSentenceIsHardSplit() {
        let text = String(repeating: "слово ", count: 800).trimmed
        let parts = GoogleTranslator.splitForRequest(text, GoogleTranslator.maxQ)
        for p in parts { XCTAssertTrue(enc(p) <= GoogleTranslator.maxQ) }
        XCTAssertEqual(800, parts.reduce(0) { $0 + $1.split(separator: " ").filter { !$0.isEmpty }.count })
    }

    func testShortTextIsSingleRequest() {
        XCTAssertEqual(["Hello world"], GoogleTranslator.splitForRequest("Hello world", GoogleTranslator.maxQ))
    }

    func testParseResponse() throws {
        XCTAssertEqual("Xin chào", try GoogleTranslator.parse(#"[[["Xin chào","Hello",null,null,10]],null,"en"]"#))
        XCTAssertEqual(
            "Dòng một\nDòng hai",
            try GoogleTranslator.parse(#"[[["Dòng một\n","Line one\n",null,null,3],["Dòng hai","Line two",null,null,3]],null,"en"]"#)
        )
        XCTAssertEqual("", try GoogleTranslator.parse("[null,null,\"en\"]"))
        XCTAssertEqual("", try GoogleTranslator.parse("[]"))
        XCTAssertThrowsError(try GoogleTranslator.parse("<html><body>sorry</body></html>"))
        XCTAssertThrowsError(try GoogleTranslator.parse(#"{"error":"x"}"#))
    }
}

// MARK: - Kiểm thử gọi mạng bằng URLProtocol giả (không phụ thuộc mạng thật)

final class MockURLProtocol: URLProtocol {
    struct Stub {
        var status = 200
        var body = Data()
        var headers: [String: String] = ["Content-Type": "application/json; charset=utf-8"]
        var error: Error?
    }

    private static let lock = NSLock()
    private static var _handler: ((URLRequest) -> Stub)?
    private static var _requests: [URLRequest] = []

    static var handler: ((URLRequest) -> Stub)? {
        get { lock.lock(); defer { lock.unlock() }; return _handler }
        set { lock.lock(); _handler = newValue; lock.unlock() }
    }

    static var requests: [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return _requests
    }

    static func reset() {
        lock.lock()
        _handler = nil
        _requests = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self._requests.append(request)
        let handler = Self._handler
        Self.lock.unlock()
        let stub = handler?(request) ?? Stub(status: 500)
        if let error = stub.error {
            client?.urlProtocol(self, didFailWithError: error)
            return
        }
        let url = request.url ?? URL(string: "https://invalid.example")!
        let response = HTTPURLResponse(url: url, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: stub.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Tham số truy vấn đã giải mã của một yêu cầu gtx.
func queryItems(_ request: URLRequest) -> [String: String] {
    guard let url = request.url, let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedQuery
    else { return [:] }
    var out: [String: String] = [:]
    for pair in query.split(separator: "&") {
        let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        let key = String(kv[0])
        let raw = kv.count > 1 ? String(kv[1]) : ""
        out[key] = raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? raw
    }
    return out
}

/// Phản hồi kiểu gtx: mỗi dòng của q là một phân đoạn, bản dịch = `prefix` + dòng gốc.
func gtxBody(_ q: String, prefix: String) -> Data {
    let lines = q.components(separatedBy: "\n")
    var segs: [Any] = []
    for (i, l) in lines.enumerated() {
        let nl = i < lines.count - 1 ? "\n" : ""
        segs.append([prefix + l + nl, l + nl, NSNull(), NSNull(), 10] as [Any])
    }
    let root: [Any] = [segs, NSNull(), "en"]
    return (try? JSONSerialization.data(withJSONObject: root, options: [])) ?? Data()
}

final class GoogleTranslatorNetworkTests: XCTestCase {
    private var translator: GoogleTranslator!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockURLProtocol.self]
        translator = GoogleTranslator(configuration: cfg, retryDelay: 0.01)
    }

    override func tearDown() {
        translator = nil
        MockURLProtocol.reset()
        super.tearDown()
    }

    func testGroupsBySourceLanguageAndUsesGet() async throws {
        MockURLProtocol.handler = { req in
            let q = queryItems(req)
            return .init(body: gtxBody(q["q"] ?? "", prefix: "[\(q["sl"] ?? "?")>\(q["tl"] ?? "?")] "))
        }
        let texts = ["好的", "Hello world", "不是", "Good\nmorning "]
        let out = try await translator.translateGrouped(texts, sources: ["zh-CN", "en", "zh-CN", "en"], target: "vi")
        XCTAssertEqual(
            ["[zh-CN>vi] 好的", "[en>vi] Hello world", "[zh-CN>vi] 不是", "[en>vi] Good morning"],
            out.map { $0 ?? "<nil>" }
        )
        let requests = MockURLProtocol.requests
        XCTAssertEqual(2, requests.count, "mỗi ngôn ngữ nguồn một yêu cầu")
        for r in requests {
            XCTAssertEqual("GET", r.httpMethod)
            XCTAssertNil(r.httpBody)
            XCTAssertEqual("translate.googleapis.com", r.url?.host)
            XCTAssertEqual("/translate_a/single", r.url?.path)
            let q = queryItems(r)
            XCTAssertEqual("gtx", q["client"])
            XCTAssertEqual("t", q["dt"])
            XCTAssertEqual("vi", q["tl"])
            XCTAssertTrue((r.value(forHTTPHeaderField: "User-Agent") ?? "").contains("Mozilla/5.0"))
        }
        let bySource = Dictionary(uniqueKeysWithValues: requests.map { (queryItems($0)["sl"] ?? "", queryItems($0)["q"] ?? "") })
        XCTAssertEqual("好的\n不是", bySource["zh-CN"])
        XCTAssertEqual("Hello world\nGood morning", bySource["en"])
    }

    func testOneFailedBatchDoesNotBreakOthers() async throws {
        MockURLProtocol.handler = { req in
            let q = queryItems(req)
            if q["sl"] == "en" { return .init(status: 500) }
            return .init(body: gtxBody(q["q"] ?? "", prefix: "vi:"))
        }
        let out = try await translator.translateGrouped(
            ["好的", "Hello", "不是", "World"], sources: ["zh-CN", "en", "zh-CN", "en"], target: "vi"
        )
        XCTAssertEqual(["vi:好的", nil, "vi:不是", nil], out)
        let enRequests = MockURLProtocol.requests.filter { queryItems($0)["sl"] == "en" }
        XCTAssertEqual(3, enRequests.count, "lỗi 5xx được thử lại 2 lần")
    }

    func testRateLimitIsRetriedThenReported() async {
        MockURLProtocol.handler = { _ in .init(status: 429) }
        do {
            _ = try await translator.translateGrouped(["Hello"], sources: ["en"], target: "vi")
            XCTFail("phải ném lỗi khi không dịch được đoạn nào")
        } catch let e as TranslateError {
            XCTAssertTrue(e.rateLimited)
            XCTAssertEqual(429, e.status)
        } catch {
            XCTFail("sai loại lỗi: \(error)")
        }
        XCTAssertEqual(3, MockURLProtocol.requests.count)
    }

    func testRetrySucceedsAfterTemporaryRateLimit() async throws {
        let counter = Counter()
        MockURLProtocol.handler = { req in
            if counter.next() == 1 { return .init(status: 429) }
            return .init(body: gtxBody(queryItems(req)["q"] ?? "", prefix: "vi:"))
        }
        let out = try await translator.translateGrouped(["Hello"], sources: ["en"], target: "vi")
        XCTAssertEqual(["vi:Hello"], out)
        XCTAssertEqual(2, MockURLProtocol.requests.count)
    }

    func testRedirectToBlockPageIsRateLimitWithoutRetry() async {
        MockURLProtocol.handler = { _ in
            .init(status: 302, body: Data("<html>sorry</html>".utf8),
                  headers: ["Location": "https://www.google.com/sorry/index", "Content-Type": "text/html"])
        }
        do {
            _ = try await translator.translateGrouped(["Hello", "World"], sources: ["en", "en"], target: "vi")
            XCTFail("phải ném lỗi")
        } catch let e as TranslateError {
            XCTAssertTrue(e.rateLimited)
            XCTAssertEqual(302, e.status)
        } catch {
            XCTFail("sai loại lỗi: \(error)")
        }
        XCTAssertEqual(1, MockURLProtocol.requests.count, "trang chặn thì không thử lại")
    }

    func testInvalidBodyIsReportedAsRateLimited() async {
        MockURLProtocol.handler = { _ in .init(body: Data("<html><body>unusual traffic</body></html>".utf8)) }
        do {
            _ = try await translator.translateGrouped(["Hello"], sources: ["en"], target: "vi")
            XCTFail("phải ném lỗi")
        } catch let e as TranslateError {
            XCTAssertTrue(e.rateLimited)
        } catch {
            XCTFail("sai loại lỗi: \(error)")
        }
    }

    func testNetworkErrorIsPropagated() async {
        MockURLProtocol.handler = { _ in .init(error: URLError(.notConnectedToInternet)) }
        do {
            _ = try await translator.translateGrouped(["Hello"], sources: ["en"], target: "vi")
            XCTFail("phải ném lỗi")
        } catch let e as TranslateError {
            XCTFail("lỗi mạng không phải là lỗi của Google: \(e)")
        } catch {
            XCTAssertEqual(URLError.Code.notConnectedToInternet, (error as? URLError)?.code)
        }
        XCTAssertEqual(1, MockURLProtocol.requests.count, "lỗi mạng không thử lại")
    }

    func testLineCountMismatchFallsBackToSingleRequests() async throws {
        MockURLProtocol.handler = { req in
            let q = queryItems(req)["q"] ?? ""
            if q.contains("\n") {
                // Google gộp hai dòng thành một câu: không tách lại được theo dòng
                return .init(body: gtxBody(q.replacingOccurrences(of: "\n", with: " "), prefix: "vi:"))
            }
            return .init(body: gtxBody(q, prefix: "vi:"))
        }
        let out = try await translator.translateGrouped(["one", "two", "three"], sources: ["en", "en", "en"], target: "vi")
        XCTAssertEqual(["vi:one", "vi:two", "vi:three"], out)
        XCTAssertEqual(4, MockURLProtocol.requests.count)
    }

    func testLongTextIsSentInSeveralGetRequests() async throws {
        MockURLProtocol.handler = { req in .init(body: gtxBody(queryItems(req)["q"] ?? "", prefix: "")) }
        let sentence = "Николай Губенко готовился жениться на актрисе Марианне Вертинской."
        let text = Array(repeating: sentence, count: 20).joined(separator: " ")
        let out = try await translator.translateGrouped([text], sources: ["ru"], target: "vi")
        XCTAssertEqual([text], out)
        let requests = MockURLProtocol.requests
        XCTAssertTrue(requests.count > 1)
        for r in requests {
            let raw = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.percentEncodedQuery ?? ""
            let q = raw.components(separatedBy: "&q=").last ?? ""
            XCTAssertTrue(q.count <= GoogleTranslator.maxQ, "q dài \(q.count)")
            XCTAssertEqual("GET", r.httpMethod)
        }
    }

    func testManyParagraphsAreBatchedUnderLimit() async throws {
        MockURLProtocol.handler = { req in .init(body: gtxBody(queryItems(req)["q"] ?? "", prefix: "vi:")) }
        let texts = (0..<40).map { "不是 不對 沒有 謝謝 可以 不要 不想 真的 不用 不行 \($0)" }
        let out = try await translator.translateGrouped(texts, sources: texts.map { _ in "zh-CN" }, target: "vi")
        XCTAssertEqual(texts.map { "vi:" + $0 }, out)
        let requests = MockURLProtocol.requests
        XCTAssertTrue(requests.count > 1 && requests.count < 40, "\(requests.count) yêu cầu")
        for r in requests {
            let raw = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.percentEncodedQuery ?? ""
            XCTAssertTrue((raw.components(separatedBy: "&q=").last ?? "").count <= GoogleTranslator.maxQ)
        }
    }

    func testBlankAndEmptyInput() async throws {
        MockURLProtocol.handler = { req in .init(body: gtxBody(queryItems(req)["q"] ?? "", prefix: "vi:")) }
        let none = try await translator.translateGrouped([], sources: [], target: "vi")
        XCTAssertEqual([], none)
        XCTAssertEqual(0, MockURLProtocol.requests.count)
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock(); defer { lock.unlock() }
        value += 1
        return value
    }
}

/// Gọi Google Dịch thật. Tự bỏ qua khi không có mạng hoặc Google tạm giới hạn.
final class GoogleTranslatorLiveTests: XCTestCase {
    func testLiveTranslateChineseAndEnglishToVietnamese() async throws {
        let translator = GoogleTranslator(retryDelay: 0.3)
        let out: [String?]
        do {
            out = try await translator.translateGrouped(
                ["謝謝", "Good morning", "不是"], sources: ["zh-CN", "en", "zh-CN"], target: "vi"
            )
        } catch {
            throw XCTSkip("Không gọi được Google Dịch (mạng/giới hạn): \(error)")
        }
        guard out.allSatisfy({ $0 != nil }) else {
            throw XCTSkip("Google Dịch trả thiếu kết quả (mạng/giới hạn): \(out)")
        }
        print("LIVE gtx: \(out)")
        XCTAssertEqual(3, out.count)
        XCTAssertTrue((out[0] ?? "").lowercased().contains("cảm ơn") || (out[0] ?? "").lowercased().contains("cám ơn"), "\(out)")
        XCTAssertTrue((out[1] ?? "").lowercased().contains("chào"), "\(out)")
        XCTAssertTrue((out[2] ?? "").lowercased().contains("không"), "\(out)")
    }
}
