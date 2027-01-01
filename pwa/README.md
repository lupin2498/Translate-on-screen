# Dịch Màn Hình – bản PWA

Trang web nhận một ảnh chụp màn hình, tự nhận chữ, dịch sang tiếng Việt và vẽ đè bản dịch lên đúng chỗ chữ gốc. Không có máy chủ riêng: ảnh được xử lý ngay trên máy, chỉ phần chữ đọc được gửi tới Google Dịch.

Bản chạy sẵn: https://lupin2498.github.io/Translate-on-screen/

## Ảnh vào bằng cách nào

| Máy | Cách làm |
|---|---|
| iPhone (iOS 16.4 trở lên) | Phím tắt chụp màn hình, nén ảnh, gắn Base64 vào sau dấu `#` của link rồi mở trang. Gắn Phím tắt vào nút nổi AssistiveTouch để bấm lúc nào cũng được. Các bước nằm ngay trên trang, mục **iPhone**. |
| Android | Mở trang bằng Chrome, chọn **Cài đặt ứng dụng**, rồi chia sẻ ảnh chụp màn hình tới “Dịch Màn Hình”. |
| Máy tính | Bấm **Chọn ảnh chụp màn hình**. |

Phần sau dấu `#` không được trình duyệt gửi lên máy chủ. Trang đọc xong thì xóa ngay khỏi thanh địa chỉ.

## Link nhận ảnh

`https://…/Translate-on-screen/#<ảnh JPEG/PNG dạng Base64>`

- Nhận cả Base64 thường, Base64 cho URL (`-` `_`), dạng mã hóa `%2B`, và `data:image/jpeg;base64,…`.
- Nên thu ảnh về rộng 828 điểm ảnh, JPEG chất lượng 0,5: khoảng 75–200 nghìn ký tự mỗi màn hình, chữ vẫn đọc tốt.
- Base64 phải liền một dòng. Trong Phím tắt: **Dấu xuống dòng** chọn **Không có**.

## Giới hạn

- Lần đầu cần mạng để tải bộ nhận chữ (khoảng 14 MB; thêm 4–11 MB khi gặp chữ Nga, Hàn, Nhật, Thái, Ả Rập hoặc Hindi lần đầu). Sau đó trang mở được cả khi mất mạng, nhưng dịch thì luôn cần mạng.
- Dịch bằng địa chỉ Google Dịch miễn phí, cùng nguồn với bản Android. Đây không phải API chính thức: Google có thể tạm chặn khi gọi quá nhiều hoặc thay đổi mà không báo trước.
- Trên iPhone, mỗi lần bấm mở một thẻ Safari mới.
- Chữ viết dọc, chữ viết tay và chữ cách điệu có thể đọc sai.

## Cấu trúc

- `index.html`, `styles.css`, `app.js` – giao diện và luồng xử lý.
- `lib/link.js` – đọc ảnh từ link.
- `lib/ocr.js`, `lib/ocr-worker.js`, `lib/ocr-core.js` – tải mô hình và chạy nhận chữ trong Web Worker.
- `lib/recognize.js`, `lib/script-weights.js` – tự chọn mô hình theo loại chữ của từng dòng.
- `lib/text.js`, `lib/layout.js` – làm sạch chữ, ghép dòng thành đoạn, tìm chỗ đặt bản dịch.
- `lib/translate.js`, `lib/overlay.js` – gọi Google Dịch, vẽ đè lên ảnh.
- `models/`, `vendor/ort/` – mô hình PP-OCR và ONNX Runtime Web; nguồn và giấy phép trong `NOTICE.md` của từng thư mục.
- `sw.js` – cất ứng dụng trên máy, nhận ảnh chia sẻ. Đổi tệp nào của ứng dụng thì tăng `VERSION` trong `sw.js` và `?v=` trong `index.html`.

Bản đóng gói để đưa lên máy chủ HTTPS khác được tạo mỗi lần triển khai: https://lupin2498.github.io/Translate-on-screen/DichManHinh-PWA.zip

## Kiểm thử

Nằm trong `pwa-tests/` của kho mã:

- `node --test pwa-tests/unit.test.js` – link, quy tắc chữ, ghép dòng, chỗ đặt bản dịch, dịch.
- `node pwa-tests/browser/main.js`, `errors.js`, `upgrade.js` – trang thật trên Chromium (cần Playwright), với bảng bản dịch ghi sẵn từ Google. Thử trang đã đưa lên mạng với Google thật: `SITE=https://lupin2498.github.io/Translate-on-screen/ LIVE=1 node pwa-tests/browser/main.js`.
- `pwa-tests/ios/` – Safari và ứng dụng Phím tắt trên iPhone Simulator, chạy bằng workflow **PWA trên iPhone**.
