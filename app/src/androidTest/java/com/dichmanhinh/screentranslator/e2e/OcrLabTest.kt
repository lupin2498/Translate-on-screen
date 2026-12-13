package com.dichmanhinh.screentranslator.e2e

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.dichmanhinh.screentranslator.LanguageDetector
import com.dichmanhinh.screentranslator.LineImage
import com.dichmanhinh.screentranslator.OcrEngine
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * "Phòng thí nghiệm" OCR: chạy ML Kit thật trên ảnh mẫu và ghi kết quả thô (dòng, từ, ký tự, khung,
 * độ tin cậy) ra file JSON để phân tích ngoài máy. Không khẳng định gì – chỉ thu dữ liệu.
 * Kết quả: các file JSON trong thư mục lab của bộ nhớ ngoài của ứng dụng (workflow ocr-lab.yml kéo về và đưa lên nhánh ci-reports).
 */
@RunWith(AndroidJUnit4::class)
class OcrLabTest {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val ctx get() = inst.targetContext
    private val dir: File by lazy { File(ctx.getExternalFilesDir(null), "lab").apply { mkdirs() } }

    private val latin: TextRecognizer by lazy { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) }
    private val chinese: TextRecognizer by lazy {
        TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
    }

    private fun asset(name: String): Bitmap = inst.context.assets.open(name).use {
        BitmapFactory.decodeStream(it)
    }.copy(Bitmap.Config.ARGB_8888, false)

    /** Ảnh mẫu đặt giữa màn hình 1080x2400 nền trắng (gần giống khi hiện trong SampleTextActivity). */
    private fun onScreen(src: Bitmap): Pair<Bitmap, Int> {
        val out = Bitmap.createBitmap(1080, 2400, Bitmap.Config.ARGB_8888)
        out.eraseColor(Color.WHITE)
        val dy = (2400 - src.height) / 2
        Canvas(out).drawBitmap(src, ((1080 - src.width) / 2).toFloat(), dy.toFloat(), null)
        return out to dy
    }

    private fun run(r: TextRecognizer, bmp: Bitmap): Text = Tasks.await(r.process(InputImage.fromBitmap(bmp, 0)))

    private fun box(r: Rect?): JSONArray = JSONArray().apply {
        if (r != null) { put(r.left); put(r.top); put(r.right); put(r.bottom) }
    }

    private fun toJson(t: Text, symbols: Boolean): JSONObject {
        val blocks = JSONArray()
        for (b in t.textBlocks) {
            val lines = JSONArray()
            for (l in b.lines) {
                val els = JSONArray()
                for (e in l.elements) {
                    val eo = JSONObject().put("t", e.text).put("b", box(e.boundingBox))
                        .put("c", e.confidence.toDouble())
                    if (symbols) {
                        val syms = JSONArray()
                        for (s in e.symbols) {
                            syms.put(
                                JSONObject().put("t", s.text).put("b", box(s.boundingBox))
                                    .put("c", s.confidence.toDouble())
                            )
                        }
                        eo.put("s", syms)
                    }
                    els.put(eo)
                }
                lines.put(
                    JSONObject().put("t", l.text).put("b", box(l.boundingBox)).put("c", l.confidence.toDouble())
                        .put("a", l.angle.toDouble()).put("lang", l.recognizedLanguage).put("e", els)
                )
            }
            blocks.put(JSONObject().put("b", box(b.boundingBox)).put("l", lines))
        }
        return JSONObject().put("blocks", blocks)
    }

    private fun save(name: String, json: Any) {
        val f = File(dir, name)
        f.writeText(json.toString())
        Log.i(TAG, "saved ${f.absolutePath} (${f.length()} bytes)")
    }

    /** Kết quả ML Kit thô trên hai ảnh mẫu (ảnh gốc và ảnh đặt trên màn hình). */
    @Test
    fun dumpMlKit() {
        for ((asset, scripts) in listOf("video_text_ru.jpg" to listOf("latin"), "video_table_zh.jpg" to listOf("latin", "chinese"))) {
            val raw = asset(asset)
            val (screen, dy) = onScreen(raw)
            for (s in scripts) {
                val r = if (s == "latin") latin else chinese
                val base = asset.substringBefore('.')
                val t0 = System.currentTimeMillis()
                save("mlkit_${base}_${s}_raw.json", toJson(run(r, raw), true).put("w", raw.width).put("h", raw.height))
                val t1 = System.currentTimeMillis()
                save("mlkit_${base}_${s}_screen.json", toJson(run(r, screen), true).put("dy", dy))
                Log.i(TAG, "mlkit $base $s raw=${t1 - t0}ms screen=${System.currentTimeMillis() - t1}ms")
            }
        }
    }

    /** Các cách cắt/tiền xử lý ô chữ Hán của bảng từ vựng: cách nào đọc đúng 好吧, 不用? */
    @Test
    fun hanCells() {
        val src = asset("video_table_zh.jpg")
        // (top, bottom) của hai chữ Hán ở từng hàng; cột x của chữ Hán
        val rows = listOf(
            201 to 246, 324 to 370, 445 to 494, 568 to 616, 690 to 739, 815 to 860,
            934 to 984, 1056 to 1106, 1178 to 1228, 1305 to 1351, 1423 to 1474, 1549 to 1596
        )
        val out = JSONArray()
        for ((i, row) in rows.withIndex()) {
            val x0 = if (i < 9) 190 else 216
            val x1 = if (i < 9) 376 else 402
            val crops = linkedMapOf(
                "han" to Rect(x0, row.first - 12, x1, row.second + 12),
                "hanp" to Rect(x0, row.first - 52, x1, row.second + 12),
                "row" to Rect(0, row.first - 52, 1080, row.second + 16),
            )
            for ((cname, rect) in crops) {
                val crop = Bitmap.createBitmap(src, rect.left, rect.top, rect.width(), rect.height())
                val w = crop.width
                val h = crop.height
                val px = IntArray(w * h)
                crop.getPixels(px, 0, w, 0, 0, w, h)
                val colors = LineImage.analyze(px, w, h)
                val transforms = if (cname == "row") listOf("raw") else listOf("raw", "tc0", "tc1", "luma")
                for (tf in transforms) {
                    val gray = when (tf) {
                        "tc0" -> colors?.let { LineImage.textGray(px, w, h, it, 0) }
                        "tc1" -> colors?.let { LineImage.textGray(px, w, h, it, 1) }
                        "luma" -> LineImage.lumaGray(px, w, h)
                        else -> null
                    }
                    if (tf != "raw" && gray == null) continue
                    for (pad in intArrayOf(0, 24)) {
                        if (cname != "han" && pad > 0 && tf == "raw" && cname == "row") continue
                        val base: Bitmap = if (gray != null) {
                            val pw = w + 2 * pad
                            Bitmap.createBitmap(LineImage.toArgbPadded(gray, w, h, pad), pw, h + 2 * pad, Bitmap.Config.ARGB_8888)
                        } else if (pad > 0) {
                            val b = Bitmap.createBitmap(w + 2 * pad, h + 2 * pad, Bitmap.Config.ARGB_8888)
                            b.eraseColor(Color.WHITE)
                            Canvas(b).drawBitmap(crop, pad.toFloat(), pad.toFloat(), null)
                            b
                        } else crop
                        for (scale in intArrayOf(1, 2, 3)) {
                            val img = if (scale == 1) base
                            else Bitmap.createScaledBitmap(base, base.width * scale, base.height * scale, true)
                            val t = try { run(chinese, img) } catch (e: Exception) { null }
                            val o = JSONObject().put("row", i + 1).put("crop", cname).put("tf", tf)
                                .put("pad", pad).put("scale", scale)
                            if (t != null) {
                                o.put("text", t.text)
                                val syms = JSONArray()
                                for (b in t.textBlocks) for (l in b.lines) for (e in l.elements) for (s in e.symbols) {
                                    syms.put(JSONArray().put(s.text).put(Math.round(s.confidence * 100)).put(box(s.boundingBox)))
                                }
                                o.put("syms", syms)
                            } else o.put("error", true)
                            out.put(o)
                        }
                    }
                }
            }
            Log.i(TAG, "han row ${i + 1} done (${out.length()} variants so far)")
        }
        save("han_cells.json", out)
    }

    /** Kết quả của toàn bộ đường OCR hiện tại (OcrEngine) trên hai ảnh mẫu. */
    @Test
    fun pipeline() {
        val detector = LanguageDetector()
        val engine = OcrEngine(ctx, detector)
        try {
            for (asset in listOf("video_text_ru.jpg", "video_table_zh.jpg")) {
                val (screen, dy) = onScreen(asset(asset))
                val t0 = System.currentTimeMillis()
                val blocks = runBlocking { engine.recognize(screen, "auto") }
                val ms = System.currentTimeMillis() - t0
                val arr = JSONArray()
                for (b in blocks) {
                    arr.put(JSONObject().put("t", b.text).put("b", box(b.rect)).put("n", b.lines))
                    Log.i(TAG, "pipeline ${asset.take(12)} block ${b.rect.toShortString()} x${b.lines}: ${b.text.replace('\n', ' ')}")
                }
                Log.i(TAG, "pipeline $asset ms=$ms report=${engine.lastReport}")
                save(
                    "pipeline_${asset.substringBefore('.')}.json",
                    JSONObject().put("ms", ms).put("dy", dy).put("report", engine.lastReport.toString()).put("blocks", arr)
                )
            }
        } finally {
            engine.close()
            detector.close()
        }
    }

    private companion object {
        const val TAG = "ST-LAB"
    }
}
