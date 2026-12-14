package com.dichmanhinh.screentranslator.ai

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.Closeable
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/**
 * Các lệnh gọi xuống phần C++ theo con trỏ mô hình. Tách thành giao diện để unit test thay bằng máy
 * suy luận giả và kiểm được thứ tự gọi (không lệnh nào được chạm vào con trỏ đã giải phóng).
 */
internal interface EngineApi {
    /** Sinh văn bản; null nếu lỗi hoặc bị hủy (xem [lastError]). */
    fun generate(
        handle: Long, system: String?, user: String, image: AiImage?, maxTokens: Int, sampling: Sampling,
    ): String?

    fun stats(handle: Long): IntArray?
    fun cancel(handle: Long)
    fun free(handle: Long)
    fun lastError(): String
}

private object LlamaEngineApi : EngineApi {
    override fun generate(
        handle: Long, system: String?, user: String, image: AiImage?, maxTokens: Int, sampling: Sampling,
    ): String? = LlamaNative.generate(handle, system, user, image, maxTokens, sampling, null)

    override fun stats(handle: Long): IntArray? = LlamaNative.stats(handle)
    override fun cancel(handle: Long) = LlamaNative.cancel(handle)
    override fun free(handle: Long) = LlamaNative.free(handle)
    override fun lastError(): String = LlamaNative.lastError()
}

/**
 * Một mô hình đã nạp vào bộ nhớ qua llama.cpp. Không dùng API Android (kiểm thử được trên JVM).
 * Hủy coroutine đang chờ sẽ dừng ngay việc tính toán trong C++.
 *
 * Con trỏ [handle] trỏ thẳng vào vùng nhớ của C++: gọi xuống sau khi đã giải phóng là đọc/ghi vùng nhớ
 * đã trả (sập ứng dụng). Vì vậy mọi lệnh gọi theo con trỏ đều đi qua [lock]:
 *  - lượt sinh chỉ bắt đầu khi chưa đóng, và [close] chờ lượt đang chạy xong rồi mới giải phóng;
 *  - tín hiệu dừng chỉ gửi khi đang có lượt sinh (lúc đó con trỏ chắc chắn còn sống).
 */
class NativeBackend internal constructor(
    val spec: ModelSpec,
    handle: Long,
    override val hasVision: Boolean,
    override val contextSize: Int,
    val info: String,
    private val api: EngineApi,
    override val mediaMarker: String,
) : LlmBackend, Closeable {

    override val style: PromptStyle get() = spec.style
    override val sampling: Sampling get() = spec.sampling

    /** Mỗi lúc một lượt sinh; lượt sau xếp hàng ở đây. */
    private val queue = Mutex()

    private val lock = ReentrantLock()
    private val changed = lock.newCondition()

    // Các biến dưới đây chỉ đọc/ghi khi giữ [lock]
    private var handle: Long = handle
    private var running = false
    private var stop: CompletableDeferred<Unit>? = null
    private var closing = false
    private var freed = false

    private val pending = AtomicInteger()

    /** Đang có lượt sinh chạy hoặc xếp hàng trên mô hình này. */
    val inUse: Boolean get() = pending.get() > 0

    /** Thống kê lần sinh gần nhất. */
    @Volatile
    var lastStats: Stats? = null
        private set

    data class Stats(val promptTokens: Int, val promptMs: Int, val genTokens: Int, val genMs: Int, val reused: Int) {
        val genSpeed: Float get() = if (genMs > 0) genTokens * 1000f / genMs else 0f
        val promptSpeed: Float get() = if (promptMs > 0) (promptTokens - reused) * 1000f / promptMs else 0f
        override fun toString(): String =
            "prompt $promptTokens tok (dùng lại $reused) ${promptMs}ms, sinh $genTokens tok ${genMs}ms " +
                "(%.1f tok/s)".format(genSpeed)
    }

    /** Kết quả một lượt gọi xuống C++ (đọc hết trên luồng tính, khi con trỏ còn được giữ). */
    private class Outcome(val text: String?, val stats: IntArray?, val error: String, val released: Boolean)

    override suspend fun generate(system: String?, user: String, image: AiImage?, maxTokens: Int): String {
        pending.incrementAndGet()
        try {
            return queue.withLock { generateOne(system, user, image, maxTokens) }
        } finally {
            pending.decrementAndGet()
        }
    }

    private suspend fun generateOne(system: String?, user: String, image: AiImage?, maxTokens: Int): String =
        coroutineScope {
            val stopSignal = CompletableDeferred<Unit>()
            val done = AtomicBoolean(false)
            // Coroutine canh: người gọi bị hủy hoặc có lệnh dừng -> báo C++ dừng (kể cả đang xử lý prompt dài
            // hoặc ảnh). C++ xóa cờ dừng ở đầu mỗi lượt sinh, nên tín hiệu được nhắc lại tới khi lượt sinh
            // thật sự kết thúc – tín hiệu tới sớm hơn lúc xóa cờ không bị mất.
            // Chạy ngay tại chỗ tới điểm chờ đầu tiên rồi tiếp tục trên luồng nền: người gọi bị hủy khi coroutine
            // canh còn xếp hàng trên luồng chính đang bận thì nó vẫn chạy, và tín hiệu dừng không phải chờ luồng chính.
            val watcher = launch(Dispatchers.Default, start = CoroutineStart.UNDISPATCHED) {
                try {
                    stopSignal.await()
                } catch (ignored: CancellationException) {
                    // người gọi bị hủy (hoặc lượt sinh đã xong): xuống vòng nhắc bên dưới
                }
                withContext(NonCancellable) {
                    while (!done.get()) {
                        signalStop()
                        delay(STOP_REPEAT_MS)
                    }
                }
            }
            try {
                val out = withContext(Dispatchers.Default) {
                    // Người gọi đã bị hủy trong lúc lệnh còn trên đường sang luồng tính: không gọi xuống C++
                    val h = if (isActive) begin(stopSignal) else 0L
                    if (h == 0L) {
                        Outcome(null, null, CANCELLED, released = isClosing())
                    } else {
                        try {
                            val text = api.generate(h, system, user, if (hasVision) image else null, maxTokens, sampling)
                            val stats = api.stats(h)
                            val error = if (text == null) api.lastError() else ""
                            Outcome(text, stats, error, released = text == null && isClosing())
                        } finally {
                            done.set(true)
                            end()
                        }
                    }
                }
                out.stats?.let { s -> if (s.size >= 5) lastStats = Stats(s[0], s[1], s[2], s[3], s[4]) }
                out.text ?: throw AiException(
                    if (out.released) RELEASED else out.error.ifEmpty { "Lỗi không rõ" }
                )
            } finally {
                done.set(true)
                watcher.cancel()
            }
        }

    /** Bắt đầu một lượt gọi xuống C++: trả con trỏ, hoặc 0 nếu mô hình đang/đã bị giải phóng. */
    private fun begin(stopSignal: CompletableDeferred<Unit>): Long = lock.withLock {
        if (closing || handle == 0L) return 0L
        running = true
        stop = stopSignal
        handle
    }

    private fun end() = lock.withLock {
        running = false
        stop = null
        changed.signalAll()
    }

    private fun isClosing(): Boolean = lock.withLock { closing }

    /** Gửi tín hiệu dừng xuống C++ nếu đang có lượt sinh (con trỏ chắc chắn còn sống khi [running]). */
    private fun signalStop() = lock.withLock {
        if (running) api.cancel(handle)
    }

    /** Dừng lần sinh đang chạy (gọi từ luồng bất kỳ). Không có lượt nào đang chạy thì không làm gì. */
    fun cancel() {
        lock.withLock {
            if (!running) return
            api.cancel(handle)
            // coroutine canh nhắc lại tín hiệu tới khi lượt sinh dừng hẳn
            stop?.complete(Unit)
        }
    }

    /**
     * Giải phóng bộ nhớ của mô hình. Nếu đang có lượt sinh: báo dừng rồi CHỜ lượt đó trả về mới giải phóng,
     * nên có thể mất một lúc – đừng gọi trên luồng chính khi mô hình đang được dùng.
     * Gọi nhiều lần hay từ nhiều luồng cũng chỉ giải phóng một lần; lệnh gọi nào cũng trả về sau khi bộ nhớ đã trả.
     */
    override fun close() {
        val h = lock.withLock {
            if (closing) {
                while (!freed) changed.await()
                return
            }
            closing = true
            while (running) {
                api.cancel(handle)
                changed.await(STOP_REPEAT_MS, TimeUnit.MILLISECONDS)
            }
            val alive = handle
            handle = 0L
            alive
        }
        try {
            if (h != 0L) api.free(h)
        } finally {
            lock.withLock {
                freed = true
                changed.signalAll()
            }
        }
    }

    companion object {
        /** Thông báo khi mô hình bị giải phóng trước hoặc trong lúc sinh chữ. */
        const val RELEASED = "Mô hình đã được giải phóng"

        /** Thông báo của C++ khi lượt sinh bị dừng theo yêu cầu. */
        const val CANCELLED = "cancelled"

        private const val STOP_REPEAT_MS = 40L

        /**
         * Nạp mô hình (chậm: vài giây – gọi ngoài luồng chính).
         * @param modelPath đường dẫn file GGUF; [mmprojPath] = bộ chiếu ảnh (có thể null)
         */
        fun load(
            spec: ModelSpec, modelPath: String, mmprojPath: String?, threads: Int, backendDir: String?,
            imageMaxTokens: Int = 560,
        ): NativeBackend {
            if (!LlamaNative.isLoaded && !LlamaNative.loadLibrary()) {
                throw AiException("Không nạp được thư viện AI: ${LlamaNative.loadError}")
            }
            if (!LlamaNative.supported()) throw AiException("Máy này (32-bit) không chạy được AI trên máy")
            LlamaNative.init(backendDir)
            val h = LlamaNative.load(modelPath, mmprojPath, spec.nCtx, threads, imageMaxTokens)
            if (h == 0L) throw AiException(LlamaNative.lastError().ifEmpty { "Không nạp được mô hình" })
            val info = LlamaNative.info(h)
            val ctx = Regex("ctx=(\\d+)").find(info)?.groupValues?.get(1)?.toIntOrNull() ?: spec.nCtx
            return NativeBackend(spec, h, LlamaNative.hasVision(h), ctx, info, LlamaEngineApi, LlamaNative.mediaMarker())
        }
    }
}
