// Thử nghiệm đợt 2: tìm cách để Vision đọc đúng chữ Hán có phiên âm (pinyin) sát phía trên.
// So sánh: ảnh gốc, xoá phiên âm rồi đọc lại, cắt theo hàng, phóng/thu, nhị phân theo màu...
import CoreGraphics
import Foundation
import ImageIO
import Vision

setvbuf(stdout, nil, _IOLBF, 0)

struct Obs {
    let text: String
    let conf: Float
    let box: CGRect // pixel, gốc trên-trái, theo ảnh đưa vào
}

func loadImage(_ path: String) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

func makeContext(_ w: Int, _ h: Int) -> CGContext {
    return CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
}

/// Vẽ lại ảnh với tỉ lệ `scale`, thêm lề trắng `pad` (pixel sau khi phóng).
func redraw(_ img: CGImage, scale: CGFloat = 1, pad: Int = 0) -> CGImage {
    let w = Int((CGFloat(img.width) * scale).rounded())
    let h = Int((CGFloat(img.height) * scale).rounded())
    let ctx = makeContext(w + 2 * pad, h + 2 * pad)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w + 2 * pad, height: h + 2 * pad))
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(x: pad, y: pad, width: w, height: h))
    return ctx.makeImage()!
}

func crop(_ img: CGImage, _ r: CGRect) -> CGImage? {
    let bounds = CGRect(x: 0, y: 0, width: img.width, height: img.height)
    let c = r.integral.intersection(bounds)
    if c.isNull || c.width < 4 || c.height < 4 { return nil }
    return img.cropping(to: c)
}

/// Tô các khung (toạ độ gốc trên-trái) bằng màu nền lấy ở sát mép trên-trái của khung.
func masked(_ img: CGImage, _ rects: [CGRect]) -> CGImage {
    let w = img.width
    let h = img.height
    let ctx = makeContext(w, h)
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    let data = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
    for r in rects {
        let sx = max(0, min(w - 1, Int(r.minX) - 3))
        let sy = max(0, min(h - 1, Int(r.minY) - 3))
        let o = (sy * w + sx) * 4
        let color = CGColor(red: CGFloat(data[o]) / 255, green: CGFloat(data[o + 1]) / 255,
                            blue: CGFloat(data[o + 2]) / 255, alpha: 1)
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: r.minX, y: CGFloat(h) - r.maxY, width: r.width, height: r.height))
    }
    return ctx.makeImage()!
}

/// Điểm ảnh "đỏ" (chữ Hán/pinyin của ảnh mẫu) -> đen, còn lại -> trắng.
func redToBlack(_ img: CGImage) -> CGImage {
    let w = img.width
    let h = img.height
    let ctx = makeContext(w, h)
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    let data = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
    for i in 0..<(w * h) {
        let r = Int(data[i * 4])
        let g = Int(data[i * 4 + 1])
        let b = Int(data[i * 4 + 2])
        let red = r > 120 && r - g > 60 && r - b > 60
        let v: UInt8 = red ? 0 : 255
        data[i * 4] = v
        data[i * 4 + 1] = v
        data[i * 4 + 2] = v
    }
    return ctx.makeImage()!
}

/// Ảnh xám theo độ sáng (để so với ảnh màu).
func gray(_ img: CGImage) -> CGImage {
    let w = img.width
    let h = img.height
    let ctx = makeContext(w, h)
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    let data = ctx.data!.bindMemory(to: UInt8.self, capacity: w * h * 4)
    for i in 0..<(w * h) {
        let l = (Int(data[i * 4]) * 299 + Int(data[i * 4 + 1]) * 587 + Int(data[i * 4 + 2]) * 114) / 1000
        let v = UInt8(l)
        data[i * 4] = v
        data[i * 4 + 1] = v
        data[i * 4 + 2] = v
    }
    return ctx.makeImage()!
}

func recognize(_ img: CGImage, _ langs: [String], auto: Bool = false, minHeight: Float? = nil) -> [Obs] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    if !langs.isEmpty { request.recognitionLanguages = langs }
    request.automaticallyDetectsLanguage = auto
    if let m = minHeight { request.minimumTextHeight = m }
    let handler = VNImageRequestHandler(cgImage: img, options: [:])
    do {
        try handler.perform([request])
    } catch {
        print("  LỖI: \(error)")
        return []
    }
    let w = CGFloat(img.width)
    let h = CGFloat(img.height)
    var out: [Obs] = []
    for o in request.results ?? [] {
        guard let top = o.topCandidates(1).first else { continue }
        let bb = o.boundingBox
        out.append(Obs(text: top.string, conf: top.confidence,
                       box: CGRect(x: bb.minX * w, y: (1 - bb.maxY) * h, width: bb.width * w, height: bb.height * h)))
    }
    return out.sorted { a, b in
        if abs(a.box.minY - b.box.minY) > 12 { return a.box.minY < b.box.minY }
        return a.box.minX < b.box.minX
    }
}

func hasCjk(_ s: String) -> Bool {
    s.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || (0x3040...0x30FF).contains($0.value) }
}

func isRubyLike(_ o: Obs) -> Bool {
    let letters = o.text.filter { $0.isLetter }
    if letters.isEmpty || letters.count > 6 { return false }
    return letters.allSatisfy { $0.isLowercase && ($0.unicodeScalars.first!.value < 0x0250 || (0x1E00...0x1EFF).contains($0.unicodeScalars.first!.value)) }
        && o.box.height <= 45
}

let words = ["好的", "好吧", "不是", "不對", "沒有", "可以", "謝謝", "不要", "不想", "真的", "不用", "不行"]
let zh = ["zh-Hant", "zh-Hans"]

func fmt(_ o: Obs) -> String {
    "\"\(o.text)\"(" + String(format: "%.1f", o.conf)
        + " \(Int(o.box.minX)),\(Int(o.box.minY)),\(Int(o.box.width)),\(Int(o.box.height)))"
}

/// In điểm: bao nhiêu trong 12 từ xuất hiện nguyên vẹn trong một dòng nhận dạng.
func report(_ name: String, _ groups: [[Obs]], full: Bool = false) {
    var found: [String] = []
    for wd in words {
        let hit = groups.contains { g in g.contains { $0.text.replacingOccurrences(of: " ", with: "").contains(wd) } }
        if hit { found.append(wd) }
    }
    let cjk = groups.flatMap { $0 }.filter { hasCjk($0.text) }
    print("== \(name): \(found.count)/12 đúng [\(found.joined(separator: " "))]")
    print("   CJK: " + cjk.map(fmt).joined(separator: " "))
    if full {
        for g in groups { for o in g { print("   " + fmt(o)) } }
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let path = args.first, let image = loadImage(path) else {
    print("Cần đường dẫn ảnh video_table_zh.jpg")
    exit(1)
}
let W = CGFloat(image.width)
let H = CGFloat(image.height)
print("os=\(ProcessInfo.processInfo.operatingSystemVersionString) image=\(image.width)x\(image.height)")

// A. Ảnh gốc
let base = recognize(image, zh)
report("A zh ảnh gốc", [base])
let autoPass = recognize(image, [], auto: true)
report("A auto ảnh gốc", [autoPass])
let latin = recognize(image, ["vi-VT", "en-US"])

// A2. Vẽ lại (kiểm tra việc vẽ lại không làm đổi kết quả), xám, đỏ->đen
report("A2 zh vẽ lại 1.0", [recognize(redraw(image), zh)])
report("A3 zh ảnh xám", [recognize(gray(image), zh)])
report("A4 zh đỏ->đen", [recognize(redToBlack(image), zh)])
report("A5 zh minHeight 0.01", [recognize(image, zh, minHeight: 0.01)])

// B. Xoá phiên âm đã đọc được (lượt La-tinh) rồi đọc lại cả ảnh
let ruby = latin.filter(isRubyLike)
print("phiên âm đọc được (\(ruby.count)): " + ruby.map(fmt).joined(separator: " "))
let rubyRects = ruby.map { $0.box.insetBy(dx: -4, dy: -3) }
let noRuby = masked(image, rubyRects)
let b1 = recognize(noRuby, zh)
report("B1 zh sau khi xoá phiên âm đọc được", [b1], full: true)
report("B1 auto sau khi xoá phiên âm đọc được", [recognize(noRuby, [], auto: true)], full: true)
// B2: xoá thêm phần trên của các khung CJK cao bất thường (phiên âm dính vào chữ Hán)
let cjkHeights = b1.filter { hasCjk($0.text) }.map { $0.box.height }.sorted()
let medianH = cjkHeights.isEmpty ? 65 : cjkHeights[cjkHeights.count / 2]
var extra: [CGRect] = []
for o in b1 where hasCjk(o.text) && o.box.height > 1.3 * medianH {
    extra.append(CGRect(x: o.box.minX, y: o.box.minY - 2, width: o.box.width, height: o.box.height - medianH))
}
print("median cao chữ Hán=\(Int(medianH)), khung cao bất thường: \(extra.count)")
let noRuby2 = masked(noRuby, extra)
report("B2 zh xoá thêm phần trên khung cao", [recognize(noRuby2, zh)], full: true)

// B3: xoá cả dải phiên âm của mỗi hàng (hàng lấy theo ô phiên âm tiếng Việt; dải lấy theo các
// phiên âm đã đọc được trong hàng, không có thì ước lượng) -> mức trần của cách "xoá phiên âm".
let rowCells = latin.filter { $0.box.minX > 370 && $0.box.minX < 480 && $0.box.height >= 45 }
print("ô phiên âm tiếng Việt (\(rowCells.count)): " + rowCells.map(fmt).joined(separator: " "))
var bands: [CGRect] = []
for c in rowCells {
    let mine = ruby.filter { $0.box.midY > c.box.minY - 50 && $0.box.midY < c.box.minY + 10 && $0.box.minX < 420 }
    if let top = mine.map({ $0.box.minY }).min(), let bottom = mine.map({ $0.box.maxY }).max() {
        bands.append(CGRect(x: 150, y: top - 3, width: 270, height: bottom - top + 6))
    } else {
        bands.append(CGRect(x: 150, y: c.box.minY - 38, width: 270, height: 36))
    }
}
let noRuby3 = masked(image, bands)
report("B3 zh xoá cả dải phiên âm của hàng", [recognize(noRuby3, zh)], full: true)
report("B3 auto xoá cả dải phiên âm của hàng", [recognize(noRuby3, [], auto: true)], full: true)

// C. Cắt theo hàng (theo ô tiếng Việt cùng hàng), nhiều biến thể
func rowCrops(_ name: String, marginTop: CGFloat, marginBottom: CGFloat, x0: CGFloat, x1: CGFloat,
              scale: CGFloat, pad: Int, from source: CGImage? = nil) {
    let src = source ?? image
    var groups: [[Obs]] = []
    for c in rowCells {
        let r = CGRect(x: x0, y: c.box.minY - marginTop, width: x1 - x0, height: c.box.height + marginTop + marginBottom)
        guard let piece = crop(src, r) else { continue }
        let prepared = (scale != 1 || pad > 0) ? redraw(piece, scale: scale, pad: pad) : piece
        groups.append(recognize(prepared, zh))
    }
    report(name, groups)
}
rowCrops("C1 hàng, cả bề ngang, lề 6", marginTop: 6, marginBottom: 6, x0: 0, x1: W, scale: 1, pad: 0)
rowCrops("C2 hàng, cả bề ngang, lề 6, đệm 30", marginTop: 6, marginBottom: 6, x0: 0, x1: W, scale: 1, pad: 30)
rowCrops("C3 hàng, cả bề ngang, x2, đệm 40", marginTop: 6, marginBottom: 6, x0: 0, x1: W, scale: 2, pad: 40)
rowCrops("C4 hàng, x 0-420, lề 6, đệm 30", marginTop: 6, marginBottom: 6, x0: 0, x1: 420, scale: 1, pad: 30)
rowCrops("C5 hàng, x 160-420, lề 6, đệm 30", marginTop: 6, marginBottom: 6, x0: 160, x1: 420, scale: 1, pad: 30)
rowCrops("C6 hàng, x 160-420, x2, đệm 40", marginTop: 6, marginBottom: 6, x0: 160, x1: 420, scale: 2, pad: 40)
rowCrops("C7 hàng + phiên âm (lề trên 45)", marginTop: 45, marginBottom: 6, x0: 0, x1: W, scale: 1, pad: 0)
rowCrops("C8 hàng, x 160-420, lề 0, đệm 20", marginTop: 0, marginBottom: 10, x0: 160, x1: 420, scale: 1, pad: 20)
rowCrops("C9 hàng, cả bề ngang, x0.5, đệm 20", marginTop: 6, marginBottom: 6, x0: 0, x1: W, scale: 0.5, pad: 20)
rowCrops("C10 hàng + phiên âm đã xoá (B1), lề trên 45", marginTop: 45, marginBottom: 6, x0: 0, x1: W, scale: 1, pad: 0,
         from: noRuby)
rowCrops("C11 hàng + dải phiên âm đã xoá (B3), lề trên 45", marginTop: 45, marginBottom: 6, x0: 0, x1: W, scale: 1,
         pad: 0, from: noRuby3)
rowCrops("C12 hàng (B3), x 160-420, đệm 30", marginTop: 45, marginBottom: 6, x0: 160, x1: 420, scale: 1, pad: 30,
         from: noRuby3)

// D. Cắt lại từng khung CJK của lượt đọc ảnh gốc
func boxCrops(_ name: String, topCut: CGFloat, scale: CGFloat, pad: Int) {
    var groups: [[Obs]] = []
    for o in base where hasCjk(o.text) {
        let cut = o.box.height * topCut
        let r = CGRect(x: o.box.minX - 12, y: o.box.minY + cut - 4, width: o.box.width + 24, height: o.box.height - cut + 10)
        guard let piece = crop(image, r) else { continue }
        groups.append(recognize(redraw(piece, scale: scale, pad: pad), zh))
    }
    report(name, groups)
}
boxCrops("D1 từng khung CJK, đệm 30", topCut: 0, scale: 1, pad: 30)
boxCrops("D2 từng khung CJK, bỏ 30% trên, đệm 30", topCut: 0.3, scale: 1, pad: 30)
boxCrops("D3 từng khung CJK, x2, đệm 40", topCut: 0, scale: 2, pad: 40)

// E. Phóng/thu cả ảnh
report("E1 zh cả ảnh x0.5", [recognize(redraw(image, scale: 0.5), zh)])
report("E2 zh cả ảnh x0.75", [recognize(redraw(image, scale: 0.75), zh)])
report("E3 zh cả ảnh x1.5", [recognize(redraw(image, scale: 1.5), zh)])
report("E4 zh cả ảnh x2", [recognize(redraw(image, scale: 2), zh)])

// G. Cắt cột chữ Hán (dải dọc hẹp), và các ô ngang 1/3 ảnh
if let col = crop(image, CGRect(x: 150, y: 120, width: 280, height: H - 120)) {
    report("G1 zh cột chữ Hán (x 150-430)", [recognize(col, zh)])
    report("G2 zh cột chữ Hán, đệm 40", [recognize(redraw(col, pad: 40), zh)])
}
if let colNoRuby = crop(noRuby3, CGRect(x: 150, y: 120, width: 280, height: H - 120)) {
    report("G3 zh cột chữ Hán đã xoá dải phiên âm", [recognize(colNoRuby, zh)], full: true)
}
var tiles: [[Obs]] = []
for k in 0..<4 {
    let y = CGFloat(k) * (H - 520) / 3
    if let t = crop(image, CGRect(x: 0, y: y, width: W, height: 520)) { tiles.append(recognize(t, zh)) }
}
report("H1 zh 4 ô ngang cao 520", tiles)
var tiles2: [[Obs]] = []
for k in 0..<4 {
    let y = CGFloat(k) * (H - 520) / 3
    if let t = crop(noRuby3, CGRect(x: 0, y: y, width: W, height: 520)) { tiles2.append(recognize(t, zh)) }
}
report("H2 zh 4 ô ngang, đã xoá dải phiên âm", tiles2)
print("# xong")
