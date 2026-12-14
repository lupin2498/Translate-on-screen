package com.dichmanhinh.screentranslator

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/** Đóng bộ nhận dạng khi một lượt nhận dạng còn chạy ở luồng nền (dừng dịch giữa lúc đang đọc chữ). */
class BusyGateTest {
    @Test
    fun closeWhenIdleRecyclesAtOnce() {
        val recycled = AtomicInteger()
        val gate = BusyGate { recycled.incrementAndGet() }
        gate.close()
        assertEquals(1, recycled.get())
        assertTrue(gate.isClosed)
    }

    @Test
    fun closeDuringUseWaitsForTheUseToEnd() {
        val recycled = AtomicInteger()
        val gate = BusyGate { recycled.incrementAndGet() }
        assertTrue(gate.begin())
        gate.close()
        assertEquals("tài nguyên bị thu hồi khi lượt dùng còn chạy", 0, recycled.get())
        gate.end()
        assertEquals(1, recycled.get())
    }

    @Test
    fun nothingStartsAfterClose() {
        val recycled = AtomicInteger()
        val gate = BusyGate { recycled.incrementAndGet() }
        gate.close()
        assertFalse("lượt dùng mới sau khi đóng sẽ tạo lại tài nguyên không ai thu hồi", gate.begin())
        assertEquals(1, recycled.get())
    }

    @Test
    fun closingTwiceRecyclesOnce() {
        val recycled = AtomicInteger()
        val gate = BusyGate { recycled.incrementAndGet() }
        assertTrue(gate.begin())
        gate.close()
        gate.close()
        gate.end()
        gate.close()
        assertEquals(1, recycled.get())
    }

    @Test
    fun usesBeforeCloseKeepTheResource() {
        val recycled = AtomicInteger()
        val gate = BusyGate { recycled.incrementAndGet() }
        repeat(3) {
            assertTrue(gate.begin())
            gate.end()
        }
        assertEquals("chưa đóng thì giữ tài nguyên cho lượt sau", 0, recycled.get())
    }

    /** Nhiều lượt dùng nối nhau ở luồng nền, đóng từ luồng khác ở thời điểm bất kỳ. */
    @Test
    fun recycleNeverOverlapsAUse() {
        repeat(300) { round ->
            val inUse = AtomicBoolean(false)
            val overlap = AtomicBoolean(false)
            val recycled = AtomicInteger()
            val gate = BusyGate {
                if (inUse.get()) overlap.set(true)
                recycled.incrementAndGet()
            }
            val started = CountDownLatch(1)
            val worker = thread {
                started.countDown()
                while (gate.begin()) {
                    inUse.set(true)
                    if (round % 3 == 0) Thread.yield()
                    inUse.set(false)
                    gate.end()
                }
            }
            assertTrue(started.await(5, TimeUnit.SECONDS))
            if (round % 2 == 0) Thread.yield()
            gate.close()
            worker.join(5_000)
            assertFalse("luồng dùng không dừng sau khi đóng", worker.isAlive)
            assertFalse("thu hồi trong lúc một lượt dùng còn chạy", overlap.get())
            assertEquals(1, recycled.get())
        }
    }
}
