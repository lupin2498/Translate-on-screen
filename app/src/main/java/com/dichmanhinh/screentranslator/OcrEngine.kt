package com.dichmanhinh.screentranslator

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Rect
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.devanagari.DevanagariTextRecognizerOptions
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.tasks.await
import kotlin.math.max
import kotlin.math.min

data class OcrBlock(val text: String, val rect: Rect, val lines: Int = 1)

/**
 * Nhận dạng chữ trên ảnh chụp màn hình.
 * - ML Kit (offline): La-tinh, Trung, Nhật, Hàn, Devanagari. Chữ của từng bộ chữ được lấy từ bộ
 *   nhận dạng chuyên cho bộ chữ đó, phần chữ La-tinh lấy từ bộ La-tinh (đọc dấu tiếng Việt tốt hơn).
 * - Tesseract (tải dữ liệu lần đầu): Kirin, Hy Lạp, Ả Rập, Thái... – các bộ chữ ML Kit không có.
 *   Ở chế độ tự động, khi phát hiện chữ Kirin bị đọc nhầm thành La-tinh thì đọc lại bằng Tesseract.
 */
class OcrEngine(context: Context, private val detector: LanguageDetector) {
    private enum class Script { LATIN, CHINESE, JAPANESE, KOREAN, DEVANAGARI }

    /** Tóm tắt lần OCR gần nhất (hiển thị thông báo, kiểm thử). */
    data class Report(
        val primary: String,
        val misreadLines: Int,
        val tesseractLang: String?,
        val tesseractLines: Int,
        val droppedGarbage: Int,
        /** Số ô chữ Hán đã đọc lại riêng (cắt sát nét chữ). */
        val hanCells: Int = 0,
    )

    @Volatile
    var lastReport: Report? = null
        private set

    private val tess = TesseractEngine(context)
    private val recognizers = HashMap<Script, TextRecognizer>()
    private var closed = false

    private fun recognizer(s: Script): TextRecognizer = synchronized(recognizers) {
        // Sau close() không tạo lại bộ nhận dạng (lượt dịch dở dang ở luồng nền): không còn ai đóng nó
        check(!closed) { "OCR đã đóng" }
        recognizers.getOrPut(s) {
            when (s) {
                Script.LATIN -> TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                Script.CHINESE -> TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
                Script.JAPANESE -> TextRecognition.getClient(JapaneseTextRecognizerOptions.Builder().build())
                Script.KOREAN -> TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
                Script.DEVANAGARI -> TextRecognition.getClient(DevanagariTextRecognizerOptions.Builder().build())
            }
        }
    }

    /** Bộ chữ phải dùng khi người dùng chọn cố định ngôn ngữ nguồn (null = không ép). */
    private fun forcedScript(lang: String): Script? = when {
        lang.startsWith("zh") -> Script.CHINESE
        lang == "ja" -> Script.JAPANESE
        lang == "ko" -> Script.KOREAN
        lang in setOf("hi", "mr", "ne", "sa", "mai", "bho", "doi", "gom") -> Script.DEVANAGARI
        else -> null
    }

    /** Nạp sẵn mô hình OCR để lần dịch đầu tiên nhanh hơn. */
    suspend fun warmUp(sourceLang: String) {
        val bmp = Bitmap.createBitmap(64, 32, Bitmap.Config.ARGB_8888)
        bmp.eraseColor(android.graphics.Color.WHITE)
        try {
            recognize(bmp, sourceLang)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // bỏ qua: chỉ là nạp sẵn
        } finally {
            bmp.recycle()
        }
    }

    /**
     * @param onDownload được gọi khi cần tải dữ liệu Tesseract (lần đầu dùng một ngôn ngữ).
     */
    suspend fun recognize(
        bitmap: Bitmap, sourceLang: String, onDownload: (String) -> Unit = {}
    ): List<OcrBlock> {
        val image = InputImage.fromBitmap(bitmap, 0)
        val tessLang = TesseractEngine.tessLangFor(sourceLang)
        val forced = forcedScript(sourceLang)
        val scripts = when {
            forced != null -> listOf(Script.LATIN, forced)
            tessLang != null -> listOf(Script.LATIN)
            else -> Script.values().toList() // tự động hoặc ngôn ngữ chữ La-tinh: dò mọi bộ chữ
        }
        // Giao việc cho từng bộ nhận dạng lần lượt theo một thứ tự cố định (La-tinh trước) rồi mới chờ kết
        // quả: các bộ vẫn chạy song song trong ML Kit, nhưng thứ tự không còn phụ thuộc luồng gọi hàm này.
        val tasks = scripts.map { s ->
            s to try {
                recognizer(s).process(image)
            } catch (e: Exception) {
                null
            }
        }
        val results: Map<Script, Text?> = tasks.associate { (s, task) ->
            s to try {
                task?.await()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
        }

        // Dòng chữ của bộ chữ chính + dòng La-tinh; bỏ phiên âm pinyin/furigana nằm trên chữ Hán
        val primary = forced ?: bestScript(results)
        val latinRich = richLinesOf(results[Script.LATIN])
        val latinRaw = latinRich.map { it.line }
        if (DebugInfo.shotDir != null) {
            // Chỉ khi kiểm thử tự động: từng dòng bộ La-tinh đọc được, kèm khung và độ tin cậy thấp nhất
            for (l in latinRich.take(60)) {
                android.util.Log.d(
                    "ScreenTranslator",
                    "latin '${l.line.text.take(48)}' box=${l.line.left},${l.line.top}-${l.line.right},${l.line.bottom} " +
                        "minConf=${l.words.minOfOrNull { it.conf }}"
                )
            }
        }
        val prim = if (primary != null) {
            primaryLinesOf(results[primary], primary, bitmap, latinRaw, latinRich.flatMap { it.words })
        } else Primary(emptyList(), 0)
        val primaryLines = prim.lines
        val hanBoxes = primaryLines.filter { ParagraphBuilder.hasHan(it.text) }
        val latinKept = ParagraphBuilder.removeRuby(latinRaw, hanBoxes).toHashSet()
        var lines = if (primary != null) {
            mergeScripts(
                ParagraphBuilder.removeRuby(primaryLines, hanBoxes), primary, latinRich.filter { it.line in latinKept }
            )
        } else latinRich.map { it.line }.filter { it in latinKept }

        // Chữ Kirin bị ML Kit đọc thành chữ La-tinh rác -> đọc lại bằng Tesseract
        val misread = lines.filter { OcrQuality.isMisreadLine(it.text) }
        val auto = sourceLang == Languages.AUTO
        // Chỉ nghi chữ Kirin khi có đủ bằng chứng (≥ 3 từ đáng ngờ), tránh tải dữ liệu vô ích
        val suspicious = misread.sumOf { OcrQuality.misreadTokenCount(it.text) } >= 3
        val useTessLang = tessLang ?: if (auto && suspicious) "rus" else null
        var tessAccepted: List<TessLine> = emptyList()
        var rowsRead = 0
        if (useTessLang != null) {
            val region = if (tessLang != null) null else regionAround(misread, bitmap.width, bitmap.height)
            // 1) Đọc lại TỪNG DÒNG theo khung dòng của ML Kit: ML Kit tìm đúng vị trí dòng dù đọc sai
            //    chữ, còn Tesseract đọc đúng chữ nhưng dàn trang kém (cắt vụn dòng, dính biểu tượng).
            var pageNeeded = true
            if (useTessLang in ROW_LANGS) {
                val cand = lines.withIndex().filter { isRowCandidate(it.value, region) }.take(MAX_ROWS)
                val all = lines
                val read = tess.recognizeRows(
                    bitmap, useTessLang, cand.map { rowCrop(it.value, all, bitmap.width, bitmap.height) }, onDownload
                )
                val out = lines.toMutableList()
                var unread = 0
                for ((k, c) in cand.withIndex()) {
                    val m = c.value
                    val t = read[k]
                    val ok = t != null && acceptRow(m, t, useTessLang)
                    if (ok) {
                        // Chữ và khung chữ của Tesseract (sát nét chữ hơn khung ML Kit – khung ML Kit có
                        // dòng cao bất thường làm hỏng việc ghép đoạn); khung lạ thì giữ vị trí dọc ML Kit
                        val tight = (t!!.bottom - t.top).toFloat() / m.height in 0.4f..1.2f
                        out[c.index] = TextLine(
                            t.text, t.left, if (tight) t.top else m.top,
                            max(t.right, t.left + 1), if (tight) t.bottom else m.bottom
                        )
                        rowsRead++
                    } else if (OcrQuality.isMisreadLine(m.text)) unread++
                    android.util.Log.d(
                        "ScreenTranslator",
                        "row[$k] ${if (ok) "OK" else "--"} conf=${t?.confidence?.toInt()} " +
                            "ml='${m.text.take(40)}' tess='${t?.text?.take(60)}'"
                    )
                }
                lines = out
                // Phần lớn dòng rác đã đọc lại được thì không cần đọc cả trang nữa (chậm, hay vụn dòng)
                pageNeeded = rowsRead == 0 || unread * 4 > rowsRead + unread
                android.util.Log.i(
                    "ScreenTranslator",
                    "tesseract[$useTessLang] rows=${cand.size} read=$rowsRead unread=$unread page=$pageNeeded"
                )
            }
            // 2) Đọc cả vùng (Tesseract tự dàn trang): bộ chữ không đọc theo dòng được, hoặc còn nhiều
            //    dòng chưa đọc lại được ở bước 1.
            if (pageNeeded) {
                val tLines = tess.recognize(bitmap, useTessLang, region, onDownload)
                    .filter { it.confidence >= 50f && scriptMatches(it.line.text, useTessLang) }
                val (kept, accepted) = arbitrate(lines, tLines)
                android.util.Log.i(
                    "ScreenTranslator",
                    "tesseract[$useTessLang] lines=${tLines.size} accepted=${accepted.size} ml=${lines.size}->${kept.size}"
                )
                lines = kept
                tessAccepted = accepted
            }
        }
        // Không bao giờ dịch chữ rác còn sót lại (một từ lạ đơn lẻ như tên hàm thì giữ)
        fun isGarbage(l: TextLine) = OcrQuality.isMisreadLine(l.text) &&
            (useTessLang != null || OcrQuality.misreadTokenCount(l.text) >= 2)
        val garbage = lines.count { isGarbage(it) }
        lines = lines.filterNot { isGarbage(it) }

        lastReport = Report(
            primary = (primary ?: Script.LATIN).name,
            misreadLines = misread.size,
            tesseractLang = useTessLang,
            tesseractLines = rowsRead + tessAccepted.size,
            droppedGarbage = garbage,
            hanCells = prim.cells,
        )
        return (ParagraphBuilder.build(lines) + tessParagraphs(tessAccepted))
            .filter { ParagraphBuilder.isTranslatable(it.text) }
            .map { OcrBlock(it.text, Rect(it.left, it.top, it.right, it.bottom), it.lines) }
    }

    /** Dòng của bộ chữ chính và số ô chữ Hán đã đọc lại riêng. */
    private class Primary(val lines: List<TextLine>, val cells: Int)

    /** Dòng ML Kit kèm khung và độ tin cậy của từng từ, từng ký tự. */
    private class MlLine(val line: TextLine, val words: List<OcrGlyph>, val symbols: List<OcrGlyph>)

    /** Các dòng của kết quả ML Kit (toạ độ cộng thêm [dx], [dy] khi ảnh là một vùng cắt). */
    private fun richLinesOf(text: Text?, dx: Int = 0, dy: Int = 0): List<MlLine> {
        val out = ArrayList<MlLine>()
        text ?: return out
        for (block in text.textBlocks) {
            for (line in block.lines) {
                val box = line.boundingBox ?: continue
                val t = line.text.trim()
                if (t.isEmpty()) continue
                val words = ArrayList<OcrGlyph>()
                val symbols = ArrayList<OcrGlyph>()
                for (e in line.elements) {
                    e.boundingBox?.let {
                        words.add(OcrGlyph(e.text, e.confidence, it.left + dx, it.top + dy, it.right + dx, it.bottom + dy))
                    }
                    var first = true
                    for (sym in e.symbols) {
                        val sb = sym.boundingBox ?: continue
                        symbols.add(
                            OcrGlyph(sym.text, sym.confidence, sb.left + dx, sb.top + dy, sb.right + dx, sb.bottom + dy, first)
                        )
                        first = false
                    }
                }
                out.add(MlLine(TextLine(t, box.left + dx, box.top + dy, box.right + dx, box.bottom + dy), words, symbols))
            }
        }
        return out
    }

    /**
     * Dòng của bộ chữ chính (Trung/Nhật/Hàn/Devanagari). Bộ chữ Trung có lúc gộp nhiều hàng của một
     * bảng thành một "dòng" cao bất thường: cắt vùng đó theo từng hàng (vị trí hàng lấy từ các dòng
     * chữ La-tinh) và nhận dạng lại từng dải. Dòng trộn chữ Hán với phiên âm thì tách theo bộ chữ
     * (theo khung từng ký tự); ô chữ Hán ngắn mà cách đọc đáng ngờ thì đọc lại riêng ô đó.
     */
    private suspend fun primaryLinesOf(
        text: Text?, s: Script, bitmap: Bitmap, latin: List<TextLine>, latinWords: List<OcrGlyph>
    ): Primary {
        val raw = richLinesOf(text)
        if (raw.isEmpty()) return Primary(emptyList(), 0)
        val med = raw.map { it.line.height }.sorted()[raw.size / 2]
        class Src(val piece: HanCells.Piece, val symbols: List<OcrGlyph>)
        val pieces = ArrayList<Src>()
        for (ml in raw) {
            val l = ml.line
            var src = listOf(ml)
            if (l.height > 1.7f * med) {
                val bands = rowBands(l, latin)
                if (bands.size >= 2) {
                    android.util.Log.i("ScreenTranslator", "re-ocr multi-row line '${l.text.take(40)}' bands=${bands.size}")
                    src = bands.flatMap { reocr(bitmap, s, it) }
                }
            }
            for (m in src) {
                for (p in HanCells.split(m.line, m.symbols)) {
                    // Chữ Hán do chữ La-tinh kế bên bị đọc nhầm ("不用西"): bỏ
                    val t = HanCells.trimCovered(p, latinWords) ?: continue
                    pieces.add(Src(t, m.symbols))
                }
            }
        }
        val kept = HanCells.dedupe(pieces.map { it.piece }).toHashSet()
        // Đọc lại các ô đáng ngờ nhất trước; giới hạn số ô để không làm chậm màn hình nhiều chữ
        val cells = pieces.filter { it.piece in kept && HanCells.isDoubtful(it.piece) }
            .sortedBy { it.piece.minConf }.take(MAX_CELLS)
        val reread = HashMap<HanCells.Piece, TextLine?>()
        val budget = intArrayOf(MAX_CELL_READS)
        for (c in cells) {
            if (budget[0] <= 0) break
            reread[c.piece] = rereadCell(bitmap, s, c.piece, c.symbols, latinWords, budget)
        }
        val out = ArrayList<TextLine>()
        for (src in pieces) {
            val p = src.piece
            if (p !in kept) continue
            if (reread.containsKey(p)) reread[p]?.let { out.add(it) } else out.add(p.line)
        }
        return Primary(out, cells.size)
    }

    /**
     * Đọc lại một ô chữ Hán trên ảnh cắt sát nét chữ của riêng ô đó (xem [HanCells]). Trả về dòng thay
     * cho ô (chữ đã sửa, khung sát nét chữ), hoặc null nếu ở đó thật ra không có chữ Hán nào.
     * [budget] = số lần nhận dạng còn được dùng cho cả màn hình (trừ dần).
     */
    private suspend fun rereadCell(
        bitmap: Bitmap, s: Script, p: HanCells.Piece, lineGlyphs: List<OcrGlyph>, latinWords: List<OcrGlyph>,
        budget: IntArray
    ): TextLine? {
        val first = HanCells.readingOf(p)
        val sr = HanCells.searchRect(p, lineGlyphs, latinWords, bitmap.width, bitmap.height)
        if (sr.width < 8 || sr.height < 8) return p.line
        val px = IntArray(sr.width * sr.height)
        bitmap.getPixels(px, 0, sr.width, sr.left, sr.top, sr.width, sr.height)
        val searchGray = LineImage.lumaGray(px, sr.width, sr.height)
        val box = HanCells.tightBox(searchGray, sr) ?: return p.line
        val ink = HanCells.inkColumns(searchGray, sr, box)
        val c = HanCells.cropRect(sr, box, bitmap.width, bitmap.height)
        val cw = c[2] - c[0]
        val ch = c[3] - c[1]
        if (cw < 8 || ch < 8) return p.line
        val cpx = IntArray(cw * ch)
        bitmap.getPixels(cpx, 0, cw, c[0], c[1], cw, ch)
        // Chữ nhỏ thì phóng to để mỗi chữ cao khoảng 48 điểm ảnh trở lên (chữ đủ lớn thì giữ nguyên:
        // đo trên ảnh mẫu, phóng to chữ cao ~50 điểm ảnh không làm kết quả tốt hơn)
        val bh = box[3] - box[1]
        var base = if (bh >= 32) 1 else min(3, (48 + bh - 1) / max(1, bh))
        while (base < 4 && min(cw, ch) * base < 32) base++
        val maxScale = max(base, CELL_MAX_GLYPH / max(1, bh))
        val tol = max(2, (0.1f * bh).toInt())

        /** Đọc ảnh cắt đã chuẩn hoá [gray] (null = ảnh gốc) ở tỉ lệ [scale]; null nếu bộ nhận dạng lỗi. */
        suspend fun read(gray: ByteArray?, scale: Int): HanCells.Reading? {
            val src = if (gray != null) {
                Bitmap.createBitmap(LineImage.toArgbPadded(gray, cw, ch, 0), cw, ch, Bitmap.Config.ARGB_8888)
            } else Bitmap.createBitmap(bitmap, c[0], c[1], cw, ch)
            val img = if (scale == 1) src else Bitmap.createScaledBitmap(src, cw * scale, ch * scale, true)
            // Bị huỷ giữa chừng thì không thu hồi ảnh ngay (bộ nhận dạng có thể còn đang đọc nó)
            val reading = try {
                val syms = richLinesOf(recognizer(s).process(InputImage.fromBitmap(img, 0)).await()).flatMap { it.symbols }
                // Khung ký tự về toạ độ ảnh gốc để so với các cột có mực của ô
                HanCells.readingOf(
                    syms.map { g ->
                        g.copy(left = c[0] + g.left / scale, top = c[1] + g.top / scale,
                            right = c[0] + (g.right + scale - 1) / scale, bottom = c[1] + (g.bottom + scale - 1) / scale)
                    }, ink, tol
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                null
            }
            if (img !== src) img.recycle()
            src.recycle()
            return reading
        }

        // Các cách chuẩn hoá ảnh/tỉ lệ, xếp theo độ chính xác đo trên ảnh mẫu; đọc lần lượt cho tới khi
        // đủ căn cứ chọn (thường chỉ cần 1-2 lần)
        val colors = LineImage.analyze(cpx, cw, ch)
        val tried = HashSet<String>()
        val reads = ArrayList<HanCells.Reading>()
        var result: String? = null
        for ((i, v) in CELL_VARIANTS.withIndex()) {
            if (budget[0] <= 0) break
            val scale = min(base * v.second, maxScale)
            if (!tried.add("${v.first}$scale")) continue
            val gray: ByteArray? = when (v.first) {
                "luma" -> LineImage.lumaGray(cpx, cw, ch)
                "text" -> (if (colors != null) LineImage.textGray(cpx, cw, ch, colors, 0) else null) ?: continue
                else -> null
            }
            budget[0]--
            reads.add(read(gray, scale) ?: continue)
            result = HanCells.decide(first, reads, more = i < CELL_VARIANTS.size - 1)
            if (result != null) break
        }
        val final = result ?: HanCells.decide(first, reads, more = false) ?: first.text
        android.util.Log.d(
            "ScreenTranslator",
            "han cell '${first.text}' first=$first reads=$reads -> '$final' crop=${c.joinToString(",")} x$base"
        )
        val left = sr.left + box[0]
        val top = sr.top + box[1]
        val right = sr.left + box[2]
        val bottom = sr.top + box[3]
        return when {
            // Không lần đọc lại nào thấy chữ Hán: lần đầu là đọc nhầm (nếu chính nó cũng rất thiếu tin cậy)
            final.isEmpty() -> if (HanCells.dropWhenUnread(p)) null else p.line
            final == first.text -> TextLine(p.line.text, left, top, right, bottom)
            else -> TextLine(final, left, top, right, bottom)
        }
    }

    /** Chia khung [l] thành các dải ngang theo vị trí các hàng chữ La-tinh nằm trong nó. */
    private fun rowBands(l: TextLine, latin: List<TextLine>): List<Rect> {
        val inside = latin.filter { (it.top + it.bottom) / 2 in l.top..l.bottom }
        if (inside.size < 2) return emptyList()
        val tol = inside.map { it.height }.sorted()[inside.size / 2] / 2
        val centers = inside.map { (it.top + it.bottom) / 2 }.sorted()
        val rows = ArrayList<Int>()
        var cur = arrayListOf(centers[0])
        for (c in centers.drop(1)) {
            if (c - cur.last() > tol) {
                rows.add(cur.average().toInt()); cur = arrayListOf(c)
            } else cur.add(c)
        }
        rows.add(cur.average().toInt())
        if (rows.size < 2) return emptyList()
        val bounds = listOf(l.top) + rows.zipWithNext { a, b -> (a + b) / 2 } + listOf(l.bottom)
        return bounds.zipWithNext { a, b -> Rect(l.left, a, l.right, b) }
    }

    /** Nhận dạng lại một vùng nhỏ của ảnh bằng bộ chữ [s]. */
    private suspend fun reocr(bitmap: Bitmap, s: Script, r: Rect): List<MlLine> {
        val left = max(0, r.left - 4)
        val top = max(0, r.top - 4)
        val right = min(bitmap.width, r.right + 4)
        val bottom = min(bitmap.height, r.bottom + 4)
        if (right - left < 8 || bottom - top < 8) return emptyList()
        val crop = Bitmap.createBitmap(bitmap, left, top, right - left, bottom - top)
        return try {
            richLinesOf(recognizer(s).process(InputImage.fromBitmap(crop, 0)).await(), left, top)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            emptyList()
        } finally {
            crop.recycle()
        }
    }

    /**
     * Ghép dòng Tesseract thành đoạn theo khối văn bản Tesseract đã nhận ra (khung chữ, tiêu đề...),
     * chỉ tách khi có khoảng trống dọc lớn. Khung dòng của Tesseract có thể lẫn biểu tượng xung
     * quanh nên không dùng luật so cỡ chữ như với ML Kit.
     */
    private fun tessParagraphs(lines: List<TessLine>): List<Paragraph> {
        val out = ArrayList<Paragraph>()
        for ((_, group) in lines.groupBy { it.block }) {
            val sorted = group.map { it.line }.sortedBy { it.top }
            val med = sorted.map { it.height }.sorted()[sorted.size / 2]
            var run = arrayListOf(sorted[0])
            for (i in 1 until sorted.size) {
                if (sorted[i].top - run.last().bottom > 1.2f * med) {
                    out.add(toParagraph(run)); run = arrayListOf(sorted[i])
                } else run.add(sorted[i])
            }
            out.add(toParagraph(run))
        }
        return out
    }

    private fun toParagraph(run: List<TextLine>) = Paragraph(
        ParagraphBuilder.fixOcrCase(ParagraphBuilder.joinLines(run.map { it.text })),
        run.minOf { it.left }, run.minOf { it.top }, run.maxOf { it.right }, run.maxOf { it.bottom }, run.size
    )

    /**
     * Bộ chữ không phải La-tinh xuất hiện nhiều nhất (null nếu gần như không có).
     */
    private fun bestScript(results: Map<Script, Text?>): Script? {
        var best: Script? = null
        var bestScore = 0
        for ((s, text) in results) {
            if (s == Script.LATIN || text == null) continue
            val chars = text.text.count { scoreChar(s, it) > 0 }
            val letters = text.text.count { it.isLetter() }.coerceAtLeast(1)
            // Bộ chữ phải chiếm phần đáng kể (≥ 10% chữ cái, hoặc ≥ 20 ký tự): bộ nhận dạng chữ
            // Nhật/Trung đọc chữ Nga cũng ra vài ký tự kana/Hán lạc.
            if (chars < 2 || (chars < 20 && chars < 0.10f * letters)) continue
            val score = text.text.sumOf { scoreChar(s, it) }
            if (score > bestScore) {
                best = s; bestScore = score
            }
        }
        return best
    }

    private fun scoreChar(s: Script, ch: Char): Int {
        val c = ch.code
        val han = c in 0x4E00..0x9FFF || c in 0x3400..0x4DBF
        val kana = c in 0x3040..0x30FF
        val hangul = c in 0xAC00..0xD7AF || c in 0x1100..0x11FF || c in 0x3130..0x318F
        val deva = c in 0x0900..0x097F
        return when (s) {
            Script.CHINESE -> if (han) 2 else 0
            Script.JAPANESE -> if (kana) 3 else if (han) 1 else 0
            Script.KOREAN -> if (hangul) 2 else 0
            Script.DEVANAGARI -> if (deva) 2 else 0
            Script.LATIN -> 0
        }
    }

    private fun hasScript(text: String, s: Script): Boolean = text.any { scoreChar(s, it) > 0 }

    /**
     * Dòng có chữ của bộ chữ chính lấy từ bộ nhận dạng chuyên; dòng chữ La-tinh lấy từ bộ La-tinh,
     * trừ chỗ chồng lên dòng của bộ chữ chính (bộ La-tinh đọc chữ Hán thành rác): ở dòng như vậy chỉ
     * bỏ các từ đè lên chữ Hán, phần còn lại (phiên âm, nghĩa nằm cùng hàng) vẫn giữ.
     */
    private fun mergeScripts(primary: List<TextLine>, s: Script, latin: List<MlLine>): List<TextLine> {
        val scriptLines = primary.filter { hasScript(it.text, s) }
        val latinKept = ArrayList<TextLine>()
        for (l in latin) {
            if (scriptLines.none { overlap(it, l.line) >= 0.3f }) latinKept.add(l.line)
            else latinKept.addAll(HanCells.cutAround(l.words, scriptLines).filter { ParagraphBuilder.isTranslatable(it.text) })
        }
        val extra = primary.filter { p ->
            !hasScript(p.text, s) && latinKept.none { overlap(it, p) >= 0.3f }
        }
        return scriptLines + latinKept + extra
    }

    /**
     * Chọn giữa cách đọc của ML Kit và Tesseract theo mức "giống ngôn ngữ thật".
     * Không bao giờ thay dòng có chữ Hán/kana/hangul/Devanagari (ML Kit chuyên các chữ này).
     */
    private suspend fun arbitrate(
        ml: List<TextLine>, tessLines: List<TessLine>
    ): Pair<List<TextLine>, List<TessLine>> {
        val result = ml.toMutableList()
        val accepted = ArrayList<TessLine>()
        for (t in tessLines) {
            val text = t.line.text
            if (text.count { it.isLetter() } < 4) continue
            val over = result.filter { overlap(it, t.line) >= 0.3f }
            if (over.any { m -> m.text.any { ParagraphBuilder.isCjk(it) || it.code in 0x0900..0x097F } }) continue
            val tScore = detector.score(text)
            if (over.isEmpty()) {
                if (tScore >= 0.8f && text.count { it.isLetter() } >= 6) accepted.add(t)
                continue
            }
            val mlBad = over.any { OcrQuality.isMisreadLine(it.text) }
            val mScore = if (mlBad) 0f else detector.score(over.sortedBy { it.left }.joinToString(" ") { it.text })
            if ((mlBad && tScore >= 0.6f) || (tScore >= 0.8f && tScore > mScore + 0.3f)) {
                result.removeAll(over.toSet())
                accepted.add(t)
            }
        }
        return result to accepted
    }

    /** Dòng ML Kit đáng đọc lại bằng Tesseract: có chữ cái, không phải chữ Hán/kana/hangul/Devanagari. */
    private fun isRowCandidate(l: TextLine, region: Rect?): Boolean {
        if (l.height < 8 || l.width < 8 || l.text.count { it.isLetter() } < 2) return false
        if (l.text.any { ParagraphBuilder.isCjk(it) || it.code in 0x0900..0x097F }) return false
        return region == null || region.contains((l.left + l.right) / 2, (l.top + l.bottom) / 2)
    }

    /**
     * Vùng cắt để đọc lại dòng [l]. Khung dòng của ML Kit hay cắt sát, có khi mất cả chữ cái đầu dòng
     * ("Николай" -> "4иколай") nên nới ngang ~0,8 chiều cao dòng – nhưng không lấn sang dòng chữ khác
     * nằm cùng hàng (ô bên cạnh của bảng, nhãn nút). Chiều dọc chỉ nới ít để không dính dòng trên/dưới.
     */
    private fun rowCrop(l: TextLine, all: List<TextLine>, w: Int, h: Int): Rect {
        val mx = (ROW_MARGIN_X * l.height).toInt()
        val my = max(2, (ROW_MARGIN_Y * l.height).toInt())
        var left = l.left - mx
        var right = l.right + mx
        for (o in all) {
            if (o === l) continue
            val vOverlap = min(l.bottom, o.bottom) - max(l.top, o.top)
            if (vOverlap < 0.5f * min(l.height, o.height)) continue
            if (o.right <= l.left) left = max(left, (o.right + l.left) / 2)
            else if (o.left >= l.right) right = min(right, (o.left + l.right) / 2)
        }
        return Rect(max(0, left), max(0, l.top - my), min(w, right), min(h, l.bottom + my))
    }

    /**
     * Có nhận cách đọc [t] của Tesseract thay cho dòng ML Kit [m] không.
     * Dòng ML Kit là chữ rác (chữ Kirin đọc thành La-tinh): chỉ cần Tesseract đủ tin cậy và đúng bộ chữ.
     * Dòng ML Kit trông như chữ La-tinh bình thường: chỉ thay khi Tesseract rất chắc và cách đọc của
     * nó "giống ngôn ngữ thật" hơn hẳn (tránh đổi "TOP" thành "ТОР").
     */
    private suspend fun acceptRow(m: TextLine, t: TessRow, tessLang: String): Boolean {
        val text = t.text
        val letters = text.count { it.isLetter() }
        if (letters < 2 || !scriptMatches(text, tessLang)) return false
        if (OcrQuality.isMisreadLine(m.text)) return t.confidence >= ROW_MIN_CONF
        if (letters < 4 || t.confidence < 75f) return false
        val tScore = detector.score(text)
        return tScore >= 0.8f && tScore > detector.score(m.text) + 0.3f
    }

    private fun scriptMatches(text: String, tessLang: String): Boolean =
        if (tessLang in CYRILLIC) OcrQuality.cyrillicRatio(text) >= 0.6f
        else OcrQuality.nonLatinRatio(text) >= 0.6f

    private val CYRILLIC = setOf("rus", "ukr", "bel", "bul", "srp", "mkd", "kaz", "kir", "mon", "tgk", "tat")

    /**
     * Ngôn ngữ đọc lại theo từng dòng của ML Kit: chữ cái viết từ trái sang phải, hình dáng gần chữ
     * La-tinh nên bộ La-tinh của ML Kit vẫn tìm đúng vị trí dòng (Kirin, Hy Lạp).
     */
    private val ROW_LANGS = CYRILLIC + "ell"

    private companion object {
        /** Độ tin cậy tối thiểu (0..100) của một dòng Tesseract đọc theo khung ML Kit. */
        const val ROW_MIN_CONF = 55f

        /** Quá nhiều dòng thì đọc từng dòng chậm hơn đọc cả trang. */
        const val MAX_ROWS = 80

        /** Lề nới quanh khung dòng ML Kit khi cắt ảnh để đọc từng dòng (tỉ lệ theo chiều cao dòng). */
        const val ROW_MARGIN_X = 0.8f
        const val ROW_MARGIN_Y = 0.12f

        /** Số ô chữ Hán tối đa đọc lại trên một màn hình (mỗi ô thường 1-2 lần nhận dạng ảnh nhỏ). */
        const val MAX_CELLS = 12

        /** Tổng số lần nhận dạng ảnh nhỏ tối đa cho việc đọc lại ô chữ Hán trên một màn hình. */
        const val MAX_CELL_READS = 30

        /** Không phóng ảnh ô tới mức chữ cao quá chừng này (điểm ảnh). */
        const val CELL_MAX_GLYPH = 220

        /**
         * Các cách đọc lại một ô: (cách chuẩn hoá ảnh, hệ số phóng). Số ô đọc đúng trên 12 ô của ảnh mẫu
         * (cắt tay): luma x1 12, text x1 12, raw x1 11, luma x2 11, raw x2 11, text x3 12.
         */
        val CELL_VARIANTS = listOf("luma" to 1, "text" to 1, "raw" to 1, "luma" to 2, "raw" to 2, "text" to 3)
    }

    /** Vùng bao quanh các dòng chữ rác, nới rộng để lấy cả tiêu đề/dòng lân cận. */
    private fun regionAround(lines: List<TextLine>, w: Int, h: Int): Rect? {
        if (lines.isEmpty()) return null
        val lh = lines.map { it.height }.sorted()[lines.size / 2]
        val r = Rect(lines.minOf { it.left }, lines.minOf { it.top }, lines.maxOf { it.right }, lines.maxOf { it.bottom })
        r.inset(-2 * lh, -4 * lh)
        return Rect(max(0, r.left), max(0, r.top), min(w, r.right), min(h, r.bottom))
    }

    /** Diện tích giao / diện tích của khung nhỏ hơn. */
    private fun overlap(a: TextLine, b: TextLine): Float {
        val iw = min(a.right, b.right) - max(a.left, b.left)
        val ih = min(a.bottom, b.bottom) - max(a.top, b.top)
        if (iw <= 0 || ih <= 0) return 0f
        val minArea = min(a.width.toLong() * a.height, b.width.toLong() * b.height).coerceAtLeast(1)
        return (iw.toLong() * ih).toFloat() / minArea
    }

    fun close() {
        synchronized(recognizers) {
            closed = true
            recognizers.values.forEach { runCatching { it.close() } }
            recognizers.clear()
        }
        tess.close()
    }
}
