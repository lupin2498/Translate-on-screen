package com.dichmanhinh.screentranslator

import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Một từ do bộ nhận dạng trả về; vị trí theo toạ độ của ảnh dòng đã đưa vào. [top]/[bottom] là mép
 * trên/dưới của nét chữ (0, 0 nếu bộ nhận dạng không cho biết).
 */
data class OcrWord(
    val text: String, val conf: Float, val left: Int, val right: Int, val top: Int = 0, val bottom: Int = 0
)

/**
 * Đọc MỘT dòng chữ bằng bộ nhận dạng theo dòng (Tesseract): thử các cách chuẩn hoá ảnh
 * ([LineImage]: theo màu chữ, rồi theo độ sáng), gọt ký tự rác ở hai đầu dòng (biểu tượng giao diện,
 * mép khung chữ) và chọn cách đọc có độ tin cậy cao nhất.
 *
 * Mã thuần Kotlin: bộ nhận dạng thật được truyền vào qua tham số nên kiểm thử được trên JVM.
 */
object LineOcr {
    /**
     * [left]/[right], [top]/[bottom]: khung bao phần chữ giữ lại, theo toạ độ vùng cắt ban đầu
     * ([top] = 0, [bottom] = chiều cao vùng cắt nếu bộ nhận dạng không cho biết mép trên/dưới).
     */
    class Result(
        val text: String, val conf: Float, val left: Int, val right: Int, val top: Int, val bottom: Int,
        val variant: String
    )

    /** Lề trắng quanh ảnh dòng (Tesseract cần khoảng trống quanh chữ). */
    const val PAD = 16

    /** Đủ tin cậy để không cần thử cách chuẩn hoá khác. */
    private const val GOOD = 85f

    /** Hệ số phóng: dòng thấp hơn 40 px phóng lên ~48 px (tối đa 3 lần), dòng rất cao thu về ~80 px. */
    fun scaleFor(h: Int): Float = when {
        h < 40 -> min(3f, 48f / max(1, h))
        h > 110 -> 80f / h
        else -> 1f
    }

    /**
     * @param px điểm ảnh ARGB của vùng cắt quanh dòng chữ (w × h)
     * @param read nhận dạng ảnh một dòng (ARGB, rộng × cao) và trả về các từ theo thứ tự đọc
     */
    fun read(px: IntArray, w: Int, h: Int, read: (IntArray, Int, Int) -> List<OcrWord>): Result? {
        if (w < 8 || h < 8) return null
        val scale = scaleFor(h)
        val colors = LineImage.analyze(px, w, h)
        val tries = ArrayList<Pair<String, () -> ByteArray?>>()
        if (colors != null) {
            for (v in 0 until LineImage.variants(colors)) tries.add("color$v" to { LineImage.textGray(px, w, h, colors, v) })
        }
        tries.add("luma" to { LineImage.lumaGray(px, w, h) })
        var best: Result? = null
        for ((name, make) in tries) {
            val gray = make() ?: continue
            val sw = max(1, (w * scale).roundToInt())
            val sh = max(1, (h * scale).roundToInt())
            val scaled = if (sw == w && sh == h) gray else LineImage.scale(gray, w, h, sw, sh)
            val words = clean(read(LineImage.toArgbPadded(scaled, sw, sh, PAD), sw + 2 * PAD, sh + 2 * PAD))
            if (words.isEmpty()) continue
            val letters = words.sumOf { wd -> wd.text.count { it.isLetterOrDigit() } }
            if (letters == 0) continue
            // Độ tin cậy trung bình theo số chữ: từ dài đáng tin hơn ký tự lẻ
            val conf = words.sumOf { wd -> (wd.conf * wd.text.count { it.isLetterOrDigit() }).toDouble() }.toFloat() / letters
            val left = ((words.first().left - PAD) / scale).roundToInt().coerceIn(0, w)
            val right = ((words.last().right - PAD) / scale).roundToInt().coerceIn(left, w)
            // Mép trên/dưới của nét chữ: chỉ tính các từ có chữ cái (gạch nối, dấu chấm thấp hơn dòng)
            val boxed = words.filter { wd -> wd.bottom > wd.top && wd.text.any { it.isLetterOrDigit() } }
            var top = 0
            var bottom = h
            if (boxed.isNotEmpty()) {
                top = ((boxed.minOf { it.top } - PAD) / scale).roundToInt().coerceIn(0, h - 1)
                bottom = ((boxed.maxOf { it.bottom } - PAD) / scale).roundToInt().coerceIn(top + 1, h)
            }
            val r = Result(words.joinToString(" ") { it.text }, conf, left, right, top, bottom, name)
            if (best == null || r.conf > best.conf) best = r
            if (r.conf >= GOOD) break
        }
        return best
    }

    // ---------------------------------------------------------------- gọt rác ở hai đầu dòng

    /** Dấu câu thường gặp đứng riêng thành "từ" (gạch nối giữa hai vế, ngoặc kép...). */
    private const val PUNCT = "—–-.,!?:;…«»\"“”„'’()"

    /** Từ một chữ cái có nghĩa trong các ngôn ngữ chữ Kirin, Hy Lạp (không coi là rác khi đứng cuối dòng). */
    private const val ONE_LETTER_WORDS = "авиксуояжбієїйзАВИКСУОЯІЄЇηοΗΟ"

    /** Ký hiệu không bao giờ thuộc về một từ khi đứng ở mép từ. */
    private const val EDGE_NOISE = "_|\\~^`"

    private fun letters(t: String) = t.count { it.isLetterOrDigit() }

    /** Một "từ" chỉ gồm ký hiệu lạ (|, \, ®, ©...): Tesseract đọc biểu tượng/mép khung thành vậy. */
    private fun isSymbolJunk(t: String) = letters(t) == 0 && !t.all { it in PUNCT }

    /** Bỏ các từ rác: ký hiệu lạ ở bất kỳ đâu; mẩu chữ lạc lõng ở hai đầu dòng. */
    fun clean(words: List<OcrWord>): List<OcrWord> {
        // Ký hiệu lạ dính ở mép từ ("_до", "путь|"): mép khung, nét của dòng bên cạnh lọt vào vùng cắt
        var ws = words.map { w -> w.text.trim { it in EDGE_NOISE }.let { if (it == w.text) w else w.copy(text = it) } }
            .filter { it.text.isNotBlank() && !isSymbolJunk(it.text) }
        // "Từ" không có chữ cái nào mà độ tin cậy thấp: biểu tượng cảm xúc bị đọc thành "(2", "0)"...
        ws = ws.filter { w -> w.text.any { it.isLetter() } || w.conf >= 60f || w.text.all { it in PUNCT } }
        if (ws.size < 2) return ws.filter { letters(it.text) > 0 }
        while (ws.size > 1) {
            val gaps = ws.zipWithNext { a, b -> b.left - a.right }
            if (!isEdgeJunk(ws.last(), gaps.last(), typicalGap(gaps.dropLast(1)))) break
            ws = ws.dropLast(1)
        }
        while (ws.size > 1) {
            val gaps = ws.zipWithNext { a, b -> b.left - a.right }
            if (!isEdgeJunk(ws.first(), gaps.first(), typicalGap(gaps.drop(1)))) break
            ws = ws.drop(1)
        }
        // Dấu câu lạc ở đầu dòng (sau khi gọt) không có nghĩa
        while (ws.size > 1 && letters(ws.first().text) == 0 && ws.first().text.none { it in "«\"“„(—–-" }) ws = ws.drop(1)
        return ws
    }

    /** Khoảng cách giữa các từ của phần còn lại của dòng (trung vị); null nếu không có gì để so. */
    private fun typicalGap(gaps: List<Int>): Int? = if (gaps.isEmpty()) null else max(1, gaps.sorted()[gaps.size / 2])

    private fun isEdgeJunk(w: OcrWord, gap: Int, typical: Int?): Boolean {
        val n = letters(w.text)
        val far = typical != null && gap > 2.5f * typical
        if (n == 0) return w.conf < 60f || far
        if (n > 2) return false
        if (n == 1 && w.text.length == 1 && w.text[0] in ONE_LETTER_WORDS) return w.conf < 30f || (far && w.conf < 90f)
        // Một-hai ký tự lạc: độ tin cậy thấp, hoặc đứng tách xa phần chữ
        return w.conf < 60f || (far && w.conf < 90f) || (n == 1 && w.text[0].isUpperCase() && w.conf < 90f)
    }
}
