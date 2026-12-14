package com.dichmanhinh.screentranslator

import com.dichmanhinh.screentranslator.ai.AiImage
import com.dichmanhinh.screentranslator.ai.EngineApi
import com.dichmanhinh.screentranslator.ai.ModelCatalog
import com.dichmanhinh.screentranslator.ai.NativeBackend
import com.dichmanhinh.screentranslator.ai.Sampling
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import org.junit.Assert.fail
import java.io.Closeable
import java.util.Collections
import java.util.concurrent.Callable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.locks.ReentrantLock
import kotlin.coroutines.CoroutineContext

/**
 * Máy suy luận giả cư xử như phần C++ (screenai_jni.cpp) ở những điểm quyết định vòng đời:
 *  - mỗi con trỏ có một khóa chạy: lượt sinh giữ khóa suốt lúc tính, `free` chờ khóa rồi mới xóa;
 *  - cờ hủy bị XÓA ở đầu mỗi lượt sinh (tín hiệu hủy tới trước lúc đó bị mất);
 *  - `free` tự bật cờ hủy.
 * Khác bản thật ở chỗ: gọi vào con trỏ đã xóa không làm sập tiến trình mà được ghi vào [violations].
 */
internal class FakeEngine(
    /** Thời gian "tính" của một lượt sinh nếu không bị hủy. */
    @Volatile var runMs: Long = 30,
    /** Trễ từ lúc lệnh gọi tới nơi đến lúc C++ xóa cờ hủy và bắt đầu tính. */
    @Volatile var entryDelayMs: Long = 0,
    /** Thời gian `free` cần để trả bộ nhớ (mô hình vài GB không biến mất tức thì). */
    @Volatile var freeDelayMs: Long = 0,
) : EngineApi {

    private class Eng {
        val run = ReentrantLock()
        val cancel = AtomicBoolean(false)
        @Volatile var alive = true
    }

    private val engines = ConcurrentHashMap<Long, Eng>()
    private val nextHandle = AtomicLong(1000)

    /** Các lệnh gọi vào con trỏ đã giải phóng (ở bản thật là đọc/ghi vùng nhớ đã trả). */
    val violations: MutableList<String> = Collections.synchronizedList(ArrayList())
    val generateCalls = AtomicInteger()
    val cancelCalls = AtomicInteger()
    val freeCalls = AtomicInteger()

    /** Số máy suy luận cùng chiếm bộ nhớ nhiều nhất từng thấy (hai mô hình cùng nằm trong RAM là quá sức máy yếu). */
    val maxLive = AtomicInteger()

    /** Lệnh gọi sinh chữ đã tới nơi (trước khi xóa cờ hủy). */
    @Volatile var entered = CountDownLatch(1)

    /** Lượt sinh đã xóa cờ hủy và đang tính. */
    @Volatile var started = CountDownLatch(1)

    /** Bật: lượt sinh không nhìn cờ hủy (như một bước tính dài của C++ không dừng giữa chừng được). */
    @Volatile var ignoreCancel = false

    /** Khác null: lượt sinh trả lỗi này (như "prompt too long" của C++). */
    @Volatile var failWith: String? = null

    /** Khác null: lệnh gọi ném ngoại lệ này (hết bộ nhớ khi chuyển ảnh, thư viện hỏng...). */
    @Volatile var crashWith: RuntimeException? = null

    /** Cuối bài test: mọi lượt sinh còn chạy dừng ngay, không để luồng tính giả sống sang bài sau. */
    @Volatile var abandoned = false

    @Volatile private var lastErr = ""

    fun newHandle(): Long {
        val h = nextHandle.incrementAndGet()
        engines[h] = Eng()
        maxLive.accumulateAndGet(liveCount) { a, b -> maxOf(a, b) }
        return h
    }

    fun violationList(): List<String> = synchronized(violations) { ArrayList(violations) }

    /** Số máy suy luận còn chiếm bộ nhớ. */
    val liveCount: Int get() = engines.values.count { it.alive }

    private fun live(handle: Long, what: String): Eng? {
        val e = engines[handle]
        if (e == null || !e.alive) {
            violations += "$what trên con trỏ đã giải phóng ($handle)"
            return null
        }
        return e
    }

    override fun generate(
        handle: Long, system: String?, user: String, image: AiImage?, maxTokens: Int, sampling: Sampling,
    ): String? {
        generateCalls.incrementAndGet()
        val e = live(handle, "generate")
        entered.countDown()
        if (e == null) {
            started.countDown()
            return null
        }
        if (entryDelayMs > 0) Thread.sleep(entryDelayMs)
        e.run.lock()
        try {
            if (!e.alive) {
                violations += "generate chạy trên con trỏ đã giải phóng ($handle)"
                return null
            }
            e.cancel.set(false) // như e->cancel.store(false) ở đầu nativeGenerate
            started.countDown()
            crashWith?.let { throw it }
            failWith?.let {
                lastErr = it
                return null
            }
            val end = System.nanoTime() + runMs * 1_000_000
            while (System.nanoTime() < end) {
                if (!ignoreCancel && e.cancel.get()) {
                    lastErr = "cancelled"
                    return null
                }
                if (abandoned) {
                    lastErr = "abandoned"
                    return null
                }
                Thread.sleep(2)
            }
            lastErr = ""
            return "ok:$user"
        } finally {
            e.run.unlock()
        }
    }

    override fun stats(handle: Long): IntArray? {
        live(handle, "stats") ?: return null
        return intArrayOf(10, 5, 3, 7, 2)
    }

    override fun cancel(handle: Long) {
        cancelCalls.incrementAndGet()
        live(handle, "cancel")?.cancel?.set(true)
    }

    override fun free(handle: Long) {
        freeCalls.incrementAndGet()
        val e = live(handle, "free") ?: return
        e.cancel.set(true)
        e.run.lock()
        try {
            if (!e.alive) violations += "free lần thứ hai trên cùng con trỏ ($handle)"
            if (freeDelayMs > 0) Thread.sleep(freeDelayMs)
            e.alive = false
        } finally {
            e.run.unlock()
        }
    }

    override fun lastError(): String = lastErr
}

/** Mô hình giả đã "nạp" trên [fake]. */
internal fun fakeBackend(fake: FakeEngine): NativeBackend = NativeBackend(
    spec = ModelCatalog.HY_MT,
    handle = fake.newHandle(),
    hasVision = false,
    contextSize = 4096,
    info = "fake",
    api = fake,
    mediaMarker = "<__media__>",
)

/**
 * Mô phỏng luồng chính của Android: một luồng duy nhất, mọi phần tiếp theo của coroutine phải xếp hàng
 * (không chạy ngay tại chỗ) và tới lượt chậm vài mili giây như khi giao diện đang bận.
 */
internal class SlowMain(@Volatile var lagMs: Long = 15) : CoroutineDispatcher(), Closeable {
    private val exec = Executors.newSingleThreadExecutor { r -> Thread(r, "fake-main").apply { isDaemon = true } }

    override fun dispatch(context: CoroutineContext, block: Runnable) {
        try {
            exec.execute {
                val lag = lagMs
                if (lag > 0) Thread.sleep(lag)
                block.run()
            }
        } catch (e: RejectedExecutionException) {
            // luồng chính giả đã tắt (cuối bài test): vẫn cho phần dọn dẹp của coroutine chạy, như Android
            // chuyển sang luồng khác khi Looper đã dừng
            Thread(block, "fake-main-late").apply { isDaemon = true }.start()
        }
    }

    /** Chạy một việc trên "luồng chính" và chờ xong (như một callback của hệ thống: onDestroy, onClick). */
    fun <T> onMain(block: () -> T): T = exec.submit(Callable { block() }).get(10, TimeUnit.SECONDS)

    override fun close() {
        exec.shutdownNow()
    }
}

/** Thông báo người dùng thấy khi mô hình bị giải phóng giữa chừng. */
internal const val RELEASED_MESSAGE = "Mô hình đã được giải phóng"

/** Chờ chốt, quá 5 giây thì hỏng với lời mô tả. */
internal fun CountDownLatch.awaitOrFail(what: String) {
    if (!await(5, TimeUnit.SECONDS)) fail("quá 5 giây mà chưa $what")
}

/** Chờ coroutine kết thúc, quá hạn thì hỏng (không treo cả bộ test). */
internal fun joinWithin(job: Job, timeoutMs: Long = 10_000, what: String = "coroutine kết thúc") {
    val done = runBlocking { withTimeoutOrNull(timeoutMs) { job.join() } }
    if (done == null) fail("quá ${timeoutMs}ms mà chưa $what")
}

/** Kết quả của một coroutine KHÔNG bị hủy; quá hạn thì hỏng (không treo cả bộ test). */
internal fun <T : Any> Deferred<T>.resultWithin(timeoutMs: Long = 10_000): T =
    runBlocking { withTimeoutOrNull(timeoutMs) { await() } }
        ?: throw AssertionError("quá ${timeoutMs}ms mà coroutine chưa trả kết quả")

/** Chờ điều kiện, quá hạn thì hỏng với lời mô tả. */
internal fun awaitTrue(what: String, timeoutMs: Long = 5000, cond: () -> Boolean) {
    val end = System.nanoTime() + timeoutMs * 1_000_000
    while (System.nanoTime() < end) {
        if (cond()) return
        Thread.sleep(5)
    }
    fail("quá ${timeoutMs}ms mà chưa $what")
}
