# Sổ tay kiểm thử: Translate-on-screen (Dịch Màn Hình)
<!-- Agent test-fix-bug tự cập nhật sau mỗi lần chạy. -->
## Lệnh và môi trường
- Phiên cloud không build Android tại chỗ được (dl.google.com, jitpack.io bị chặn). Build + unit test + APK: workflow `build-apk.yml`; giả lập API 34/35/36: `e2e-emulator.yml` (25–30 phút); mô hình AI thật: `ai-smoke.yml`; iOS: `ios.yml` (chỉ chạy khi `ios/**` đổi); OCR trên ảnh mẫu: `ocr-lab.yml` (chạy tay).
- Xem CI: `gh api "repos/<chủ>/Translate-on-screen/actions/runs?branch=<nhánh>&per_page=8"`; log của một job: `gh api repos/<chủ>/Translate-on-screen/actions/jobs/<id>/logs`.
- Báo cáo chi tiết của CI nằm ở nhánh `ci-reports`: `git fetch -q origin ci-reports:refs/remotes/origin/ci-reports` rồi `git show origin/ci-reports:<nhánh, đổi / thành _>/e2e-api35/e2e-report/console-api35.txt`.
- Unit test Kotlin thuần chạy tại chỗ bằng kotlinc đi kèm Gradle (`/opt/gradle-*/lib/kotlin-compiler-embeddable-*.jar`) + JUnit + `kotlinx-coroutines-core-jvm`: biên dịch các file không phụ thuộc Android (LangRouting, ParagraphBuilder, TextPrep, LineOcr, HanCells, UiLabels, BusyGate, `ai/NativeBackend`, `ai/ModelSlot`, `ai/AiTranslator`...) cùng test của chúng. File dùng `org.json` (GoogleTranslator) không biên dịch tại chỗ được, chỉ chạy trong Gradle.
- Lần đẩy mới lên nhánh huỷ lượt E2E đang chạy: gom thay đổi rồi đẩy một lần.
- Phiên cloud không tải được artifact của CI (máy chủ lưu trữ bị chặn). Kịch bản E2E lỗi tự kèm bằng chứng vào `ci-reports`: `e2e-api<NN>/e2e-report/shots/<kịch bản>/` (ảnh màn hình, `ocr-input-*.jpg` = khung hình ứng dụng đã đọc, cây giao diện, `windows.txt`); log có dòng `latin '...' box=...` và `unit ... rect=...`.
- Chạy lại E2E không cần commit: `gh api -X POST repos/<chủ>/Translate-on-screen/actions/workflows/e2e-emulator.yml/dispatches -f ref=<nhánh>`.
- Commit chỉ đổi `**.md`, `apk/**`, `ipa/**`, `.test-fix-bug/**` không kích hoạt workflow Android.

## Bẫy của dự án
- [2026-12-14] Agent hết hạn mức giữa chừng 2 lượt liền vì ngữ cảnh đầy và bị nén lại liên tục (đọc log CI dài, file nguồn lớn) → luôn cắt đầu ra (`head`, `cut -c1-200`, `grep` có chọn lọc), không `cat` log CI; ghi ma trận nghi vấn lỗi ra file ngay khi có. (bằng chứng: 21 lần nén ngữ cảnh trong 2 giờ 14 phút)
- [2026-12-14] `cd` vào thư mục con trong lệnh Bash làm đổi thư mục làm việc của cả phiên → dùng đường dẫn tuyệt đối.
- [2026-12-14] API 34 trên giả lập không có lựa chọn "Một ứng dụng" trong hộp thoại chia sẻ: `singleApp`, `singleAppHidden` bị bỏ qua có chủ đích (assumeTrue), không phải lỗi.
- [2026-12-14] Test tương tranh với dispatcher giả chậm: coroutine canh huỷ phải khởi động `UNDISPATCHED` trên `Dispatchers.Default`, nếu không nó bị huỷ trước khi kịp chạy và lệnh dừng không tới mã gốc. (bằng chứng: `NativeBackendTest.cancellingTheCallerStopsTheEngine` đỏ → xanh)
- [2026-12-14] Kotlin của dự án là 1.9.24: không dùng `catch (_: ...)` hay cú pháp của 2.x; biên dịch tại chỗ với `-language-version 1.9`.
- [2026-12-14] Chuyển `OcrEngine.recognize` sang luồng nền làm 5 bộ nhận dạng ML Kit được giao việc theo thứ tự ngẫu nhiên → bộ La-tinh đọc thiếu chữ cuối dòng ("cook" → "co") trên 2/3 bản Android. Giữ thứ tự giao việc cố định (La-tinh trước). Độ tin cậy của cùng một dòng vẫn lệch nhẹ giữa các lượt (0,826 / 0,832): kết quả ML Kit phụ thuộc tải lúc chạy, chưa loại trừ hẳn. Mọi thay đổi "chỉ đổi luồng" quanh ML Kit đều phải chạy lại E2E. (bằng chứng: lượt 49197000829 đỏ; 49202556648, 49205528763 xanh)
- [2026-12-14] Ứng dụng mẫu toàn màn hình: Android hiện hộp "Viewing full screen" che nội dung (API 35/36 còn che cửa sổ ứng dụng khỏi cây trợ năng) → `settings put secure immersive_mode_confirmations confirmed` trước khi mở, và bấm "Got it" nếu vẫn hiện.

## Bản đồ phủ
- Vòng đời mô hình AI (`NativeBackend`, `ModelSlot`): 34 unit test với bộ máy giả `AiEngineFakes` + `aiOnDevice` trên giả lập (mô hình thật 90 MB, có bước giải phóng giữa lúc sinh chữ); còn thiếu mô hình lớn trên máy thật.
- OCR: unit test thuần (LineOcr, HanCells, OcrQuality, ParagraphBuilder, UiLabels, BusyGate) + kịch bản ảnh mẫu trên giả lập (`videoTableChinese`, `videoRussianCyrillic`, `uiLabelsKept`, `fullscreenTopText`); còn thiếu dừng dịch vụ giữa lúc Tesseract chạy trên thiết bị.
- Chụp màn hình: `entireScreen`, `entireScreenForced`, `singleApp`, `singleAppHidden`, `regionSelect`; còn thiếu xoay màn hình và Android 8–13.
- Giao diện: `settingsScreen`, `aiSettingsScreen`, `styledOverlay`; còn thiếu nhập mô hình GGUF (SAF), xoá mô hình khi đang chạy thử, bấm đúp nút Bắt đầu.
- iOS: 137 XCTest + luồng dịch ảnh mẫu trên Simulator; chưa rà soát tương tranh.

## Việc còn treo
- [ ] Khung bản dịch dài phủ lên đoạn bên dưới (`BlockRenderer.layout` chỉ đẩy lên khi tràn đáy).
- [ ] Chạy E2E trên API thấp hơn 34 (minSdk 26).
- [ ] Test nhập file GGUF sai định dạng khi đang tải dở (cần ContentResolver giả).
- [ ] Mã phiên bản bộ cài vẫn là 1 qua các lần xuất (chờ người dùng quyết định cách đánh số).
- [ ] Rà soát tương tranh bản iOS (`TranslationJob`, `AppModel`).

## Ghi nhanh
- (trống)

## Nhật ký
- [2026-12-14] toàn diện · mã `03a74fc` · unit 139/139 · E2E API 34: 13/13 (+2 bỏ qua), 35: 15/15, 36: 15/15, hai lượt liền (49202556648, 49205528763) · AI smoke đạt (49196450428) · iOS 137/137 (mã không đổi) · 19 lỗi đã sửa · báo cáo: `TEST_REPORT.md`.
