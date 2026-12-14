package com.dichmanhinh.screentranslator

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Rect
import android.util.Log
import com.googlecode.tesseract.android.TessBaseAPI
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/** Một dòng chữ do Tesseract đọc, kèm độ tin cậy 0..100 và số thứ tự khối văn bản chứa nó. */
data class TessLine(val line: TextLine, val confidence: Float, val block: Int)

/** Một dòng đọc theo vùng cắt cho trước: chữ, độ tin cậy 0..100 và khung bao phần chữ (toạ độ ảnh). */
data class TessRow(
    val text: String, val confidence: Float, val left: Int, val top: Int, val right: Int, val bottom: Int
)

/**
 * OCR bằng Tesseract cho các bộ chữ mà ML Kit không hỗ trợ: Kirin (Nga, Ukraina...), Hy Lạp,
 * Ả Rập, Do Thái, Thái, Lào, Khmer, Myanmar, Gruzia, Armenia, các chữ Ấn Độ ngoài Devanagari...
 * Dữ liệu ngôn ngữ (tessdata_fast, 1–10 MB mỗi ngôn ngữ): tiếng Nga đóng kèm sẵn trong bộ cài, các
 * ngôn ngữ khác được tải ở lần dùng đầu tiên.
 */
class TesseractEngine(context: Context) {
    companion object {
        private const val TAG = "ScreenTranslator"
        private const val URL_BASE = "https://raw.githubusercontent.com/tesseract-ocr/tessdata_fast/main/"

        /** Mã Google Dịch -> mã dữ liệu Tesseract (chỉ các ngôn ngữ ML Kit không đọc được). */
        private val TESS = mapOf(
            "ru" to "rus", "uk" to "ukr", "be" to "bel", "bg" to "bul", "sr" to "srp", "mk" to "mkd",
            "kk" to "kaz", "ky" to "kir", "mn" to "mon", "tg" to "tgk", "tt" to "tat",
            "el" to "ell", "ar" to "ara", "fa" to "fas", "ur" to "urd", "ps" to "pus", "sd" to "snd",
            "ug" to "uig", "iw" to "heb", "yi" to "yid", "th" to "tha", "lo" to "lao", "km" to "khm",
            "my" to "mya", "ka" to "kat", "hy" to "hye", "am" to "amh", "ti" to "tir", "si" to "sin",
            "ta" to "tam", "te" to "tel", "kn" to "kan", "ml" to "mal", "gu" to "guj", "pa" to "pan",
            "or" to "ori", "bn" to "ben", "as" to "asm", "dv" to "div",
        )

        fun tessLangFor(googleCode: String): String? = TESS[googleCode]

        fun googleCodeFor(tessLang: String): String? = TESS.entries.firstOrNull { it.value == tessLang }?.key
    }

    private val appContext = context.applicationContext
    private val dataDir by lazy { File(appContext.filesDir, "tesseract") }
    private val mutex = Mutex()
    private val dataMutex = Mutex()
    private var api: TessBaseAPI? = null
    private var apiLang: String? = null

    /** [close] có thể được gọi khi một lượt nhận dạng còn chạy ở luồng nền: xem [BusyGate]. */
    private val gate = BusyGate { recycleApi() }

    private fun dataFile(lang: String) = File(File(dataDir, "tessdata"), "$lang.traineddata")

    fun hasData(lang: String): Boolean = dataFile(lang).let { it.exists() && it.length() > 100_000 }

    /** Tải dữ liệu ngôn ngữ nếu chưa có. [onDownload] được gọi trước khi bắt đầu tải. */
    suspend fun ensureData(lang: String, onDownload: (String) -> Unit): Boolean {
        if (hasData(lang)) return true
        // Từng lượt một: hai lượt cùng chép/tải sẽ ghi đè lên cùng một file tạm
        return dataMutex.withLock { if (hasData(lang)) true else fetchData(lang, onDownload) }
    }

    private suspend fun fetchData(lang: String, onDownload: (String) -> Unit): Boolean = withContext(Dispatchers.IO) {
        if (copyBundled(lang)) return@withContext true
        onDownload(lang)
        val target = dataFile(lang)
        target.parentFile?.mkdirs()
        val tmp = File(target.parentFile, "$lang.traineddata.part")
        try {
            val conn = URL("$URL_BASE$lang.traineddata").openConnection() as HttpURLConnection
            try {
                conn.connectTimeout = 15_000
                conn.readTimeout = 60_000
                if (conn.responseCode != 200) throw java.io.IOException("HTTP ${conn.responseCode}")
                conn.inputStream.use { input -> tmp.outputStream().use { input.copyTo(it) } }
            } finally {
                conn.disconnect()
            }
            if (tmp.length() < 100_000) throw java.io.IOException("file too small")
            tmp.renameTo(target)
        } catch (e: Exception) {
            Log.e(TAG, "tessdata download failed: $lang", e)
            tmp.delete()
            false
        }
    }

    /**
     * Dữ liệu đóng kèm trong bộ cài (assets/tessdata – hiện có tiếng Nga, dùng cho mọi chữ Kirin ở
     * chế độ tự nhận diện): chép ra bộ nhớ trong ở lần dùng đầu, không cần mạng.
     */
    private fun copyBundled(lang: String): Boolean {
        val target = dataFile(lang)
        val tmp = File(target.parentFile, "$lang.traineddata.part")
        return try {
            appContext.assets.open("tessdata/$lang.traineddata").use { input ->
                target.parentFile?.mkdirs()
                tmp.outputStream().use { input.copyTo(it) }
            }
            if (tmp.length() < 100_000) throw java.io.IOException("file too small")
            tmp.renameTo(target)
        } catch (e: java.io.IOException) {
            tmp.delete() // không đóng kèm ngôn ngữ này (FileNotFoundException) hoặc chép lỗi
            false
        }
    }

    /**
     * Đọc các dòng chữ trong [region] (null = cả ảnh). Trả về rỗng nếu không có dữ liệu ngôn ngữ.
     * Tesseract không an toàn đa luồng nên mọi lệnh gọi được tuần tự hóa.
     */
    suspend fun recognize(
        bitmap: Bitmap, lang: String, region: Rect?, onDownload: (String) -> Unit
    ): List<TessLine> {
        if (!ensureData(lang, onDownload)) return emptyList()
        return withApi(lang) { tess -> readPage(tess, bitmap, region) } ?: emptyList()
    }

    private fun readPage(tess: TessBaseAPI, bitmap: Bitmap, region: Rect?): List<TessLine> {
        val out = ArrayList<TessLine>()
        try {
            tess.setPageSegMode(TessBaseAPI.PageSegMode.PSM_AUTO)
            tess.setImage(bitmap)
            if (region != null) tess.setRectangle(region)
            tess.getUTF8Text() // chạy nhận dạng
            val iter = tess.getResultIterator() ?: return out
            try {
                iter.begin()
                var block = -1
                do {
                    if (block < 0 || iter.isAtBeginningOf(TessBaseAPI.PageIteratorLevel.RIL_BLOCK)) block++
                    val text = iter.getUTF8Text(TessBaseAPI.PageIteratorLevel.RIL_TEXTLINE)?.trim()
                    if (text.isNullOrEmpty()) continue
                    val conf = iter.confidence(TessBaseAPI.PageIteratorLevel.RIL_TEXTLINE)
                    val b = iter.getBoundingBox(TessBaseAPI.PageIteratorLevel.RIL_TEXTLINE)
                    // [left, top, right, bottom]; phòng trường hợp trả về [x, y, w, h]
                    val r = if (b[2] > b[0] && b[3] > b[1]) Rect(b[0], b[1], b[2], b[3])
                    else Rect(b[0], b[1], b[0] + b[2], b[1] + b[3])
                    out.add(TessLine(TextLine(text, r.left, r.top, r.right, r.bottom), conf, block))
                } while (iter.next(TessBaseAPI.PageIteratorLevel.RIL_TEXTLINE))
            } finally {
                iter.delete()
            }
        } catch (e: Exception) {
            Log.e(TAG, "tesseract failed", e)
        } finally {
            runCatching { tess.clear() }
        }
        return out
    }

    /**
     * Đọc từng dòng theo vùng cắt cho trước ([crops], toạ độ trên [bitmap] – thường là khung dòng của
     * ML Kit đã nới rộng: ML Kit tìm đúng vị trí dòng dù đọc sai chữ). Mỗi vùng được chuẩn hoá theo màu
     * chữ ([LineOcr]) rồi nhận dạng ở chế độ một dòng: tránh được lỗi dàn trang của Tesseract, chữ có
     * viền/nền màu và biểu tượng giao diện đè lên cuối dòng.
     * Kết quả cùng thứ tự với [crops]; null = không đọc được.
     */
    suspend fun recognizeRows(
        bitmap: Bitmap, lang: String, crops: List<Rect>, onDownload: (String) -> Unit
    ): List<TessRow?> {
        if (crops.isEmpty() || !ensureData(lang, onDownload)) return List(crops.size) { null }
        return withApi(lang) { tess ->
            crops.map { r ->
                try {
                    readRow(tess, bitmap, r)
                } catch (e: Exception) {
                    Log.e(TAG, "tesseract row failed", e)
                    null
                }
            }
        } ?: List(crops.size) { null }
    }

    private fun readRow(tess: TessBaseAPI, bitmap: Bitmap, crop: Rect): TessRow? {
        val left = maxOf(0, crop.left)
        val top = maxOf(0, crop.top)
        val w = minOf(bitmap.width, crop.right) - left
        val h = minOf(bitmap.height, crop.bottom) - top
        if (w < 8 || h < 8) return null
        val px = IntArray(w * h)
        bitmap.getPixels(px, 0, w, left, top, w, h)
        val res = LineOcr.read(px, w, h) { argb, aw, ah -> readLineImage(tess, argb, aw, ah) } ?: return null
        return TessRow(res.text, res.conf, left + res.left, top + res.top, left + res.right, top + res.bottom)
    }

    /** Nhận dạng ảnh của một dòng (đã chuẩn hoá), trả về các từ kèm độ tin cậy và vị trí ngang. */
    private fun readLineImage(tess: TessBaseAPI, argb: IntArray, w: Int, h: Int): List<OcrWord> {
        val out = ArrayList<OcrWord>()
        val bmp = Bitmap.createBitmap(argb, w, h, Bitmap.Config.ARGB_8888)
        try {
            tess.setPageSegMode(TessBaseAPI.PageSegMode.PSM_SINGLE_LINE)
            tess.setImage(bmp)
            tess.getUTF8Text() // chạy nhận dạng
            val iter = tess.getResultIterator() ?: return out
            try {
                iter.begin()
                do {
                    val text = iter.getUTF8Text(TessBaseAPI.PageIteratorLevel.RIL_WORD)?.trim()
                    if (text.isNullOrEmpty()) continue
                    val conf = iter.confidence(TessBaseAPI.PageIteratorLevel.RIL_WORD)
                    val b = iter.getBoundingBox(TessBaseAPI.PageIteratorLevel.RIL_WORD)
                    // [left, top, right, bottom]; phòng trường hợp trả về [x, y, w, h]
                    val wordRight = if (b[2] > b[0]) b[2] else b[0] + b[2]
                    val wordBottom = if (b[3] > b[1]) b[3] else b[1] + b[3]
                    out.add(OcrWord(text, conf, b[0], wordRight, b[1], wordBottom))
                } while (iter.next(TessBaseAPI.PageIteratorLevel.RIL_WORD))
            } finally {
                iter.delete()
            }
        } finally {
            runCatching { tess.clear() }
            bmp.recycle()
        }
        return out
    }

    /**
     * Chạy [block] với bộ nhận dạng của [lang], từng lượt một; null nếu đã [close] hoặc không khởi tạo
     * được. Lượt đang chạy không bị ngắt giữa chừng: [close] gọi lúc đó chỉ đánh dấu, bộ nhận dạng
     * được thu hồi khi lượt này xong (thu hồi ngay sẽ giải phóng vùng nhớ mà mã gốc còn đang dùng).
     */
    private suspend fun <T> withApi(lang: String, block: (TessBaseAPI) -> T): T? = mutex.withLock {
        withContext(Dispatchers.Default) {
            if (!gate.begin()) return@withContext null
            try {
                obtain(lang)?.let(block)
            } finally {
                gate.end()
            }
        }
    }

    /** Chỉ gọi trong một lượt [withApi] (giữa begin và end của [gate]). */
    private fun obtain(lang: String): TessBaseAPI? {
        api?.let { if (apiLang == lang) return it }
        recycleApi()
        val t = TessBaseAPI()
        if (!t.init(dataDir.absolutePath, lang, TessBaseAPI.OEM_LSTM_ONLY)) {
            Log.e(TAG, "tesseract init failed: $lang")
            t.recycle()
            return null
        }
        api = t
        apiLang = lang
        return t
    }

    private fun recycleApi() {
        runCatching { api?.recycle() }
        api = null
        apiLang = null
    }

    /** Đóng hẳn: sau lệnh này mọi lượt nhận dạng trả về rỗng. An toàn khi một lượt còn đang chạy. */
    fun close() = gate.close()
}
