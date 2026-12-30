# Dịch Màn Hình – bản PWA

Bản web (Progressive Web App) của Dịch Màn Hình, chạy trên trình duyệt, không cần cài từ cửa hàng ứng dụng.

## Cách dùng

Bản chạy sẵn: https://lupin2498.github.io/Translate-on-screen/ (mở bằng Chrome, bỏ qua bước 1).

1. Đưa thư mục này lên một máy chủ **HTTPS** (ví dụ GitHub Pages, Netlify, Cloudflare Pages). PWA không chạy trên `http://` thông thường.
2. Mở địa chỉ đó trên Chrome (Android hoặc máy tính).
3. Chọn ngôn ngữ trên ảnh, rồi bấm **Chọn ảnh chụp màn hình**. Không cần khóa API.
4. Cài ứng dụng: menu Chrome → **Cài đặt ứng dụng** / **Thêm vào màn hình chính**. Sau khi cài trên Android, có thể chia sẻ ảnh chụp màn hình trực tiếp tới "Dịch Màn Hình".

## Giới hạn so với bản Android

- Trình duyệt không chụp được màn hình: phải chọn ảnh hoặc chia sẻ ảnh chụp.
- Không có nút nổi và không dịch trực tiếp trên ứng dụng khác.
- Không có AI chạy trên máy; nhận dạng chữ bằng Tesseract.js, chính xác thấp hơn ML Kit.
- Dịch bằng địa chỉ Google Dịch miễn phí, cùng nguồn với bản Android. Đây không phải API chính thức: Google có thể tạm chặn khi gọi quá nhiều hoặc thay đổi mà không báo trước.
- Chia sẻ ảnh chỉ dùng được trên Chrome Android sau khi cài. iOS không hỗ trợ.
- Dữ liệu ngôn ngữ OCR tải từ CDN ở lần dùng đầu tiên, sau đó được lưu cache để dùng offline.

## Cấu trúc

- `index.html`, `styles.css`, `app.js` – giao diện và luồng xử lý.
- `sw.js` – service worker: cache ứng dụng, cache dữ liệu OCR, nhận ảnh chia sẻ (`share-target`).
- `manifest.webmanifest` – thông tin cài đặt và `share_target`.
- `vendor/tesseract/` – Tesseract.js 5.1.1 và core WASM (LSTM), giấy phép trong `LICENSE-tesseract.js.md`.
- `icons/` – icon 192 và 512 px.
- `DichManHinh-PWA.zip` – cùng nội dung, đóng gói sẵn để tải về.

## Kiểm thử

Chạy trên Chromium headless, 22/22 kiểm tra đạt:

- Luồng chính với Google Dịch thật: OCR ảnh tiếng Anh, dịch, chia sẻ ảnh qua `share-target`, mở lại khi mất mạng.
- Tình huống lỗi (mô phỏng): bị giới hạn lượt dịch, bị chặn, dữ liệu trả về thiếu.
- Nâng cấp từ bản đầu tiên đang nằm trong cache.

Chưa thử trên điện thoại thật và chưa thử OCR các ngôn ngữ ngoài tiếng Anh.
