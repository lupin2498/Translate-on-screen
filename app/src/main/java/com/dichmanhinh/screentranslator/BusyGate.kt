package com.dichmanhinh.screentranslator

/**
 * Canh một tài nguyên gốc (bộ nhận dạng Tesseract...) dùng từng lượt một nhưng có thể bị đóng từ luồng
 * khác khi một lượt còn đang chạy ở luồng nền. Thu hồi ngay lúc đó sẽ giải phóng vùng nhớ mà mã gốc còn
 * đang dùng (sập ứng dụng), nên [close] chỉ đánh dấu và [end] của lượt đang chạy mới thu hồi.
 * [recycle] luôn được gọi trong khoá của cổng, không bao giờ chạy cùng lúc với một lượt dùng.
 */
internal class BusyGate(private val recycle: () -> Unit) {
    private var busy = false
    private var closed = false

    /** Bắt đầu một lượt dùng; false nếu đã đóng (không được dùng tài nguyên nữa). */
    @Synchronized
    fun begin(): Boolean {
        if (closed) return false
        busy = true
        return true
    }

    /** Kết thúc lượt dùng đã [begin]; thu hồi tài nguyên nếu trong lúc đó đã có lệnh đóng. */
    @Synchronized
    fun end() {
        busy = false
        if (closed) recycle()
    }

    /** Đóng hẳn. Đang có lượt dùng thì lượt đó thu hồi khi xong; không thì thu hồi ngay. */
    @Synchronized
    fun close() {
        if (closed) return
        closed = true
        if (!busy) recycle()
    }

    val isClosed: Boolean @Synchronized get() = closed
}
