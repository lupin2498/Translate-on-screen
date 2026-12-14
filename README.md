# Dịch Màn Hình (Screen Translator)

Ứng dụng Android dịch chữ trên màn hình (tương tự *Translate On Screen – EZ Screen Translator*).
Có thêm bản iOS dịch theo ảnh chụp màn hình (thư mục [`ios/`](ios/README.md)).

- Nút nổi trên mọi ứng dụng: **chạm** để dịch toàn màn hình, **nhấn giữ** để chọn vùng cần dịch.
- Hỗ trợ cả hai chế độ chia sẻ của Android 14+: **Toàn bộ màn hình** và **Một ứng dụng**.
- Nhận dạng chữ (OCR):
  - ML Kit trên máy cho chữ La-tinh, Trung, Nhật, Hàn, Devanagari (tự động chọn);
  - Tesseract cho chữ Kirin (Nga, Ukraina...), Hy Lạp, Ả Rập, Do Thái, Thái, Lào, Khmer, Myanmar,
    Gruzia, Armenia và các chữ Ấn Độ khác. Dữ liệu tiếng Nga đóng sẵn trong bộ cài (dịch chữ Kirin
    ngay lần đầu, không cần mạng); ngôn ngữ khác tải ở lần dùng đầu (vài MB);
  - tự phát hiện chữ Kirin bị đọc nhầm thành chữ La-tinh và đọc lại **từng dòng** bằng Tesseract:
    vị trí dòng lấy của ML Kit (tìm dòng tốt), ảnh mỗi dòng được chuẩn hoá theo màu chữ (chữ trắng
    viền đen trên nền màu, biểu tượng đè lên chữ) rồi mới đọc;
  - ô chữ Hán ngắn nằm cùng hàng với phiên âm/nghĩa (bảng từ vựng, phụ đề song ngữ) được đọc lại
    riêng trên ảnh cắt sát nét chữ khi lần đọc đầu đáng ngờ ("好吧" không còn thành "好四").
- Dịch bằng Google Translate, hỗ trợ hơn 130 ngôn ngữ. Ngôn ngữ của **từng đoạn chữ** được nhận
  diện riêng (ML Kit Language ID) nên màn hình trộn nhiều thứ tiếng vẫn dịch đúng; đoạn đã ở ngôn
  ngữ đích, phiên âm pinyin/furigana và chữ rác được bỏ qua. Tên mục/tên ứng dụng trên giao diện
  ("Shorts", "Reels", "Messenger"...) được giữ nguyên, không dịch theo nghĩa đen.
- Ghép dòng thành đoạn văn để dịch trọn câu; nhận biết bảng/danh sách để dịch từng ô.
- Làm sạch chữ OCR trước khi dịch: bỏ ký tự rác do đọc nhầm hình ảnh trong video, bỏ khoảng trắng
  thừa giữa chữ Hán/kana; chữ IN HOA toàn bộ được dịch ở dạng chữ thường rồi in hoa lại bản dịch.
- Bản dịch được vẽ đè đúng vị trí chữ gốc; chạm để đóng, nhấn giữ để sao chép.
- **Cài đặt hiển thị bản dịch**: nền trong suốt, màu nền, độ đậm nền, màu chữ, cỡ chữ (tự động/cố định),
  font chữ (12 kiểu), chữ đậm, viền chữ, khung viền – có xem trước trực tiếp.
- Có ô dịch văn bản nhập tay trong ứng dụng.

## AI dịch trên máy (offline)

Màn hình **AI dịch trên máy** (nút trên màn hình chính) cho phép dịch bằng mô hình AI chạy ngay trên
điện thoại qua [llama.cpp](https://github.com/ggml-org/llama.cpp) – không cần mạng, chữ trên màn hình
không gửi đi đâu.

| Mô hình | Dung lượng | Đặc điểm |
|---|---|---|
| HY-MT 1.5 · 1.8B (Tencent) | 1,1 GB | Chuyên dịch, 33 ngôn ngữ, nhanh, nhẹ (RAM ≥ 4 GB) |
| Gemma 4 E2B (Google) + mmproj | 3,4 GB | Nhìn được ảnh chụp: đọc lại chữ OCR sai/bỏ sót, dịch theo ngữ cảnh (RAM ≥ 6–8 GB) |

- **Dịch hay hơn**: với Gemma 4, cả màn hình được dịch trong một lần, mỗi đoạn bọc thẻ `<sN>` nên AI
  hiểu ngữ cảnh (phụ đề nối tiếp, hội thoại, xưng hô anh/em/tôi/bạn thống nhất, tên riêng chữ Hán đọc
  theo Hán Việt) mà bản dịch vẫn về đúng vị trí từng đoạn. HY-MT dịch từng đoạn bằng đúng mẫu prompt
  chính thức của mô hình (thử với mô hình thật: chính xác hơn gộp nhiều đoạn).
- **Nhận diện chữ thông minh hơn**: AI được dặn sửa lỗi OCR (thiếu dấu, nhầm rn/m, 0/O, chữ Kirin
  bị đọc thành La-tinh…). Với Gemma 4, khi dịch vùng chọn (nhấn giữ nút nổi) AI nhìn chính ảnh chụp
  để đọc lại chữ; khi OCR không thấy chữ nào (chữ nghệ thuật, truyện tranh) AI tự đọc ảnh và dịch.
- Đoạn AI bỏ sót/dịch hỏng được dịch lại riêng; tùy chọn dùng Google Dịch cho phần còn lại.
- Chạm nút nổi khi AI đang chạy để hủy. Mô hình được giải phóng khi dừng dịch hoặc máy thiếu RAM.
- Tải mô hình qua DownloadManager (chạy nền, có thông báo); có thể nhập file GGUF tự chọn.
- Chỉ máy 64-bit (arm64). Thư viện tự chọn nhân tính toán nhanh nhất của CPU (dotprod, i8mm, SVE, SME, KleidiAI).

## Bộ cài

GitHub Actions tự build sau mỗi lần push:

- [`apk/DichManHinh-arm64.apk`](apk/DichManHinh-arm64.apk) – cho điện thoại 64-bit (hầu hết máy từ
  2017 trở lại đây), nhẹ hơn;
- [`apk/DichManHinh.apk`](apk/DichManHinh.apk) – bản đầy đủ, chạy cả máy 32-bit (không có AI trên máy).

Yêu cầu Android 8.0 trở lên.

Bản iOS (iPhone/iPad, iOS 16.0 trở lên):

- [`ipa/DichManHinh.ipa`](ipa/DichManHinh.ipa) – bộ cài **chưa ký**: phải ký lại bằng AltStore,
  Sideloadly, TrollStore hoặc tài khoản Apple Developer rồi mới cài được, xem
  [hướng dẫn](ios/README.md#cài-bộ-cài-ipa-chưa-ký). iOS không cho vẽ đè lên ứng dụng khác nên bản
  iOS không có nút nổi: chụp màn hình rồi mở ứng dụng để dịch ảnh vừa chụp.

## Kiểm thử tự động

Workflow `E2E emulator` chạy trên emulator Android 14, 15, 16 với các kịch bản: dịch toàn màn hình,
dịch một ứng dụng, ép chia sẻ toàn màn hình, kiểu chữ tùy chỉnh, chọn vùng, ứng dụng chia sẻ bị ẩn,
màn hình cài đặt, đoạn văn tự xuống dòng, video học tiếng Trung (bảng từ vựng) và video tiếng Nga
(dựng lại từ ảnh chụp thực tế), thanh điều hướng có nhãn "Shorts", ứng dụng toàn màn hình có chữ sát
mép trên, AI trên máy (nạp thư viện, màn hình AI, chạy mô hình thật và giải phóng mô hình giữa lúc
đang sinh chữ). Unit test (`./gradlew testDebugUnitTest`) kiểm tra ghép đoạn, nhận diện chữ rác, định
tuyến ngôn ngữ, chuẩn hoá ảnh dòng chữ, tách/đọc lại ô chữ Hán, nhãn giao diện, chia lô yêu cầu dịch,
dựng prompt và đọc kết quả của AI, vòng đời mô hình AI (nạp, huỷ, giải phóng khi đang chạy).

Kết quả đợt kiểm thử gần nhất và danh sách lỗi đã sửa: [TEST_REPORT.md](TEST_REPORT.md).

Workflow `iOS` (máy macOS) kiểm tra kiểu, chạy XCTest trên Simulator (phần lõi và nhận dạng chữ
bằng Vision trên ảnh mẫu), dựng bản Release cho thiết bị thật, đóng gói và kiểm tra tĩnh file IPA.

Workflow `OCR lab` (chạy tay) ghi lại kết quả thô của ML Kit và của cả đường OCR trên ảnh mẫu để
phân tích khi cần chỉnh thuật toán.

Workflow `AI smoke (real models)` dựng `libscreenai.so` cho máy tính và chạy `LocalAiSmokeTest` với
mô hình thật (HY-MT 1.5, Gemma 4 E2B + đọc ảnh) – cùng đường đi Kotlin → JNI → llama.cpp như trên
điện thoại; bản dịch mẫu hiện trong Summary của workflow.

## Build thủ công

```bash
./gradlew assembleRelease
# -> app/build/outputs/apk/release/app-release.apk
# Cần Android NDK + CMake (llama.cpp tải tự động; dùng bản có sẵn: -PllamaSrc=/duong/dan/llama.cpp)
```

## Giấy phép dữ liệu đóng kèm

`app/src/main/assets/tessdata/rus.traineddata` lấy từ
[tessdata_fast](https://github.com/tesseract-ocr/tessdata_fast) (Apache-2.0).
