# HY-MT 1.5 · 1.8B (Tencent) 

Nạp: 512 ms · arch=hunyuan-dense;desc=hunyuan-dense 1.8B Q4_K - Medium;ctx=4096;params=1791080448;vision=0;template={% if messages[0]['role'] == 'system' %}{% set l · vision=false

## Giao diện + phụ đề tiếng Trung — 4645 ms, 6 lượt gọi, prompt 21 tok (dùng lại 19) 79ms, sinh 5 tok 265ms (18.9 tok/s)

- `设置` → Thiết lập
- `账号与安全` → Tài khoản và An ninh
- `我们明天去北京看李老师吧。` → Ngày mai chúng ta hãy đến Bắc Kinh để gặp thầy Lý nhé.
- `他说你不用担心，一切都会好起来的。` → Anh ấy nói rằng bạn không cần phải lo lắng, mọi chuyện sẽ ổn thôi.
- `确定` → Xác định rõ ràng
- `取消` → Hủy bỏ

## Tiếng Nga (có chữ OCR đọc nhầm La-tinh) — 2604 ms, 3 lượt gọi, prompt 27 tok (dùng lại 12) 103ms, sinh 15 tok 839ms (17.9 tok/s)

- `Пpивeт, кaк дeлa?` → Chào bạn, bạn khỏe không?
- `Сегодня мы будем изучать новые слова` → Hôm nay, chúng ta sẽ học những từ mới.
- `Нажмите кнопку «Продолжить»` → Hãy nhấn vào nút “Tiếp tục”.

## Tiếng Anh có lỗi OCR — 3027 ms, 4 lượt gọi, prompt 14 tok (dùng lại 12) 77ms, sinh 4 tok 253ms (15.8 tok/s)

- `Tap here to contiune` → Hãy nhấn vào đây để tiếp tục.
- `Your account has been successfuly verifed` → Hồ sơ của bạn đã được xác thực thành công.
- `Download the latest verslon of the app` → Hãy tải về phiên bản mới nhất của ứng dụng này.
- `Settings` → Các thiết lập

## Nhật + Hàn — 2083 ms, 3 lượt gọi, prompt 27 tok (dùng lại 12) 106ms, sinh 17 tok 916ms (18.6 tok/s)

- `今日は天気がいいですね。` → Hôm nay thời tiết thật tốt phải không?
- `ログイン` → Đăng nhập
- `안녕하세요, 만나서 반갑습니다.` → Xin chào bạn, thật vui được gặp lại bạn.

## Hội thoại nhiều câu (ngữ cảnh, xưng hô) — 3668 ms, 3 lượt gọi, prompt 26 tok (dùng lại 19) 89ms, sinh 22 tok 1208ms (18.2 tok/s)

- `哥哥，你什么时候回来？` → Anh trai ơi, anh sẽ trở về vào lúc nào?
- `我下个月就回家了，你要好好照顾妈妈。` → Tôi sẽ trở về nhà vào tháng sau, bạn phải chăm sóc mẹ thật tốt.
- `知道了，你也要注意身体！` → Hiểu rồi, bạn cũng cần chú ý đến sức khỏe của mình nữa!

