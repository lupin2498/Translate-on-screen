package com.dichmanhinh.screentranslator.ai

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/**
 * Khe giữ MỘT mô hình AI dùng chung cho cả ứng dụng (dịch vụ dịch màn hình, màn hình chính, màn hình
 * cài đặt). Khóa [K] nhận diện mô hình (mã + đường dẫn file). Không dùng API Android (kiểm thử trên JVM).
 *
 * Các bảo đảm:
 *  - không lúc nào có hai mô hình cùng nằm trong bộ nhớ: mô hình cũ trả xong bộ nhớ rồi mới nạp mô hình mới;
 *  - đổi mô hình / giải phóng giữa lúc đang sinh chữ: báo dừng, chờ lượt sinh trả về rồi mới giải phóng;
 *  - người gọi bị hủy giữa lúc nạp: mô hình vừa nạp vẫn nằm trong khe (không thành mồ côi trong bộ nhớ);
 *  - [release] giữa lúc nạp: mô hình nạp xong bị bỏ ngay, người đang chờ nhận lỗi "đã được giải phóng".
 */
internal class ModelSlot<K : Any>(private val io: CoroutineDispatcher = Dispatchers.IO) {

    /** Mỗi lúc một lượt nạp/đổi mô hình; người gọi sau xếp hàng ở đây. */
    private val loading = Mutex()

    private val lock = ReentrantLock()
    private val changed = lock.newCondition()

    // Các biến dưới đây chỉ đọc/ghi khi giữ [lock]
    private var backend: NativeBackend? = null
    private var key: K? = null
    private var loadingKey: K? = null

    /** Tăng mỗi lần [release]: lượt nạp đang dở biết mô hình của mình không còn được cần. */
    private var epoch = 0

    /** Số mô hình đang trả bộ nhớ trên luồng riêng. */
    private var freeing = 0

    /** Mô hình đang nằm trong khe (null khi trống hoặc đang nạp). */
    val current: NativeBackend? get() = lock.withLock { backend }

    /** Khe đang giữ – hoặc đang nạp dở – một mô hình khớp [match]. */
    fun holds(match: (K) -> Boolean): Boolean = lock.withLock {
        (backend != null && key?.let(match) == true) || loadingKey?.let(match) == true
    }

    /**
     * Trả mô hình ứng với [key], nạp bằng [load] nếu khe đang trống hoặc giữ mô hình khác.
     * [load] chạy trên [io] và không bị ngắt giữa chừng: người gọi bị hủy thì mô hình nạp xong vẫn được giữ lại.
     */
    suspend fun obtain(key: K, load: () -> NativeBackend): NativeBackend = loading.withLock {
        reuse(key) ?: withContext(io) { switchTo(key, load) }
    }

    private fun reuse(key: K): NativeBackend? = lock.withLock {
        if (this.key == key) backend else null
    }

    /** Chạy trên luồng nền, giữ [loading]: nhả mô hình cũ, chờ bộ nhớ được trả, rồi nạp mô hình mới. */
    private fun switchTo(key: K, load: () -> NativeBackend): NativeBackend {
        val old: NativeBackend?
        val mine: Int
        lock.lock()
        try {
            mine = epoch
            old = backend
            backend = null
            this.key = null
            loadingKey = key
        } finally {
            lock.unlock()
        }
        try {
            old?.close()
            awaitFreed()
            if (!stillWanted(mine)) throw AiException(NativeBackend.RELEASED)
            val fresh = load()
            val kept = lock.withLock {
                if (epoch == mine) {
                    backend = fresh
                    this.key = key
                    true
                } else false
            }
            if (!kept) {
                fresh.close()
                throw AiException(NativeBackend.RELEASED)
            }
            return fresh
        } finally {
            lock.withLock { loadingKey = null }
        }
    }

    private fun stillWanted(mine: Int): Boolean = lock.withLock { epoch == mine }

    private fun awaitFreed() = lock.withLock {
        while (freeing > 0) changed.await()
    }

    /** Dừng lượt sinh đang chạy trên mô hình trong khe (nếu có). */
    fun cancel() {
        current?.cancel()
    }

    /**
     * Bỏ mô hình: báo dừng lượt sinh đang chạy rồi trả bộ nhớ trên luồng riêng (không chặn luồng gọi).
     * Lượt nạp đang dở cũng bị bỏ khi nạp xong.
     */
    fun release() {
        val b = lock.withLock {
            epoch++
            detach()
        }
        if (b != null) freeAsync(b)
    }

    /**
     * Hệ thống thiếu bộ nhớ: nhả mô hình nếu không ai đang dùng. Đang sinh chữ hoặc đang nạp thì giữ nguyên
     * (rút mô hình khỏi tay người đang dùng chỉ làm hỏng lượt dịch mà không cứu được bộ nhớ ngay).
     */
    fun trim() {
        val b = lock.withLock {
            if (backend?.inUse != false) return
            detach()
        }
        if (b != null) freeAsync(b)
    }

    /** Gọi khi giữ [lock]: tách mô hình khỏi khe và ghi nhận một lượt trả bộ nhớ sắp chạy. */
    private fun detach(): NativeBackend? {
        val b = backend
        backend = null
        key = null
        if (b != null) freeing++
        return b
    }

    private fun freeAsync(b: NativeBackend) {
        Thread({
            try {
                b.close()
            } finally {
                lock.withLock {
                    freeing--
                    changed.signalAll()
                }
            }
        }, "ai-free").start()
    }
}
