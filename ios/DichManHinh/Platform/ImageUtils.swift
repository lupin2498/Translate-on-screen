import CoreGraphics
import UIKit

/// Chuẩn hoá ảnh đầu vào và đọc điểm ảnh.
enum ImageUtils {
    /// Cạnh dài tối đa của ảnh đem đi xử lý (ảnh lớn hơn được thu nhỏ để tiết kiệm bộ nhớ).
    static let maxSide: CGFloat = 4096

    /// Ảnh bitmap đã xoay đúng chiều, kích thước tính theo pixel, không trong suốt.
    static func normalized(_ image: UIImage) -> CGImage? {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        guard pixelSize.width >= 1, pixelSize.height >= 1 else { return nil }
        let longest = max(pixelSize.width, pixelSize.height)
        if let cg = image.cgImage, image.imageOrientation == .up, longest <= maxSide,
           cg.width == Int(pixelSize.width), cg.height == Int(pixelSize.height) {
            return cg
        }
        let scale = min(1, maxSide / longest)
        let target = CGSize(width: max(1, (pixelSize.width * scale).rounded(.down)),
                            height: max(1, (pixelSize.height * scale).rounded(.down)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let drawn = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: target))
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return drawn.cgImage
    }

    /// Điểm ảnh RGBA của ảnh (hàng đầu là hàng trên cùng).
    static func pixels(of image: CGImage) -> PixelBuffer? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let bytesPerRow = width * 4
        var data = [UInt8](repeating: 0, count: bytesPerRow * height)
        let drawn: Bool = data.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                      data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? PixelBuffer(width: width, height: height, bytesPerRow: bytesPerRow, data: data) : nil
    }

    /// Ảnh JPEG thu nhỏ (cạnh dài tối đa `maxSide`), dùng khi xuất ảnh kiểm thử.
    static func jpeg(_ image: UIImage, maxSide: CGFloat, quality: CGFloat) -> Data? {
        let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let scale = min(1, maxSide / max(pixelSize.width, pixelSize.height, 1))
        let target = CGSize(width: max(1, (pixelSize.width * scale).rounded()),
                            height: max(1, (pixelSize.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return small.jpegData(compressionQuality: quality)
    }
}

extension RGB {
    var uiColor: UIColor {
        UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }
}
