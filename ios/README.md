# Dịch Màn Hình cho iOS

Bản iOS của ứng dụng Dịch Màn Hình: đọc chữ trên **ảnh chụp màn hình**, dịch bằng Google Dịch và
vẽ bản dịch đè lên đúng vị trí chữ gốc.

- Tên hiển thị: Dịch Màn Hình. Bundle id: `com.dichmanhinh.screentranslator`. Phiên bản 1.0 (1).
- Yêu cầu iOS 16.0 trở lên, chạy trên iPhone và iPad. Giao diện tiếng Việt, có chế độ sáng/tối.
- Bộ cài (chưa ký): [`ipa/DichManHinh.ipa`](../ipa/DichManHinh.ipa), do CI dựng lại sau mỗi lần đổi mã nguồn.

## Tính năng

- Chọn ngôn ngữ nguồn (mặc định "Tự nhận diện") và ngôn ngữ đích (mặc định tiếng Việt), cùng danh sách
  ngôn ngữ với bản Android; lựa chọn được ghi nhớ.
- Ba cách đưa ảnh vào: **Dịch ảnh chụp màn hình mới nhất** (cần quyền xem Thư viện ảnh),
  **Chọn ảnh** (không cần quyền), **Dán ảnh** từ bộ nhớ tạm.
- Màn hình kết quả: ảnh gốc với bản dịch vẽ đè từng khối chữ, phóng to/kéo, nút "Gốc" để so với ảnh
  ban đầu, chế độ danh sách (gốc → dịch), chạm một khối để xem bản gốc và sao chép, sao chép toàn bộ,
  chia sẻ hoặc lưu ảnh đã dịch.
- Cài đặt hiển thị bản dịch: nền trong suốt, lấy màu nền theo ảnh, màu nền, độ đậm của nền, khung
  viền, màu chữ, cỡ chữ tự động/cố định, font (hệ thống, có chân, đơn cách, bo tròn), chữ đậm, viền
  chữ; có ô xem trước.
- Nhận dạng chữ ngay trên máy bằng Vision, nhiều lượt cho màn hình lẫn nhiều hệ chữ (La-tinh có dấu,
  Kirin, chữ Hán, Nhật, Hàn); phiên âm nhỏ in phía trên chữ Hán (pinyin/furigana) được loại ra.
- Ghép dòng thành đoạn như bản Android, có xét thêm màu nền trên ảnh: tiêu đề trên băng màu và thân
  bài bên dưới thành hai đoạn riêng; mỗi ô của bảng là một đơn vị dịch; số thứ tự đầu hàng ("1。")
  được để nguyên, không đưa đi dịch.
- Nhận diện ngôn ngữ từng đoạn ngay trên máy: đoạn đã ở ngôn ngữ đích được giữ nguyên, chỉ đoạn tiếng
  nước ngoài mới gửi đi dịch.
- Ảnh không rời khỏi máy; chỉ phần chữ cần dịch được gửi tới Google Dịch.

## Khác với bản Android

- **Không có nút nổi, không dịch trực tiếp trên ứng dụng khác.** iOS không cho ứng dụng vẽ đè lên
  ứng dụng khác hay chụp màn hình của ứng dụng khác, nên bản iOS dịch theo ảnh chụp màn hình: chụp
  màn hình, mở Dịch Màn Hình rồi bấm "Dịch ảnh chụp màn hình mới nhất".
- **Chưa tích hợp Phím tắt (App Intents).** Bản này chưa có hành động "Dịch ảnh chụp màn hình" cho
  ứng dụng Phím tắt, nên chưa tạo được phím tắt "Chụp màn hình → Dịch" để gán vào Chạm mặt lưng hay
  nút Tác vụ. Cách nhanh nhất hiện có: vào Cài đặt > Trợ năng > Cảm ứng > Chạm vào mặt sau, gán
  "Chụp ảnh màn hình" cho thao tác chạm hai lần; chụp xong thì mở Dịch Màn Hình và bấm "Dịch ảnh
  chụp màn hình mới nhất".
- **Chưa có AI dịch trên máy** (bản Android có); bản iOS chỉ dịch qua Google Dịch nên cần mạng.
- Chưa có: tiện ích chia sẻ (Share Extension), phát màn hình (ReplayKit), hình trong hình.
- Nhận dạng chữ dùng Vision của Apple thay cho ML Kit/Tesseract.

## Cài bộ cài IPA chưa ký

`ipa/DichManHinh.ipa` **chưa được ký** nên không cài trực tiếp lên iPhone/iPad được. Cần ký lại
bằng một trong các cách:

- **AltStore** hoặc **Sideloadly** (máy tính + Apple ID miễn phí): mở file IPA bằng công cụ, đăng
  nhập Apple ID, công cụ tự ký và cài. Với Apple ID miễn phí, ứng dụng hết hạn sau 7 ngày và phải
  ký lại; sau khi cài cần vào Cài đặt > Cài đặt chung > Quản lý VPN & Thiết bị để tin cậy nhà phát
  triển, và bật Chế độ nhà phát triển (iOS 16 trở lên) nếu máy yêu cầu.
- **TrollStore** (chỉ một số phiên bản iOS hỗ trợ): mở IPA bằng TrollStore để cài vĩnh viễn.
- **Tài khoản Apple Developer** (trả phí): ký lại bằng chứng chỉ và hồ sơ cấp phép của bạn, hoặc mở
  mã nguồn bằng Xcode, chọn Team rồi chạy thẳng lên máy.

## Tự dựng

Cần macOS có Xcode 16 trở lên và [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
cd ios
xcodegen generate
open DichManHinh.xcodeproj
```

Kiểm thử chạy trên Simulator (`xcodebuild test -scheme DichManHinh -destination 'platform=iOS Simulator,name=iPhone 16'`).
CI (`.github/workflows/ios.yml`) chạy kiểm thử, dựng bản Release không ký cho thiết bị thật, đóng
gói và kiểm tra tĩnh IPA (`ios/ci/verify_ipa.py`) rồi lưu vào `ipa/DichManHinh.ipa`.

## Kiểm thử

Chạy bằng XCTest trên Simulator, tất cả nằm trong `DichManHinhTests`:

- Phần lõi: bản chuyển của các kiểm thử Android (ghép đoạn, làm sạch chữ, định tuyến ngôn ngữ, Google
  Dịch, chất lượng chữ nhận dạng) cùng kiểm thử riêng của bản iOS (hợp nhất các lượt nhận dạng, tìm
  phiên âm, màu nền và khung sát nét chữ, bố cục chữ dịch). Google Dịch được thử bằng `URLProtocol`
  giả nên không cần mạng.
- Vision thật trên hai ảnh mẫu trong `Fixtures/` (chép từ bộ kiểm thử Android): bảng 12 từ tiếng
  Trung có pinyin và ảnh bài viết tiếng Nga; kiểm tra nội dung đọc được, cách chia khối, ngôn ngữ
  nguồn và việc bỏ qua chữ tiếng Việt.
- Trọn tuyến ảnh → nhận dạng → đoạn → định tuyến ngôn ngữ → dịch (bộ dịch giả) → bố cục và vẽ.
  Thêm một kiểm thử gọi Google Dịch thật, tự bỏ qua khi mạng lỗi hoặc bị giới hạn.
- Chưa có kiểm thử giao diện (XCUITest): các màn hình chưa được chạy và chụp tự động trên Simulator.

CI ghi kết quả từng lượt (chữ đọc được trên ảnh mẫu, ảnh đã vẽ bản dịch, tóm tắt kiểm thử, kết quả
kiểm tra IPA) vào nhánh `ci-reports`, thư mục `<tên nhánh>/ios/ios-report`.

## Hạn chế đã biết

- Chưa có Phím tắt/App Intents, tiện ích chia sẻ, AI dịch trên máy (xem mục "Khác với bản Android").
- Biểu tượng giao diện nằm đè lên chữ bị đọc lẫn vào cuối dòng. Ở ảnh mẫu tiếng Nga, số lượt thích
  và số bình luận ở mép phải thành "сопернице и/ 20" và "путь5", khung của đoạn thân bài vì thế nới
  sang tận mép phải; bản dịch của Google không bị ảnh hưởng đáng kể.
- Bảng có các cột nằm sát nhau: hai ô cùng hàng có thể bị ghép làm một. Ở ảnh mẫu tiếng Trung, ô
  phiên âm và ô nghĩa của hàng 5 và 6 bị ghép ("may daน Không có khửa ỉ Có thể"), hàng 11 cũng vậy;
  chúng là tiếng Việt nên không được gửi đi dịch và không ảnh hưởng tới ảnh kết quả.
- Vision đọc sai vài chữ nhỏ bị biểu tượng che ở ảnh mẫu tiếng Trung ("Không đu", "KhôNg muốa",
  "Không đgha s®") và có ô phiên âm bị đọc thiếu dấu nên không nhận ra là tiếng Việt ("pú dao" được
  gửi đi với ngôn ngữ nguồn tự nhận diện; Google trả lại nguyên văn nên không vẽ gì).
- Phiên âm (pinyin) phía trên chữ Hán được che cùng với chữ Hán khi vẽ bản dịch.
- Chưa xử lý chữ viết dọc và chữ xoay nghiêng. Bố cục trên iPad chưa được tinh chỉnh riêng.

## Bố cục mã nguồn

- `DichManHinh/Core`: phần xử lý thuần (hợp nhất các lượt nhận dạng, ghép dòng thành đoạn, làm sạch
  chữ, định tuyến ngôn ngữ, gọi Google Dịch, bố cục chữ dịch, phân tích điểm ảnh: phiên âm, màu nền,
  nét chữ), không phụ thuộc giao diện.
- `DichManHinh/Platform`: Vision, NaturalLanguage, Thư viện ảnh, vẽ bản dịch lên ảnh.
- `DichManHinh/App`, `DichManHinh/UI`: trạng thái ứng dụng và các màn hình SwiftUI.
- `DichManHinhTests`: kiểm thử XCTest; `Fixtures`: ảnh mẫu dùng cho kiểm thử nhận dạng chữ.

## Chưa kiểm chứng trên thiết bị thật

Ứng dụng mới được dựng và kiểm thử trên Simulator của CI. Ở đó ứng dụng chỉ khởi chạy để làm nơi
chạy bộ kiểm thử; các màn hình chưa được thao tác hay chụp lại để soát bố cục. Chưa kiểm trên
iPhone/iPad thật: việc cài IPA sau khi ký lại, hộp thoại xin quyền Thư viện ảnh (toàn bộ/giới
hạn/từ chối), dán ảnh từ bộ nhớ tạm, lưu và chia sẻ ảnh, phóng to/kéo ảnh kết quả, tốc độ và độ
chính xác nhận dạng chữ trên máy thật (Vision trên máy thật có thể cho kết quả khác Simulator).
