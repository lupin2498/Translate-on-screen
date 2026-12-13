import Photos
import UIKit

/// Đọc ảnh chụp màn hình mới nhất trong Thư viện ảnh và lưu ảnh đã dịch.
enum PhotoLibrary {
    enum Access {
        case full
        /// Người dùng chỉ cho xem một số ảnh đã chọn.
        case limited
        case denied
    }

    static func requestReadAccess() async -> Access {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        switch status {
        case .authorized: return .full
        case .limited: return .limited
        default: return .denied
        }
    }

    /// Ảnh chụp màn hình mới nhất (nil nếu không có ảnh nào xem được).
    static func latestScreenshot() async -> UIImage? {
        guard let asset = latestScreenshotAsset() else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.isSynchronous = false
        options.version = .current
        return await withCheckedContinuation { (cont: CheckedContinuation<UIImage?, Never>) in
            let once = Once()
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                // Chỉ trả lời một lần, kể cả khi hệ thống gọi lại nhiều lần
                guard once.claim() else { return }
                cont.resume(returning: data.flatMap { UIImage(data: $0) })
            }
        }
    }

    /// Cờ "đã dùng" an toàn giữa các luồng.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if used { return false }
            used = true
            return true
        }
    }

    private static func latestScreenshotAsset() -> PHAsset? {
        let newestFirst = PHFetchOptions()
        newestFirst.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        newestFirst.fetchLimit = 1
        // Album thông minh "Ảnh màn hình" của hệ thống
        let albums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .smartAlbumScreenshots, options: nil)
        if let album = albums.firstObject, let asset = PHAsset.fetchAssets(in: album, options: newestFirst).firstObject {
            return asset
        }
        // Dự phòng: duyệt các ảnh mới nhất và tự lọc ảnh chụp màn hình
        let recent = PHFetchOptions()
        recent.sortDescriptors = newestFirst.sortDescriptors
        recent.fetchLimit = 300
        let assets = PHAsset.fetchAssets(with: .image, options: recent)
        var found: PHAsset?
        assets.enumerateObjects { asset, _, stop in
            if asset.mediaSubtypes.contains(.photoScreenshot) {
                found = asset
                stop.pointee = true
            }
        }
        return found
    }

    /// Lưu ảnh vào Thư viện ảnh (chỉ cần quyền "thêm ảnh"). Trả về true nếu lưu được.
    static func save(_ image: UIImage) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            return true
        } catch {
            return false
        }
    }
}
