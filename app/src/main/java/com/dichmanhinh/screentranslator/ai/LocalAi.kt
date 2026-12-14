package com.dichmanhinh.screentranslator.ai

import android.app.ActivityManager
import android.content.Context
import android.graphics.Bitmap
import android.os.Build
import android.util.Log
import com.dichmanhinh.screentranslator.Prefs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.sqrt

/**
 * Giữ mô hình AI đang dùng trong bộ nhớ (một mô hình mỗi lúc) cho cả dịch vụ dịch màn hình lẫn
 * màn hình cài đặt. Nạp mô hình mất vài giây nên chỉ nạp một lần, giải phóng khi dừng dịch.
 */
object LocalAi {
    private const val TAG = "ScreenAI"

    /**
     * Nhận diện mô hình đang nạp: mã mô hình, hai file đã dùng và dấu vết của file (kích thước, giờ sửa).
     * Có thêm file đọc ảnh, hoặc người dùng nhập đè một file mới cùng tên, thì lần dùng sau nạp lại.
     */
    private data class Key(val id: String, val model: String, val mmproj: String?, val stamp: String)

    private fun stamp(path: String?): String =
        if (path == null) "" else File(path).let { "${it.length()}:${it.lastModified()}" }

    private val slot = ModelSlot<Key>()

    val loaded: NativeBackend? get() = slot.current

    /** Mô hình người dùng đã chọn (kể cả chưa tải). */
    fun selected(ctx: Context): ModelSpec =
        ModelManager.find(ctx, Prefs.aiModel(ctx)) ?: ModelCatalog.HY_MT

    /** Mô hình đã chọn đã tải xong chưa. */
    fun isReady(ctx: Context): Boolean = ModelManager.isReady(ctx, selected(ctx))

    fun isLoaded(spec: ModelSpec): Boolean = slot.current?.spec?.id == spec.id

    /** Mô hình [spec] đang nằm trong bộ nhớ hoặc đang được nạp dở. */
    fun holds(spec: ModelSpec): Boolean = slot.holds { it.id == spec.id }

    /**
     * Nạp (nếu cần) mô hình đang chọn. Chậm ở lần đầu – vài giây.
     * Người gọi bị hủy giữa lúc nạp: mô hình nạp xong vẫn được giữ cho lần sau. [release] giữa lúc nạp:
     * ném [AiException] "đã được giải phóng".
     */
    suspend fun obtain(ctx: Context): NativeBackend {
        val app = ctx.applicationContext
        val spec = selected(app)
        val key = withContext(Dispatchers.IO) {
            ModelManager.paths(app, spec)?.let { Key(spec.id, it.first, it.second, stamp(it.first) + "|" + stamp(it.second)) }
        } ?: throw AiException("Chưa tải mô hình ${spec.name}")
        val libDir = app.applicationInfo.nativeLibraryDir
        return slot.obtain(key) {
            val t0 = System.currentTimeMillis()
            NativeBackend.load(spec, key.model, key.mmproj, threads(), libDir).also {
                Log.i(TAG, "loaded ${spec.id} in ${System.currentTimeMillis() - t0}ms: ${it.info}")
            }
        }
    }

    /** Dừng lượt sinh đang chạy (nếu có). */
    fun cancel() = slot.cancel()

    /**
     * Giải phóng bộ nhớ của mô hình: báo dừng lượt sinh đang chạy, chờ nó trả về (trên luồng riêng) rồi mới
     * trả bộ nhớ. Không chặn luồng gọi.
     */
    fun release() = slot.release()

    /** Hệ thống thiếu bộ nhớ: nhả mô hình nếu không ai đang dùng (đang sinh chữ hoặc đang nạp thì giữ). */
    fun trim() = slot.trim()

    // ---------------------------------------------------------------- thiết bị

    /** Tổng RAM của máy (GB). */
    fun totalRamGb(ctx: Context): Float {
        val am = ctx.getSystemService(ActivityManager::class.java) ?: return 0f
        val mi = ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)
        return mi.totalMem / 1_073_741_824f
    }

    fun is64Bit(): Boolean = Build.SUPPORTED_64_BIT_ABIS.isNotEmpty()

    /**
     * Số luồng tính toán: số nhân "lớn" (tần số tối đa ≥ 70% nhân nhanh nhất), trong khoảng 2..6.
     * Dùng cả nhân tiết kiệm điện thường làm chậm hơn vì các luồng phải chờ nhau.
     */
    fun threads(): Int {
        val n = Runtime.getRuntime().availableProcessors()
        val freqs = (0 until n).mapNotNull { i ->
            runCatching {
                File("/sys/devices/system/cpu/cpu$i/cpufreq/cpuinfo_max_freq").readText().trim().toLong()
            }.getOrNull()
        }
        val big = if (freqs.size == n && freqs.isNotEmpty()) {
            val top = freqs.max()
            freqs.count { it >= top * 0.7 }
        } else n / 2
        return big.coerceIn(2, 6)
    }
}

/** Chuyển ảnh chụp màn hình thành ảnh RGB cho mô hình, thu nhỏ nếu quá [maxPixels] điểm ảnh. */
object AiImages {
    fun fromBitmap(src: Bitmap, maxPixels: Int): AiImage {
        val px = src.width.toLong() * src.height
        val scale = if (px > maxPixels) sqrt(maxPixels.toDouble() / px) else 1.0
        val w = (src.width * scale).toInt().coerceAtLeast(16)
        val h = (src.height * scale).toInt().coerceAtLeast(16)
        val bmp = if (scale < 1.0) Bitmap.createScaledBitmap(src, w, h, true) else src
        try {
            val pixels = IntArray(w * h)
            bmp.getPixels(pixels, 0, w, 0, 0, w, h)
            val rgb = ByteArray(w * h * 3)
            var j = 0
            for (p in pixels) {
                rgb[j++] = (p shr 16 and 0xFF).toByte()
                rgb[j++] = (p shr 8 and 0xFF).toByte()
                rgb[j++] = (p and 0xFF).toByte()
            }
            return AiImage(rgb, w, h)
        } finally {
            if (bmp !== src) bmp.recycle()
        }
    }
}
