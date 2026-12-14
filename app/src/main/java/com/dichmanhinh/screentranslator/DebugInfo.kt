package com.dichmanhinh.screentranslator

/** Trạng thái lần dịch gần nhất – dùng cho kiểm thử tự động và chẩn đoán lỗi. */
object DebugInfo {
    @Volatile var translateCalls = 0
    @Volatile var resultCount = 0
    @Volatile var lastBlocks = -1
    @Volatile var lastOriginals: List<String> = emptyList()
    @Volatile var lastTranslations: List<String> = emptyList()
    @Volatile var lastError: String? = null
    @Volatile var overlayShown = 0
    @Volatile var lastCapture: String? = null
    @Volatile var lastOcr: String? = null
    /** Số lần phải tải dữ liệu OCR từ mạng (dữ liệu đóng kèm trong bộ cài thì không tính). */
    @Volatile var ocrDownloads = 0
    @Volatile var lastUnits: List<UnitInfo> = emptyList()
    /** Bộ dịch đã dùng ở lần gần nhất ("google", "ai:<mô hình> ...") */
    @Volatile var lastEngine: String? = null
    /**
     * Thư mục lưu lại khung hình đã đưa vào nhận dạng chữ (chỉ kiểm thử tự động đặt; bình thường là null
     * nên không ghi gì). Khi một kịch bản đọc sai chữ, đây là bằng chứng ảnh chụp có đúng hay không.
     */
    @Volatile var shotDir: java.io.File? = null

    /** Một đoạn chữ: ngôn ngữ nhận diện được, cách xử lý (dịch/bỏ qua) và bản dịch. */
    data class UnitInfo(val original: String, val lang: String, val action: String, val translated: String?)
}
