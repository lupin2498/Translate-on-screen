package com.dichmanhinh.screentranslator

import com.dichmanhinh.screentranslator.ai.AiException
import com.dichmanhinh.screentranslator.ai.NativeBackend
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import kotlin.concurrent.thread

/**
 * Vòng đời của mô hình AI trên máy: hủy, đóng và giải phóng giữa lúc đang sinh chữ.
 * Phần C++ được thay bằng [FakeEngine] (ghi lại mọi lệnh gọi vào con trỏ đã giải phóng – ở bản thật
 * đó là đọc/ghi vùng nhớ đã trả), luồng chính của Android bằng [SlowMain].
 */
class NativeBackendTest {
    private val fake = FakeEngine()
    private val main = SlowMain()
    private val scope = CoroutineScope(SupervisorJob() + main)

    @After
    fun tearDown() {
        fake.abandoned = true
        scope.cancel()
        main.close()
    }

    private fun generateAsync(backend: NativeBackend, user: String = "a"): Deferred<Result<String>> =
        scope.async { runCatching { backend.generate(null, user, null, 16) } }

    private fun assertFailure(message: String, res: Result<String>) {
        val err = res.exceptionOrNull()
        assertTrue("phải báo lỗi AiException, nhận $res", err is AiException)
        assertEquals(message, err!!.message)
    }

    private fun assertNoViolations() = assertEquals(emptyList<String>(), fake.violationList())

    // ---- đóng mô hình giữa lúc đang sinh chữ ----

    /** Xóa mô hình (hoặc hệ thống đòi bộ nhớ) khi một màn hình khác đang sinh chữ và không bị hủy. */
    @Test
    fun closeWhileGeneratingNeverTouchesTheFreedEngine() {
        fake.runMs = UNTIL_STOPPED
        val backend = fakeBackend(fake)
        val job = generateAsync(backend)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        val closer = thread { backend.close() }
        closer.join(5000)
        assertFalse("close() phải trả về sau khi lượt sinh dừng", closer.isAlive)
        val res = job.resultWithin()

        assertNoViolations()
        assertFailure(RELEASED_MESSAGE, res)
        assertEquals(0, fake.liveCount)
        assertEquals(1, fake.freeCalls.get())
    }

    /** Một bước tính dài của C++ không dừng giữa chừng được: đóng phải chờ, kết quả đã có vẫn được trả. */
    @Test
    fun closeWaitsForAGenerationThatCannotStopEarly() {
        fake.ignoreCancel = true
        fake.runMs = 300
        val backend = fakeBackend(fake)
        val job = generateAsync(backend)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        val closer = thread { backend.close() }
        val res = job.resultWithin()
        closer.join(5000)
        assertFalse("close() phải trả về sau khi lượt sinh xong", closer.isAlive)

        assertNoViolations()
        assertEquals("ok:a", res.getOrThrow())
        assertEquals(0, fake.liveCount)
        assertEquals(1, fake.freeCalls.get())
    }

    /**
     * Tắt dịch vụ giữa lúc dịch (onDestroy): hủy phạm vi coroutine, báo dừng rồi giải phóng trên luồng riêng,
     * tất cả trong một lượt của luồng chính. Phần dọn dẹp của coroutine chạy SAU đó không được chạm vào
     * máy suy luận đã giải phóng.
     */
    @Test
    fun stoppingTheOwnerWhileGeneratingNeverSignalsTheFreedEngine() {
        fake.runMs = UNTIL_STOPPED
        val backend = fakeBackend(fake)
        val job = generateAsync(backend)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        val closer = main.onMain {
            scope.cancel()
            backend.cancel()
            thread { backend.close() }
        }
        closer.join(5000)
        assertFalse("close() phải trả về sau khi lượt sinh dừng", closer.isAlive)
        joinWithin(job)
        main.onMain { } // mọi việc đã xếp hàng trên luồng chính chạy xong

        assertNoViolations()
        assertEquals(0, fake.liveCount)
        assertEquals(1, fake.freeCalls.get())
    }

    /** Lượt đang xếp hàng sau một lượt bị đóng giữa chừng không bao giờ được chạy trên con trỏ đã giải phóng. */
    @Test
    fun generationQueuedBehindAClosedOneNeverStarts() {
        fake.runMs = UNTIL_STOPPED
        val backend = fakeBackend(fake)
        val first = generateAsync(backend, "a")
        fake.started.awaitOrFail("lượt sinh đầu bắt đầu")
        val second = generateAsync(backend, "b")
        main.onMain { } // lượt thứ hai đã tới chỗ chờ khóa

        val closer = thread { backend.close() }
        closer.join(5000)
        assertFalse(closer.isAlive)
        val r1 = first.resultWithin()
        val r2 = second.resultWithin()

        assertNoViolations()
        assertFailure(RELEASED_MESSAGE, r1)
        assertFailure(RELEASED_MESSAGE, r2)
        assertEquals(1, fake.generateCalls.get())
        assertEquals(0, fake.liveCount)
    }

    @Test
    fun generateAfterCloseFailsWithoutTouchingTheEngine() {
        val backend = fakeBackend(fake)
        backend.close()

        val res = generateAsync(backend).resultWithin()

        assertFailure(RELEASED_MESSAGE, res)
        assertEquals(0, fake.generateCalls.get())
        backend.cancel() // sau khi đóng: không làm gì
        assertEquals(0, fake.cancelCalls.get())
        assertNoViolations()
    }

    /** cancel() và close() từ hai luồng cùng lúc (người dùng bấm dừng đúng lúc mô hình bị giải phóng). */
    @Test
    fun cancelRacingWithCloseNeverTouchesTheFreedEngine() {
        repeat(150) {
            val backend = fakeBackend(fake)
            val go = CountDownLatch(1)
            val canceller = thread { go.await(); repeat(20) { backend.cancel() } }
            val closer = thread { go.await(); backend.close() }
            go.countDown()
            canceller.join(5000)
            closer.join(5000)
            assertFalse(canceller.isAlive || closer.isAlive)
        }
        assertNoViolations()
        assertEquals(0, fake.liveCount)
        assertEquals(150, fake.freeCalls.get())
    }

    @Test
    fun closingFromSeveralThreadsFreesOnce() {
        repeat(100) {
            val backend = fakeBackend(fake)
            val go = CountDownLatch(1)
            val closers = List(4) { thread { go.await(); backend.close() } }
            go.countDown()
            closers.forEach { it.join(5000) }
            assertFalse(closers.any { it.isAlive })
        }
        assertNoViolations()
        assertEquals(0, fake.liveCount)
        assertEquals(100, fake.freeCalls.get())
    }

    // ---- hủy ----

    /**
     * Người gọi bị hủy ngay khi lượt sinh vừa bắt đầu, lúc luồng chính còn bận: máy suy luận vẫn phải dừng.
     * (Lượt sinh giả chạy "mãi" tới khi bị dừng, nên hạn chờ ở đây chỉ để phát hiện treo.)
     */
    @Test
    fun cancellingTheCallerStopsTheEngine() {
        main.lagMs = 100
        fake.runMs = UNTIL_STOPPED
        val backend = fakeBackend(fake)
        val job = generateAsync(backend)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        job.cancel()

        joinWithin(job, 5000, "lượt sinh dừng sau khi người gọi bị hủy")
        assertNoViolations()
        assertFalse(backend.inUse)
    }

    /**
     * C++ xóa cờ hủy ở đầu mỗi lượt sinh. Tín hiệu hủy tới TRƯỚC lúc đó (lệnh gọi còn đang trên đường
     * sang luồng tính) không được mất.
     */
    @Test
    fun cancelSentBeforeTheEngineClearsItsFlagIsRepeated() {
        fake.entryDelayMs = 300
        fake.runMs = UNTIL_STOPPED
        val backend = fakeBackend(fake)
        val job = generateAsync(backend)
        fake.entered.awaitOrFail("lệnh gọi sinh chữ tới nơi")
        main.onMain { } // coroutine canh đã vào vị trí

        job.cancel() // còn khoảng 300 ms nữa C++ mới xóa cờ

        joinWithin(job, 5000, "lượt sinh dừng dù tín hiệu hủy đầu tiên bị xóa")
        assertNoViolations()
    }

    @Test
    fun cancelStopsTheRunningGeneration() {
        fake.runMs = UNTIL_STOPPED
        val backend = fakeBackend(fake)
        val job = generateAsync(backend)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        backend.cancel()

        assertFailure("cancelled", job.resultWithin())
        assertNoViolations()
    }

    @Test
    fun backendStaysUsableAfterACancelledGeneration() {
        fake.runMs = UNTIL_STOPPED
        val backend = fakeBackend(fake)
        val job = generateAsync(backend, "a")
        fake.started.awaitOrFail("lượt sinh bắt đầu")
        main.onMain { }
        job.cancel()
        joinWithin(job, 5000, "lượt sinh dừng sau khi người gọi bị hủy")

        fake.runMs = 30
        assertEquals("ok:b", generateAsync(backend, "b").resultWithin().getOrThrow())
        assertNoViolations()
    }

    /** Hủy một lượt còn đang xếp hàng không được làm dừng lượt đang chạy của người khác. */
    @Test
    fun cancellingAQueuedGenerationLeavesTheRunningOneAlone() {
        fake.runMs = 300
        val backend = fakeBackend(fake)
        val first = generateAsync(backend, "a")
        fake.started.awaitOrFail("lượt sinh đầu bắt đầu")
        val second = generateAsync(backend, "b")
        main.onMain { }

        second.cancel()
        joinWithin(second)

        assertEquals("ok:a", first.resultWithin().getOrThrow())
        assertEquals(1, fake.generateCalls.get())
        assertEquals(0, fake.cancelCalls.get())
    }

    /** Người gọi đã bị hủy từ trước: không gọi xuống C++, không để mô hình kẹt ở trạng thái "đang dùng". */
    @Test
    fun alreadyCancelledCallerNeverReachesTheEngine() {
        val backend = fakeBackend(fake)
        val job = scope.async {
            cancel()
            runCatching { backend.generate(null, "a", null, 16) }
        }
        joinWithin(job)
        main.onMain { }

        assertEquals(0, fake.generateCalls.get())
        assertFalse(backend.inUse)
        assertEquals("ok:b", generateAsync(backend, "b").resultWithin().getOrThrow())
        assertNoViolations()
    }

    // ---- đường bình thường và lỗi ----

    @Test
    fun generationReturnsTheReplyAndStats() {
        val backend = fakeBackend(fake)

        val res = generateAsync(backend, "xin chào").resultWithin()

        assertEquals("ok:xin chào", res.getOrThrow())
        assertEquals(NativeBackend.Stats(10, 5, 3, 7, 2), backend.lastStats)
        assertEquals(0, fake.cancelCalls.get())
        backend.close()
        backend.close()
        assertEquals(1, fake.freeCalls.get())
        assertEquals(0, fake.liveCount)
        assertNoViolations()
    }

    @Test
    fun inUseOnlyWhileGenerating() {
        fake.runMs = UNTIL_STOPPED
        val backend = fakeBackend(fake)
        assertFalse(backend.inUse)
        val job = generateAsync(backend)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        assertTrue(backend.inUse)
        backend.cancel()
        job.resultWithin()

        assertFalse(backend.inUse)
    }

    @Test
    fun engineErrorIsReportedAndBackendStaysUsable() {
        val backend = fakeBackend(fake)
        fake.failWith = "prompt too long: 5000 tokens"

        assertFailure("prompt too long: 5000 tokens", generateAsync(backend).resultWithin())
        assertFalse(backend.inUse)

        fake.failWith = null
        assertEquals("ok:b", generateAsync(backend, "b").resultWithin().getOrThrow())
        backend.close()
        assertEquals(0, fake.liveCount)
        assertNoViolations()
    }

    /** Lệnh gọi C++ ném ngoại lệ: mô hình không được kẹt ở "đang dùng" (nếu kẹt, close() và đổi mô hình sẽ treo). */
    @Test
    fun engineCrashDoesNotLeaveTheBackendBusy() {
        val backend = fakeBackend(fake)
        fake.crashWith = IllegalStateException("boom")

        val err = generateAsync(backend).resultWithin().exceptionOrNull()

        assertTrue("phải nhận đúng ngoại lệ của lệnh gọi, nhận $err", err is IllegalStateException)
        assertFalse(backend.inUse)
        val closer = thread { backend.close() }
        closer.join(5000)
        assertFalse("close() không được treo sau khi lệnh gọi C++ ném ngoại lệ", closer.isAlive)
        assertEquals(0, fake.liveCount)
        assertNoViolations()
    }

    private companion object {
        /** Lượt sinh giả chạy tới khi bị dừng (hủy, đóng, hoặc cuối bài test). */
        const val UNTIL_STOPPED = 60_000L
    }
}
