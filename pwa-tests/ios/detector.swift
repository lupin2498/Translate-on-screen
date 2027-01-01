// NSDataDetector (bộ tìm link trong văn bản của Apple, Phím tắt dùng khi đổi Văn bản thành URL) nhận link dài tới đâu?
import Foundation
let d = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
let raw = Data((0..<200_000).map { UInt8(($0 * 7919 + $0 / 251) % 256) }).base64EncodedString()
for n in [100, 500, 1000, 1500, 1900, 2000, 2030, 2048, 2100, 3000, 4000, 4096, 8000, 16000, 32000, 65000, 130000, 200000] {
    let s = "https://example.com/a/?x=1#" + raw.prefix(n)
    let m = d.matches(in: s, range: NSRange(s.startIndex..., in: s))
    print(n, m.map { "\($0.range.length)/\(s.count) fragment=\($0.url?.fragment?.count ?? -1)" })
}
print("URL(string:)", URL(string: "https://example.com/#" + raw)?.fragment?.count ?? -1)
