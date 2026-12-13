import UIKit

/// Ảnh đã vẽ bản dịch và vị trí từng khối (để biết người dùng chạm vào khối nào).
struct RenderedOverlay {
    let image: UIImage
    let laid: [LaidBlock]
}

/// Vẽ các khối bản dịch đè lên ảnh gốc theo `OverlayStyle`.
enum OverlayRenderer {
    static func font(_ style: OverlayStyle, size: CGFloat) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: style.bold ? .bold : .regular)
        let design: UIFontDescriptor.SystemDesign
        switch style.font {
        case .system: return base
        case .serif: design = .serif
        case .mono: design = .monospaced
        case .rounded: design = .rounded
        }
        guard let descriptor = base.fontDescriptor.withDesign(design) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    private static let paragraph: NSParagraphStyle = {
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byWordWrapping
        p.alignment = .natural
        return p
    }()

    private static let drawOptions: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    /// Hàm đo chiều cao chữ cho `OverlayLayout`.
    static func measurer(_ style: OverlayStyle) -> OverlayLayout.Measure {
        return { text, size, width in
            let attributed = NSAttributedString(
                string: text, attributes: [.font: font(style, size: size), .paragraphStyle: paragraph])
            let box = attributed.boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude), options: drawOptions, context: nil)
            return box.height.rounded(.up)
        }
    }

    static func layout(_ blocks: [TranslatedBlock], imageSize: CGSize, style: OverlayStyle) -> [LaidBlock] {
        OverlayLayout.layout(
            rects: blocks.map { $0.rect }, texts: blocks.map { $0.translated }, lineCounts: blocks.map { $0.lines },
            bounds: imageSize, style: style, metrics: OverlayMetrics(imageSize: imageSize), measure: measurer(style))
    }

    /// Vẽ `blocks` lên `image`. `pixels` (điểm ảnh của ảnh gốc) dùng để lấy màu nền từng vùng chữ.
    static func render(image: CGImage, blocks: [TranslatedBlock], style: OverlayStyle, pixels: PixelBuffer?) -> RenderedOverlay {
        let size = CGSize(width: image.width, height: image.height)
        let laid = layout(blocks, imageSize: size, style: style)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let out = renderer.image { _ in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
            draw(laid, blocks: blocks, style: style, pixels: pixels, metrics: OverlayMetrics(imageSize: size))
        }
        return RenderedOverlay(image: out, laid: laid)
    }

    /// Vẽ các khối vào ngữ cảnh đồ hoạ hiện tại (toạ độ gốc trên-trái).
    static func draw(_ laid: [LaidBlock], blocks: [TranslatedBlock], style: OverlayStyle, pixels: PixelBuffer?, metrics: OverlayMetrics) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        for (i, item) in laid.enumerated() where i < blocks.count {
            // Màu nền của vùng chữ gốc; chữ đậm có viền thì nét chữ chiếm phần lớn khung, nên
            // `regionStyle` xét cả dải hẹp bên ngoài khung
            let source = blocks[i].rect
            let lineHeight = source.height / CGFloat(max(1, blocks[i].lines))
            let sampled = pixels?.regionStyle(of: source, lineHeight: lineHeight)?.background
            let alpha = style.backgroundAlpha
            let background = style.background(sampled: sampled)
            // Bán kính bo góc không được vượt quá nửa cạnh ngắn của khung
            let radius = max(0, min(metrics.radius, item.rect.width / 2, item.rect.height / 2))
            let path = CGPath(roundedRect: item.rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            if alpha > 0 {
                context.setFillColor(background.uiColor.withAlphaComponent(CGFloat(alpha)).cgColor)
                context.addPath(path)
                context.fillPath()
            }
            if style.border {
                context.setStrokeColor(UIColor(red: 26 / 255, green: 115 / 255, blue: 232 / 255, alpha: 0.63).cgColor)
                context.setLineWidth(metrics.borderWidth)
                context.addPath(path)
                context.strokePath()
            }
            // Nền thực tế nhìn thấy dưới chữ: nền của khối trộn với nền ảnh
            let under = sampled ?? .white
            let visible = alpha > 0 ? background.blended(over: under, alpha: alpha) : under
            let textColor = style.foreground(on: visible)
            let uiFont = font(style, size: item.fontSize)
            var area = item.textRect
            // Bản dịch ngắn hơn khung: canh giữa theo chiều dọc
            let slack = area.height - item.textHeight
            if slack > 0 {
                area.origin.y += slack / 2
                area.size.height = item.textHeight
            }
            let text = blocks[i].translated
            if style.drawsOutline {
                let percent = metrics.outlineWidth / max(1, item.fontSize) * 100
                let stroke = NSAttributedString(string: text, attributes: [
                    .font: uiFont, .paragraphStyle: paragraph,
                    .strokeColor: OverlayStyle.outlineColor(for: textColor).uiColor.withAlphaComponent(0.9),
                    .strokeWidth: percent,
                    .foregroundColor: UIColor.clear,
                ])
                stroke.draw(with: area, options: drawOptions, context: nil)
            }
            let fill = NSAttributedString(string: text, attributes: [
                .font: uiFont, .paragraphStyle: paragraph, .foregroundColor: textColor.uiColor,
            ])
            fill.draw(with: area, options: drawOptions, context: nil)
        }
    }

    /// Khối nằm tại điểm `point` (toạ độ pixel của ảnh); khối vẽ sau nằm trên.
    static func hitTest(_ point: CGPoint, in laid: [LaidBlock]) -> Int? {
        laid.indices.reversed().first { laid[$0].rect.insetBy(dx: -6, dy: -6).contains(point) }
    }
}
