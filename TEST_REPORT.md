# Báo cáo kiểm thử – Dịch Màn Hình (Android + iOS)

Đợt kiểm thử và sửa lỗi toàn diện ngày 13–14/12/2026 trên nhánh `claude/android-screen-translator-app-kkrbch`.

## 1. Kết quả

| Tầng | Kết quả | Ghi chú |
|---|---|---|
| Unit test Android (JVM, Gradle) | 139/139 đạt | 15 lớp test, 41 test mới trong đợt này; 3 test dùng mô hình AI thật chạy ở dòng "Mô hình AI thật" |
| Giả lập Android 14 (API 34) | 13/13 đạt, 2 bỏ qua | 2 kịch bản "Một ứng dụng" bị bỏ qua có chủ đích: hộp thoại chia sẻ của ảnh hệ thống này không có lựa chọn đó |
| Giả lập Android 15 (API 35) | 15/15 đạt | |
| Giả lập Android 16 (API 36) | 15/15 đạt | |
| Mô hình AI thật trên máy chủ CI | đạt | llama.cpp với Gemma 4 E2B (Q4) và HY-MT 1.5 1.8B (Q4_K_M) |
| Unit test iOS (XCTest) | 137/137 đạt | trình giả lập iPhone; mã iOS không đổi trong đợt này |
| Luồng dịch iOS trên ảnh mẫu | đạt | video tiếng Trung 12/12 từ, video tiếng Nga dịch đủ tiêu đề và thân bài |

- Mã đã kiểm: commit `03a74fc`.
- Lượt CI: Build APK 49202556641, E2E emulator 49202556648 và 49205528763 (chạy lại trên cùng
  mã, cả hai lượt đều đạt), AI smoke 49196450428 (chạy ở commit
  `72929a2`; từ đó tới `03a74fc` phần AI không đổi), iOS 49106215979.
- Chế độ: toàn diện. Agent `test-fix-bug` được gọi 2 lượt (11:33–12:05 và 14:50–17:04 UTC ngày 13/12), cả hai
  lượt dừng giữa chừng vì hết hạn mức sử dụng. Agent để lại ma trận 21 nghi vấn lỗi, 34 unit test mới cho vòng
  đời mô hình AI và bằng chứng 19/34 test đó đỏ trên mã cũ. Phiên chính làm tiếp theo ma trận đó: sửa mã, bổ
  sung test, chạy CI và viết báo cáo này.

## 2. Phạm vi và phương pháp

- Phạm vi: toàn bộ ứng dụng Android (dịch vụ chụp màn hình, OCR ML Kit + Tesseract, Google Dịch, AI trên máy
  qua llama.cpp/JNI, các màn hình cài đặt). Bản iOS chỉ rà soát tĩnh các cấu trúc dễ gây sập; không đổi mã.
- Săn lỗi theo danh mục: vòng đời tài nguyên gốc (bộ nhớ mô hình, bộ nhận dạng), tương tranh giữa luồng giao
  diện và luồng nền, huỷ giữa chừng, thoát sớm, thao tác lặp (bấm đúp), dữ liệu tải dở, cấu hình gói cài.
- Mỗi lỗi sửa tận gốc và có test hồi quy khi viết được test tự động; lỗi chỉ tái hiện được trên máy thật hoặc
  phụ thuộc giao diện hệ thống thì ghi rõ "rà soát mã".
- Lỗi vòng đời mô hình AI được kiểm bằng "bộ máy giả" (`AiEngineFakes`): mô phỏng đúng hành vi của mã gốc
  (khoá từng mô hình, cờ huỷ bị xoá khi bắt đầu sinh chữ, giải phóng phải chờ) và ghi lại mọi lệnh gọi vào mô
  hình đã giải phóng. Trên mã cũ 19/34 test đỏ; trên mã mới 34/34 xanh, lặp 12 lần đều xanh.
- Giả lập: 15 kịch bản đầu-cuối trên Android 14/15/16 (chụp màn hình thật qua MediaProjection, ML Kit và
  Tesseract thật, Google Dịch thật, mô hình AI thật cỡ nhỏ). Mới trong đợt này: kịch bản ứng dụng toàn màn
  hình có chữ sát mép trên; bước giải phóng mô hình AI giữa lúc đang sinh chữ (trong `aiOnDevice`); kiểm tra dữ
  liệu chữ Kirin lấy từ bộ cài, không tải từ mạng (trong `videoRussianCyrillic`).
- Kịch bản lỗi trên CI nay tự kèm bằng chứng vào nhánh `ci-reports`: ảnh màn hình, khung hình ứng dụng đã đưa
  vào nhận dạng, khung từng dòng chữ, cây giao diện.

## 3. Lỗi đã sửa

| # | Mức độ | Lỗi (người dùng thấy) | Nguyên nhân | Cách sửa | Test hồi quy |
|---|---|---|---|---|---|
| 1 | Nghiêm trọng | Ứng dụng có thể sập khi dừng dịch, xoá mô hình hoặc máy báo thiếu bộ nhớ đúng lúc AI đang sinh chữ | Bộ nhớ mô hình bị trả trong khi luồng khác còn gọi vào mã gốc bằng con trỏ cũ (đọc thống kê, huỷ, sinh chữ) | `NativeBackend`: mọi lệnh gọi mã gốc đi qua một khoá trạng thái; đóng mô hình báo dừng, chờ lượt sinh chữ trả về rồi mới giải phóng | `NativeBackendTest` (17), `aiOnDevice` bước 1b trên giả lập |
| 2 | Cao | Bấm huỷ AI có lúc không dừng, AI chạy tới hết | Lệnh huỷ gửi trước lúc mã gốc xoá cờ huỷ thì bị mất | Tín hiệu dừng được lặp lại cho tới khi lượt sinh chữ kết thúc | `NativeBackendTest.cancelSentBeforeTheEngineClearsItsFlagIsRepeated` |
| 3 | Cao | Hao 1–3 GB RAM: mô hình nạp xong nhưng không ai giữ; đổi mô hình có lúc hai mô hình cùng nằm trong bộ nhớ | Người gọi bị huỷ giữa lúc nạp làm rơi mô hình vừa nạp; mô hình mới được nạp trước khi mô hình cũ trả xong bộ nhớ | `ModelSlot` (mới): một ô chứa duy nhất, nạp tuần tự, chờ mô hình cũ trả bộ nhớ, giải phóng giữa lúc nạp thì bỏ kết quả nạp | `ModelSlotTest` (17) |
| 4 | Cao | Ứng dụng có thể sập khi bấm Dừng lúc đang đọc chữ Nga/Thái/Ả Rập... | Bộ nhận dạng Tesseract bị thu hồi khi một lượt nhận dạng còn chạy ở luồng nền | `BusyGate`: lệnh đóng chỉ đánh dấu, lượt đang chạy thu hồi khi xong; sau khi đóng không tạo lại bộ nhận dạng | `BusyGateTest` (6) |
| 5 | Trung bình | Chạm nút nổi để huỷ lượt dịch làm dừng nhầm lượt "Chạy thử" ở màn hình AI; máy báo thiếu bộ nhớ thì mô hình bị giật khỏi màn hình đang dùng | Lệnh huỷ và lệnh giải phóng tác động lên cả mô hình thay vì lượt của người gọi | Mỗi nơi chỉ huỷ lượt của mình; thiếu bộ nhớ chỉ nhả mô hình khi không ai dùng | `cancellingAQueuedGenerationLeavesTheRunningOneAlone`, `trimWhileGeneratingKeepsTheModel` |
| 6 | Trung bình | Xoá mô hình khi nó đang nạp dở hoặc đang chạy thử: mô hình vẫn chiếm bộ nhớ | Chỉ xét mô hình đã nạp xong | Xét cả mô hình đang nạp; dừng lượt thử trước khi giải phóng | `releaseWhileLoadingDropsTheModel` |
| 7 | Trung bình | Video, trò chơi toàn màn hình: chữ sát mép trên không được dịch | Mọi chữ trong dải thanh trạng thái bị coi là đồng hồ/biểu tượng hệ thống, kể cả khi thanh trạng thái đang ẩn | Hỏi hệ thống thanh trạng thái có đang hiện không (Android 11+) | Kịch bản giả lập `fullscreenTopText` (đạt trên cả 3 bản Android) |
| 8 | Trung bình | Nhập nhầm một file không phải mô hình (trùng tên file trong danh mục) làm mất phần mô hình đang tải dở | Lượt tải bị dừng và file tải dở bị xoá trước khi kiểm tra file nhập | Chỉ dừng lượt tải sau khi file nhập đã chép xong và đúng định dạng | Rà soát mã |
| 9 | Trung bình | Nhập đè file mô hình mới cùng tên: vẫn chạy mô hình cũ tới khi mở lại ứng dụng | Mô hình đang nạp được nhận diện chỉ bằng tên file | Nhận diện thêm bằng kích thước và giờ sửa của file | `ModelSlotTest` (đổi khoá thì nạp lại) |
| 10 | Thấp | Nút nổi khựng khi màn hình có nhiều chữ Hán/chữ Kirin | Phần xử lý ảnh của OCR chạy trên luồng giao diện | Chạy nhận dạng ở luồng nền | Toàn bộ kịch bản giả lập |
| 11 | Trung bình | Chữ cuối dòng có lúc bị đọc thiếu ("how to cook rice" thành "how to co rice") | Phát sinh từ chính bản sửa số 10: ở luồng nền, 5 bộ nhận dạng ML Kit được giao việc cùng lúc theo thứ tự ngẫu nhiên, và kết quả của bộ La-tinh đổi theo thứ tự đó | Giao việc lần lượt theo thứ tự cố định (La-tinh trước) như trước khi chuyển luồng; các bộ vẫn chạy song song | `uiLabelsKept`: đỏ trên 2/3 bản Android ở commit `5e27394`, xanh 3/3 ở `03a74fc` trong cả hai lượt chạy |
| 12 | Thấp | Lần đầu đọc chữ Kirin có lúc thất bại khi hai lượt chạy sát nhau | Hai lượt cùng chép/tải dữ liệu ngôn ngữ ghi đè lên một file tạm | Chép/tải từng lượt một | `videoRussianCyrillic` (xoá dữ liệu trước khi chạy, kiểm tra không tải từ mạng) |
| 13 | Thấp | Xoay màn hình rồi bấm dịch ngay: báo "không chụp được" | Bề mặt chụp mới chưa nhận khung hình nào | Chờ khung hình đầu tiên (tối đa 1 giây) | Rà soát mã |
| 14 | Thấp | Bấm đúp "Bắt đầu" mở hai hộp thoại xin quyền; bấm "Dịch" nhiều lần thì kết quả cũ đè kết quả mới; có lúc hiện "Lỗi: null" | Không chặn thao tác lặp; lượt cũ không bị huỷ; thông báo lấy thẳng từ ngoại lệ | Chặn bấm lặp trong 0,8 giây; bỏ lượt cũ; dùng tên lỗi khi không có thông báo | Rà soát mã |
| 15 | Thấp | Trạng thái tải mô hình nháy "file tải về bị lỗi" | Luồng giao diện và luồng nền cùng hoàn tất một lượt tải | Tuần tự hoá bước hoàn tất | Rà soát mã |
| 16 | Thấp | Google Dịch lỗi tạm thời (429, 5xx) có thể không được thử lại đúng | Quyết định thử lại bằng cách dò chuỗi trong thông báo | Quyết định theo mã HTTP | `GoogleTranslatorTest.onlyTemporaryServerErrorsAreRetried` |
| 17 | Thấp | Sao lưu tự động của Android không lưu được cài đặt của ứng dụng | File mô hình vài GB nằm trong vùng sao lưu làm vượt hạn mức 25 MB | Luật sao lưu: chỉ sao lưu cài đặt | Kiểm tra khi đóng gói |
| 18 | Thấp | Khung bản dịch của ô chữ hẹp sát mép phải bị cắt | Khung được nới rộng về bên phải ra ngoài màn hình | Đẩy khung sang trái cho vừa màn hình | Rà soát mã |
| 19 | Thấp | Tốn bộ nhớ tạm khi ảnh chụp trống hoặc vùng chọn không hợp lệ | Ảnh chụp không được thu hồi ở nhánh thoát sớm | Thu hồi ảnh trước khi thoát | Rà soát mã |

Ghi chú cho lỗi 11: bằng chứng là thống kê các lượt chạy (đọc đúng 9/9 lượt khi bộ La-tinh được giao việc
trước, 1/3 khi thứ tự ngẫu nhiên, 6/6 sau khi cố định lại thứ tự); cơ chế bên trong ML Kit chưa xác định được.
Lỗi này không có trong bộ cài nào đã gửi: nó bị kịch bản giả lập chặn lại trước khi xuất.

Năm hạn chế của bản trước (đã sửa ở các commit trước trong cùng nhánh, kiểm lại trong đợt này): chữ Hán nhỏ có
viền (`videoTableChinese`: 12/12 ô), chữ Nga sai ký tự và dòng bị cắt, tiêu đề chữ trắng trên nền đỏ
(`videoRussianCyrillic`), tên mục giao diện bị dịch nghĩa đen (`uiLabelsKept`), dịch chữ Kirin lần đầu không cần
mạng (`videoRussianCyrillic` nay kiểm tra thêm: dữ liệu lấy từ bộ cài, không tải từ mạng).

## 4. Kiểm tra gói cài

| File | Dung lượng | Kiểm tra tĩnh |
|---|---|---|
| `apk/DichManHinh-arm64.apk` | 25,7 MB | zip toàn vẹn (1054 mục); chỉ `arm64-v8a`; có `assets/tessdata/rus.traineddata` (3,9 MB); chữ ký APK v2 |
| `apk/DichManHinh.apk` | 32,6 MB | zip toàn vẹn (1062 mục); `arm64-v8a` + `armeabi-v7a`; cùng nội dung và chữ ký |
| `ipa/DichManHinh.ipa` | 0,43 MB | zip toàn vẹn; `arm64`, iOS 16.0 trở lên; mã gói `com.dichmanhinh.screentranslator`; chưa ký |

- Hai file APK do CI dựng từ commit `03a74fc` (bản phát hành, đã ký). Chứng thư ký trùng với các bản đã gửi
  trước (SHA-256 `08d69017…a584e7`) nên cài đè lên bản cũ được, không mất cài đặt.
- IPA dựng từ commit `5756dfd` bằng CI macOS (lượt 49106215979); mã iOS không đổi từ đó.
- Phiên bản: Android 1.0 (mã 1), iOS 1.0 (1).

## 5. Lỗi còn lại và hạn chế đã biết

- Bản dịch dài hơn nhiều so với chữ gốc có thể làm khung bản dịch phủ lên đoạn bên dưới (Android).
- Mã phiên bản của bộ cài Android vẫn là 1 (1.0) qua các lần xuất; cài đè vẫn được vì cùng chữ ký.
- Nạp mô hình AI không dừng giữa chừng được: bấm huỷ lúc đang nạp thì nút nổi bận tới khi nạp xong.
- Ở chế độ tự nhận ngôn ngữ, 5 bộ nhận dạng ML Kit chạy song song trên cùng một ảnh. Kết quả đọc chữ phụ
  thuộc cách phối hợp này (lỗi 11); đã cố định thứ tự và có kịch bản canh, nhưng chưa loại trừ hẳn được vì
  cơ chế nằm trong thư viện của Google.
- iOS: không có nút nổi và không có AI trên máy (giới hạn của hệ điều hành); bộ cài IPA chưa ký.

## 6. Chưa kiểm được ở môi trường này

- Điện thoại thật: mọi kết quả ở trên là trên giả lập (Android 14–16, iPhone Simulator). Android 8–13 chưa chạy.
- AI trên máy với mô hình lớn (1–3 GB) trên điện thoại: thời gian nạp, tốc độ, hành vi khi máy thiếu bộ nhớ.
- Xoay màn hình, chế độ "Một ứng dụng" trên Android 14, hộp thoại xin quyền của từng hãng máy.
- Cài IPA lên iPhone (cần ký bằng AltStore, Sideloadly, TrollStore hoặc tài khoản Apple Developer).

Nên tự thử trên máy thật: (1) bật AI trên máy, bấm dịch rồi bấm Dừng ngay khi AI đang chạy, lặp vài lần;
(2) dịch một video tiếng Nga rồi bấm Dừng khi vòng tròn còn quay; (3) mở video toàn màn hình có chữ ở mép
trên; (4) xoay ngang rồi bấm dịch ngay.

## 7. Giả định và quyết định

- Không đổi mã phiên bản, khoá ký và mã định danh gói.
- Không chạy lại agent `test-fix-bug` lần thứ ba: hai lượt trước đều hết hạn mức giữa chừng vì ngữ cảnh của
  agent bị đầy và nén lại liên tục; phần việc còn lại được làm trong phiên chính theo đúng ma trận của agent.
- Kịch bản `fullscreenTopText` đánh dấu "đã xem" hộp hướng dẫn "Viewing full screen" của Android trước khi
  chạy: hộp này chỉ hiện một lần trên máy thật và che nội dung cần đọc, không thuộc ứng dụng.

## 8. Nhánh, commit, file

- Nhánh: `claude/android-screen-translator-app-kkrbch`.
- Commit của đợt này: `72929a2` (vòng đời mô hình AI, OCR khi dừng dịch, các lỗi rà soát), `5e27394` (khung bản
  dịch sát mép phải, sổ tay), `03a74fc` (thứ tự giao việc cho bộ nhận dạng, kịch bản toàn màn hình, chẩn đoán CI).
- Sổ tay kiểm thử cho các đợt sau: `.test-fix-bug/SO-TAY.md`, `.test-fix-bug/KINH-NGHIEM-CHUNG.md`.
