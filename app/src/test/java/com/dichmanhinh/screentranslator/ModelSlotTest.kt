package com.dichmanhinh.screentranslator

import com.dichmanhinh.screentranslator.ai.AiException
import com.dichmanhinh.screentranslator.ai.ModelSlot
import com.dichmanhinh.screentranslator.ai.NativeBackend
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.coroutines.CoroutineContext

/**
 * Khe giữ mô hình AI dùng chung cho cả app: nạp, đổi, giải phóng, nhả khi thiếu bộ nhớ – kể cả khi
 * người gọi bị hủy hoặc chủ sở hữu rời đi giữa lúc đang nạp hay đang sinh chữ.
 * Phần C++ được thay bằng [FakeEngine], luồng chính của Android bằng [SlowMain].
 */
class ModelSlotTest {
    private val fake = FakeEngine()
    private val main = SlowMain()
    private val scope = CoroutineScope(SupervisorJob() + main)
    private val slot = ModelSlot<String>()
    private val loads = AtomicInteger()

    @After
    fun tearDown() {
        fake.abandoned = true
        scope.cancel()
        main.close()
    }

    /** Hàm nạp giả: đếm số lần nạp; có [gate] thì đứng chờ ở giữa như một lần nạp vài giây. */
    private fun loader(gate: CountDownLatch? = null, entered: CountDownLatch? = null): () -> NativeBackend = {
        loads.incrementAndGet()
        entered?.countDown()
        if (gate != null && !gate.await(10, TimeUnit.SECONDS)) throw AssertionError("cổng nạp không được mở")
        fakeBackend(fake)
    }

    private fun obtainAsync(
        key: String,
        load: () -> NativeBackend = loader(),
        from: ModelSlot<String> = slot,
    ): Deferred<Result<NativeBackend>> = scope.async { runCatching { from.obtain(key, load) } }

    private fun obtain(key: String, load: () -> NativeBackend = loader()): NativeBackend =
        obtainAsync(key, load).resultWithin().getOrThrow()

    private fun generateAsync(backend: NativeBackend, user: String = "a"): Deferred<Result<String>> =
        scope.async { runCatching { backend.generate(null, user, null, 16) } }

    private fun assertReleased(res: Result<*>) {
        val err = res.exceptionOrNull()
        assertTrue("phải báo lỗi AiException, nhận $res", err is AiException)
        assertEquals(RELEASED_MESSAGE, err!!.message)
    }

    private fun assertNoViolations() = assertEquals(emptyList<String>(), fake.violationList())

    // ---- nạp và dùng lại ----

    @Test
    fun sameModelIsLoadedOnce() {
        val a = obtain("m1")
        val b = obtain("m1")

        assertSame(a, b)
        assertEquals(1, loads.get())
        assertTrue(slot.holds { it == "m1" })
        assertFalse(slot.holds { it == "m2" })

        val c = obtain("m2")

        assertNotSame(a, c)
        assertSame(c, slot.current)
        assertEquals(2, loads.get())
        assertEquals(1, fake.freeCalls.get())
        assertEquals(1, fake.liveCount)
        assertEquals("mô hình cũ phải được trả bộ nhớ trước khi nạp mô hình mới", 1, fake.maxLive.get())
        assertTrue(slot.holds { it == "m2" })
        assertFalse(slot.holds { it == "m1" })
        assertNoViolations()
    }

    @Test
    fun twoCallersShareOneLoad() {
        val entered = CountDownLatch(1)
        val gate = CountDownLatch(1)
        val first = obtainAsync("m1", loader(gate, entered))
        entered.awaitOrFail("lượt nạp bắt đầu")
        val second = obtainAsync("m1")
        main.onMain { } // người gọi thứ hai đã tới chỗ chờ

        gate.countDown()

        assertSame(first.resultWithin().getOrThrow(), second.resultWithin().getOrThrow())
        assertEquals(1, loads.get())
        assertEquals(1, fake.liveCount)
    }

    @Test
    fun failedLoadLeavesTheSlotEmptyAndUsable() {
        obtain("m1")

        val res = obtainAsync("m2", { throw AiException("Không nạp được mô hình") }).resultWithin()

        assertEquals("Không nạp được mô hình", res.exceptionOrNull()?.message)
        assertNull(slot.current) // mô hình cũ đã phải nhường bộ nhớ trước khi nạp
        assertFalse(slot.holds { true })
        assertEquals(0, fake.liveCount)

        val again = obtain("m1")

        assertSame(again, slot.current)
        assertEquals(1, fake.liveCount)
        assertNoViolations()
    }

    /** Mô hình đang nạp dở cũng tính là "đang giữ": xóa file của nó thì phải bỏ được lượt nạp. */
    @Test
    fun holdsIsTrueWhileLoading() {
        val entered = CountDownLatch(1)
        val gate = CountDownLatch(1)
        val job = obtainAsync("m1", loader(gate, entered))
        entered.awaitOrFail("lượt nạp bắt đầu")

        assertTrue(slot.holds { it == "m1" })
        assertFalse(slot.holds { it == "m2" })
        assertNull(slot.current)

        gate.countDown()
        job.resultWithin().getOrThrow()
        assertTrue(slot.holds { it == "m1" })

        slot.release()
        assertFalse(slot.holds { it == "m1" })
    }

    // ---- người gọi bị hủy / chủ sở hữu rời đi giữa lúc nạp ----

    /**
     * Người dùng chạm bong bóng để dừng (hoặc rời màn hình) đúng lúc mô hình đang nạp: mô hình vừa nạp
     * xong không được thành mồ côi trong bộ nhớ – lần sau dùng lại chính nó.
     */
    @Test
    fun callerCancelledWhileLoadingDoesNotLeakTheModel() {
        val entered = CountDownLatch(1)
        val gate = CountDownLatch(1)
        val job = obtainAsync("m1", loader(gate, entered))
        entered.awaitOrFail("lượt nạp bắt đầu")

        job.cancel()
        gate.countDown()
        joinWithin(job)

        awaitTrue("mô hình nạp xong được giữ trong khe hoặc đã giải phóng (không mồ côi)", 2000) {
            fake.liveCount == (if (slot.current != null) 1 else 0)
        }
        val again = obtain("m1")
        assertSame(again, slot.current)
        assertEquals("lượt sau dùng lại mô hình đã nạp, không nạp bản thứ hai", 1, loads.get())
        assertEquals(1, fake.maxLive.get())

        slot.release()
        awaitTrue("mô hình được giải phóng") { fake.liveCount == 0 }
        assertNoViolations()
    }

    /** Xóa mô hình (hoặc tắt dịch vụ) trong lúc một màn hình khác còn đang nạp nó. */
    @Test
    fun releaseWhileLoadingDropsTheModel() {
        val entered = CountDownLatch(1)
        val gate = CountDownLatch(1)
        val job = obtainAsync("m1", loader(gate, entered))
        entered.awaitOrFail("lượt nạp bắt đầu")

        slot.release()
        gate.countDown()
        val res = job.resultWithin()

        assertReleased(res)
        assertNull(slot.current)
        awaitTrue("mô hình nạp dở được giải phóng") { fake.liveCount == 0 }
        assertEquals(1, fake.freeCalls.get())

        val again = obtain("m1") // khe vẫn dùng được
        assertSame(again, slot.current)
        assertEquals(2, loads.get())
        assertEquals(1, fake.maxLive.get())
        assertNoViolations()
    }

    /** Tắt dịch vụ giữa lúc nạp: hủy phạm vi coroutine rồi giải phóng, trong cùng một lượt của luồng chính. */
    @Test
    fun stoppingTheOwnerWhileLoadingDropsTheModel() {
        val entered = CountDownLatch(1)
        val gate = CountDownLatch(1)
        val job = obtainAsync("m1", loader(gate, entered))
        entered.awaitOrFail("lượt nạp bắt đầu")

        main.onMain {
            scope.cancel()
            slot.release()
        }
        gate.countDown()
        joinWithin(job)

        awaitTrue("mô hình nạp dở được giải phóng") { fake.liveCount == 0 }
        assertNull(slot.current)
        assertEquals(1, fake.freeCalls.get())
        assertNoViolations()
    }

    /** Người gọi bị hủy khi lượt nạp còn chưa bắt đầu: mô hình đang có phải được giữ nguyên. */
    @Test
    fun callerCancelledBeforeLoadingKeepsTheCurrentModel() {
        val io = GatedDispatcher()
        val gated = ModelSlot<String>(io)
        val m1 = obtainAsync("m1", from = gated).resultWithin().getOrThrow()

        io.shut()
        val job = obtainAsync("m2", from = gated)
        io.queued.awaitOrFail("lượt nạp xếp hàng")
        job.cancel()
        io.open()
        joinWithin(job)

        assertSame(m1, gated.current)
        assertEquals(0, fake.freeCalls.get())
        assertEquals(1, loads.get())
        assertTrue(gated.holds { it == "m1" })
        assertFalse(gated.holds { it == "m2" })
    }

    // ---- đổi mô hình, giải phóng, nhả bộ nhớ giữa lúc đang sinh chữ ----

    /** Đổi mô hình ở màn hình cài đặt trong khi dịch vụ đang dịch bằng mô hình cũ. */
    @Test
    fun switchingModelWhileGeneratingWaitsInsteadOfFreeingUnderIt() {
        fake.runMs = UNTIL_STOPPED
        val m1 = obtain("m1")
        val gen = generateAsync(m1)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        val r2 = obtainAsync("m2").resultWithin()
        val r1 = gen.resultWithin()

        assertNoViolations()
        assertReleased(r1)
        assertSame(r2.getOrThrow(), slot.current)
        assertEquals(1, fake.liveCount)
        assertEquals("mô hình cũ phải được trả bộ nhớ trước khi nạp mô hình mới", 1, fake.maxLive.get())
    }

    /** Tắt dịch vụ giữa lúc dịch bằng AI (onDestroy): hủy phạm vi coroutine rồi giải phóng mô hình. */
    @Test
    fun releaseDuringGenerationFreesAfterItStops() {
        fake.runMs = UNTIL_STOPPED
        val m = obtain("m1")
        val gen = generateAsync(m)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        main.onMain {
            scope.cancel()
            slot.release()
        }
        joinWithin(gen)
        awaitTrue("mô hình được giải phóng") { fake.liveCount == 0 }
        main.onMain { } // mọi việc đã xếp hàng trên luồng chính chạy xong

        assertNoViolations()
        assertEquals(1, fake.freeCalls.get())
        assertNull(slot.current)
    }

    /** Chủ sở hữu rời đi trong lúc lượt đổi mô hình còn chờ mô hình cũ dừng: không nạp mô hình mới nữa. */
    @Test
    fun releaseWhileWaitingForTheOldModelSkipsTheLoad() {
        fake.ignoreCancel = true
        fake.runMs = 300
        val m1 = obtain("m1")
        val gen = generateAsync(m1)
        fake.started.awaitOrFail("lượt sinh bắt đầu")
        val job = obtainAsync("m2")
        awaitTrue("lượt đổi mô hình đã tách mô hình cũ khỏi khe") { slot.current == null }

        slot.release()
        val res = job.resultWithin()
        val r1 = gen.resultWithin()

        assertNoViolations()
        assertEquals("ok:a", r1.getOrThrow()) // lượt đang chạy vẫn trả kết quả đã có
        assertReleased(res)
        assertEquals(1, loads.get())
        awaitTrue("mô hình cũ được giải phóng") { fake.liveCount == 0 }
        assertNull(slot.current)
    }

    @Test
    fun releaseFreesAndNextObtainLoadsAgain() {
        slot.release() // khe rỗng: không làm gì
        assertEquals(0, fake.freeCalls.get())
        fake.freeDelayMs = 100
        val a = obtain("m1")

        slot.release()
        assertNull(slot.current)
        val b = obtain("m1")

        assertNotSame(a, b)
        assertEquals(2, loads.get())
        assertEquals("mô hình cũ phải được trả bộ nhớ trước khi nạp mô hình mới", 1, fake.maxLive.get())
        assertEquals(1, fake.liveCount)
        assertNoViolations()
    }

    @Test
    fun cancelStopsTheCurrentGeneration() {
        slot.cancel() // khe rỗng: không làm gì
        fake.runMs = UNTIL_STOPPED
        val m = obtain("m1")
        val gen = generateAsync(m)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        slot.cancel()

        val err = gen.resultWithin().exceptionOrNull()
        assertTrue("phải báo lỗi AiException, nhận $err", err is AiException)
        assertEquals("cancelled", err!!.message)
        assertSame(m, slot.current)
        assertNoViolations()
    }

    // ---- hệ thống đòi bộ nhớ (onTrimMemory) ----

    /** Thiếu bộ nhớ khi một màn hình đang sinh chữ: không được rút mô hình khỏi tay nó. */
    @Test
    fun trimWhileGeneratingKeepsTheModel() {
        fake.runMs = 300
        val m = obtain("m1")
        val gen = generateAsync(m)
        fake.started.awaitOrFail("lượt sinh bắt đầu")

        slot.trim()
        val res = gen.resultWithin()

        assertNoViolations()
        assertEquals("ok:a", res.getOrThrow())
        assertSame(m, slot.current)
        assertEquals(0, fake.freeCalls.get())
    }

    @Test
    fun trimWhileLoadingKeepsTheLoad() {
        val entered = CountDownLatch(1)
        val gate = CountDownLatch(1)
        val job = obtainAsync("m1", loader(gate, entered))
        entered.awaitOrFail("lượt nạp bắt đầu")

        slot.trim()
        gate.countDown()

        assertSame(job.resultWithin().getOrThrow(), slot.current)
        assertEquals(1, fake.liveCount)
        assertEquals(0, fake.freeCalls.get())
    }

    @Test
    fun trimWhenIdleFreesTheModel() {
        obtain("m1")

        slot.trim()

        assertNull(slot.current)
        awaitTrue("mô hình rảnh được giải phóng") { fake.liveCount == 0 }
        assertEquals(1, fake.freeCalls.get())
        slot.trim() // khe rỗng: không làm gì
        assertEquals(1, fake.freeCalls.get())
        assertNoViolations()
    }

    // ---- độ bền ----

    /**
     * Trộn ngẫu nhiên (hạt giống cố định) nạp, sinh chữ, hủy, giải phóng, nhả bộ nhớ từ luồng chính và luồng ngoài.
     * Bất biến: không lệnh nào chạm vào máy suy luận đã giải phóng, không lúc nào có hai mô hình trong bộ nhớ,
     * mỗi mô hình đã nạp được giải phóng đúng một lần, không coroutine nào treo.
     */
    @Test
    fun randomObtainGenerateCancelReleaseKeepsTheInvariants() {
        main.lagMs = 1
        fake.runMs = 4
        val rnd = Random(20261213)
        val jobs = ArrayList<Deferred<*>>()
        repeat(400) {
            when (rnd.nextInt(10)) {
                0, 1, 2, 3 -> {
                    val key = if (rnd.nextInt(4) == 0) "m2" else "m1"
                    jobs += scope.async { runCatching { slot.obtain(key, loader()).generate(null, "x", null, 8) } }
                }
                4 -> slot.release()
                5 -> slot.trim()
                6 -> slot.cancel()
                7 -> if (jobs.isNotEmpty()) jobs[rnd.nextInt(jobs.size)].cancel()
                else -> Thread.sleep(rnd.nextInt(6).toLong())
            }
        }
        jobs.forEach { joinWithin(it) }
        slot.release()
        awaitTrue("mọi mô hình được giải phóng") { fake.liveCount == 0 }
        main.onMain { }

        assertNoViolations()
        assertTrue("có lúc ${fake.maxLive.get()} mô hình cùng nằm trong bộ nhớ", fake.maxLive.get() <= 1)
        assertEquals("mỗi mô hình đã nạp phải được giải phóng đúng một lần", loads.get(), fake.freeCalls.get())
        assertTrue("bài test phải thật sự nạp và sinh chữ", loads.get() > 5 && fake.generateCalls.get() > 20)
    }

    /** Bộ điều phối nền đóng/mở được: giữ lượt nạp ở trạng thái "đã xếp hàng nhưng chưa chạy". */
    private class GatedDispatcher : CoroutineDispatcher() {
        private val pending = ArrayList<Runnable>()
        private var open = true
        val queued = CountDownLatch(1)

        override fun dispatch(context: CoroutineContext, block: Runnable) {
            val runNow = synchronized(pending) { if (open) true else { pending += block; false } }
            if (runNow) start(block) else queued.countDown()
        }

        fun shut() = synchronized(pending) { open = false }

        fun open() {
            val waiting = synchronized(pending) {
                open = true
                ArrayList(pending).also { pending.clear() }
            }
            waiting.forEach(::start)
        }

        private fun start(block: Runnable) {
            Thread(block, "fake-io").apply { isDaemon = true }.start()
        }
    }

    private companion object {
        /** Lượt sinh giả chạy tới khi bị dừng (hủy, đóng, hoặc cuối bài test). */
        const val UNTIL_STOPPED = 60_000L
    }
}
