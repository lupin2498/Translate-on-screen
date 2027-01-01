# Mô hình nhận dạng chữ

Các tệp `.onnx` và `.txt` trong thư mục này lấy từ PP-OCRv5 và PP-OCRv6 của PaddlePaddle
(https://huggingface.co/PaddlePaddle), giấy phép Apache-2.0
(https://www.apache.org/licenses/LICENSE-2.0).

Thay đổi so với bản gốc: trọng số lưu dạng float16 thay cho float32; bảng ký tự tách từ `inference.yml` ra tệp `.txt`.
Tạo lại bằng `pwa-tests/build_models.py`.

| Tệp | Mô hình gốc | Dùng cho |
|---|---|---|
| `v6-tiny-det` | PP-OCRv6_tiny_det_onnx | tìm dòng chữ |
| `v6-tiny-rec` | PP-OCRv6_tiny_rec_onnx | chữ La-tinh (có dấu tiếng Việt), chữ Hán |
| `v6-small-rec` | PP-OCRv6_small_rec_onnx | tiếng Nhật |
| `v5-cyrillic-rec` | cyrillic_PP-OCRv5_mobile_rec_onnx | chữ Kirin (Nga, Ukraina…) |
| `v5-korean-rec` | korean_PP-OCRv5_mobile_rec_onnx | tiếng Hàn |
| `v5-thai-rec` | th_PP-OCRv5_mobile_rec_onnx | tiếng Thái |
| `v5-arabic-rec` | arabic_PP-OCRv5_mobile_rec_onnx | chữ Ả Rập |
| `v5-devanagari-rec` | devanagari_PP-OCRv5_mobile_rec_onnx | tiếng Hindi, Marathi, Nepal |
