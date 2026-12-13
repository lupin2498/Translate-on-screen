package com.dichmanhinh.screentranslator

import kotlin.math.max
import kotlin.math.min

/** Một ký tự hoặc một từ do OCR trả về, kèm độ tin cậy (0..1) và khung trên ảnh. */
data class OcrGlyph(
    val text: String, val conf: Float, val left: Int, val top: Int, val right: Int, val bottom: Int,
    /** Ký tự đầu của một từ (trước nó có dấu cách). */
    val wordStart: Boolean = false,
) {
    val width get() = right - left
    val height get() = bottom - top
}

/**
 * "Ô chữ Hán": vài chữ Hán/kana/hangul đứng riêng (ô của bảng từ vựng, nhãn, phụ đề ngắn) nằm cùng
 * hàng với chữ La-tinh. Bộ nhận dạng chữ Trung gộp cả hàng thành một dòng ("2。好吧hǎo ba Được thôi")
 * và khi đó hay đọc sai chính chữ Hán: thêm chữ ("妇好吧"), nhầm chữ ("好四"), biến chữ La-tinh kế bên
 * thành chữ Hán ("不用西"). Đọc lại riêng ô đó, cắt sát nét chữ, thì đúng.
 *
 * Ở đây là phần thuần Kotlin (kiểm thử được trên JVM): tách dòng theo bộ chữ bằng khung từng ký tự,
 * chọn ô đáng ngờ, tính vùng cắt và khung sát nét chữ.
 */
object HanCells {
    /** Ô dài hơn thế này là câu văn: bộ nhận dạng đọc theo ngữ cảnh, không cần đọc lại. */
    const val MAX_CELL_CHARS = 6

    /** Chữ Hán có độ tin cậy dưới mức này (trong dòng trộn chữ La-tinh) thì đọc lại cả ô. */
    private const val DOUBT_CONF = 0.6f

    /** Dưới mức này thì đọc lại kể cả khi dòng chỉ có chữ Hán. */
    private const val VERY_LOW_CONF = 0.3f

    /** Chữ Hán dưới mức này mà nằm đè lên một từ La-tinh rõ ràng thì là chữ La-tinh bị đọc nhầm. */
    private const val LOW_CONF = 0.5f

    private const val LATIN_CONF = 0.55f

    /** Số thứ tự đầu ô: "2。", "10.", "3)"; dấu chấm tròn có khi bị đọc thành "°". */
    private val ENUM_PREFIX = Regex("\\s*\\d{1,3}\\s*[。.、)）:°]\\s*")

    /**
     * Một mảnh cùng bộ chữ của dòng OCR. [glyphs] rỗng khi không có khung từng ký tự.
     * [trimmed] = đã bỏ bớt chữ Hán đọc nhầm ở hai đầu.
     */
    class Piece(val line: TextLine, val glyphs: List<OcrGlyph>, val mixed: Boolean, val trimmed: Boolean = false) {
        /** Các chữ CJK của mảnh. */
        val han: List<OcrGlyph> = glyphs.filter { cls(it) == true }
        val hanText: String get() = han.joinToString("") { g -> g.text.filter { isCjkLetter(it) } }
        val minConf: Float get() = han.minOfOrNull { it.conf } ?: 1f
    }

    fun isCjkLetter(c: Char) = c.isLetter() && ParagraphBuilder.isCjk(c)

    /** Các chữ CJK trong [text], bỏ mọi thứ khác. */
    fun cjkOnly(text: String): String = text.filter { isCjkLetter(it) }

    /** true = chữ CJK, false = chữ cái khác, null = chữ số/dấu (đi theo mảnh đang dở). */
    private fun cls(g: OcrGlyph): Boolean? = when {
        g.text.any { isCjkLetter(it) } -> true
        g.text.any { it.isLetter() } -> false
        else -> null
    }

    /**
     * Tách dòng thành các mảnh cùng bộ chữ theo khung từng ký tự (chính xác hơn hẳn cách ước lượng
     * theo độ rộng ký tự của [ParagraphBuilder.splitByScript]). Dòng không có chữ CJK giữ nguyên.
     */
    fun split(line: TextLine, symbols: List<OcrGlyph>): List<Piece> {
        val syms = symbols.filter { it.text.isNotBlank() && it.width > 0 && it.height > 0 }
        if (syms.none { cls(it) == true }) {
            // Không có khung ký tự (hoặc không có chữ CJK): tách theo cách ước lượng cũ
            return ParagraphBuilder.splitByScript(line).map { Piece(it, emptyList(), false) }
        }
        val mixed = syms.any { cls(it) == false }
        // Câu văn chỉ có chữ CJK: giữ nguyên dòng của bộ nhận dạng
        if (!mixed && syms.count { cls(it) == true } > MAX_CELL_CHARS) return listOf(Piece(line, syms, false))
        val out = ArrayList<Piece>()
        var cur = ArrayList<OcrGlyph>()
        var curCls: Boolean? = null
        for (g in syms) {
            val k = cls(g)
            if (k != null && curCls != null && k != curCls) {
                out.add(piece(cur, mixed)); cur = ArrayList()
            }
            if (k != null) curCls = k
            cur.add(g)
        }
        if (cur.isNotEmpty()) out.add(piece(cur, mixed))
        return out
    }

    private fun piece(glyphs: List<OcrGlyph>, mixed: Boolean, trimmed: Boolean = false): Piece {
        var gs = glyphs
        val first = gs.indexOfFirst { cls(it) == true }
        // Số thứ tự đầu ô không thuộc về từ: để nguyên trên màn hình, chỉ dịch phần chữ
        if (first > 0 && gs.count { cls(it) == true } <= MAX_CELL_CHARS &&
            ENUM_PREFIX.matches(textOf(gs.subList(0, first)))
        ) gs = gs.subList(first, gs.size)
        return Piece(lineOf(gs), gs, mixed, trimmed)
    }

    private fun lineOf(gs: List<OcrGlyph>) = TextLine(
        textOf(gs), gs.minOf { it.left }, gs.minOf { it.top }, gs.maxOf { it.right }, gs.maxOf { it.bottom }
    )

    /** Ghép chữ của các ký tự: có dấu cách giữa các từ, trừ khi một bên là chữ CJK. */
    fun textOf(gs: List<OcrGlyph>): String {
        val sb = StringBuilder()
        for (g in gs) {
            if (g.text.isEmpty()) continue
            if (g.wordStart && sb.isNotEmpty() && !ParagraphBuilder.isCjk(sb[sb.length - 1]) &&
                !ParagraphBuilder.isCjk(g.text[0])
            ) sb.append(' ')
            sb.append(g.text)
        }
        return sb.toString().trim()
    }

    /** Từ La-tinh đáng tin: ≥ 2 chữ cái, độ tin cậy cao, bề ngang hợp lý so với số ký tự. */
    fun isReliableWord(w: OcrGlyph): Boolean =
        w.text.count { it.isLetter() } >= 2 && w.conf >= LATIN_CONF && w.height > 0 &&
            w.width <= 0.95f * w.height * w.text.length

    private fun sameRow(a: OcrGlyph, top: Int, bottom: Int): Boolean =
        min(a.bottom, bottom) - max(a.top, top) >= 0.5f * min(a.height, bottom - top)

    /**
     * Bỏ chữ Hán đọc nhầm ở hai đầu mảnh: chữ có độ tin cậy thấp nằm đè lên một từ La-tinh mà bộ
     * La-tinh đọc rõ ("不用西": "西" chính là chữ "pú" kế bên). Trả null nếu không còn chữ Hán nào.
     */
    fun trimCovered(p: Piece, latinWords: List<OcrGlyph>): Piece? {
        if (p.han.isEmpty()) return p
        fun covered(g: OcrGlyph): Boolean {
            if (cls(g) != true || g.conf >= LOW_CONF) return false
            val cx = (g.left + g.right) / 2
            return latinWords.any { w -> isReliableWord(w) && cx in w.left..w.right && sameRow(w, g.top, g.bottom) }
        }
        var from = 0
        var to = p.glyphs.size
        while (true) {
            val i = (to - 1 downTo from).firstOrNull { cls(p.glyphs[it]) == true } ?: return null
            if (!covered(p.glyphs[i])) break
            to = i
        }
        while (true) {
            val i = (from until to).firstOrNull { cls(p.glyphs[it]) == true } ?: return null
            if (!covered(p.glyphs[i])) break
            from = i + 1
        }
        if (from == 0 && to == p.glyphs.size) return p
        return piece(p.glyphs.subList(from, to), p.mixed, trimmed = true)
    }

    /** Ô mà các lần đọc lại đều không thấy chữ Hán: bỏ hẳn nếu lần đọc đầu cũng rất thiếu tin cậy. */
    fun dropWhenUnread(p: Piece): Boolean = p.minConf < VERY_LOW_CONF

    /**
     * Một cách đọc của ô: các chữ CJK, độ tin cậy của từng chữ, và [complete] = các ký tự đọc được có
     * phủ hết nét chữ của ô không (đọc "不" cho ô "不要" thì nửa ô còn lại không có ký tự nào phủ).
     */
    class Reading(val text: String, val confs: List<Float>, val complete: Boolean = true) {
        override fun toString() = if (text.isEmpty()) "-" else
            text + ":" + confs.joinToString("/") { (it * 100).toInt().toString() } + if (complete) "" else "(thiếu)"
    }

    /** Cách đọc lần đầu (cả màn hình) của một mảnh. */
    fun readingOf(p: Piece): Reading = reading(p.han, null, 0)

    /**
     * Chữ CJK đọc được trên ảnh cắt của một ô, theo thứ tự từ trái sang phải. Ảnh nhỏ có lúc bị bộ
     * nhận dạng tách thành hai "dòng" chồng nhau ("不" và "不要"): ký tự đè lên ký tự đã có thì chỉ
     * giữ ký tự tin cậy hơn. [inkColumns] = các cột có mực của ô (cùng hệ toạ độ với [symbols]),
     * dùng để biết cách đọc có bỏ sót chữ nào không; [tol] = sai số cho phép của khung ký tự.
     */
    fun readingOf(symbols: List<OcrGlyph>, inkColumns: IntArray? = null, tol: Int = 0): Reading {
        val kept = ArrayList<OcrGlyph>()
        for (g in symbols.filter { cls(it) == true && it.width > 0 }.sortedBy { it.left }) {
            val last = kept.lastOrNull()
            if (last != null && min(last.right, g.right) - max(last.left, g.left) >= 0.5f * min(last.width, g.width)) {
                if (g.conf > last.conf) kept[kept.size - 1] = g
            } else kept.add(g)
        }
        return reading(kept, inkColumns, tol)
    }

    private fun reading(glyphs: List<OcrGlyph>, inkColumns: IntArray?, tol: Int): Reading {
        val sb = StringBuilder()
        val confs = ArrayList<Float>()
        for (g in glyphs) for (c in g.text) if (isCjkLetter(c)) { sb.append(c); confs.add(g.conf) }
        var complete = true
        if (inkColumns != null && inkColumns.isNotEmpty() && glyphs.isNotEmpty()) {
            val missed = inkColumns.count { x -> glyphs.none { x >= it.left - tol && x < it.right + tol } }
            complete = missed <= MAX_UNCOVERED * inkColumns.size
        }
        return Reading(sb.toString(), confs, complete)
    }

    /** Cách đọc bỏ sót quá tỉ lệ này số cột có mực của ô thì coi là đọc thiếu chữ. */
    private const val MAX_UNCOVERED = 0.3f

    /** Các cột có mực (toạ độ ảnh gốc) trong khung sát nét chữ [box] của vùng tìm [s]. */
    fun inkColumns(gray: ByteArray, s: Search, box: IntArray): IntArray {
        val out = ArrayList<Int>()
        for (x in box[0] until box[2]) if (colHasInk(gray, s.width, x, box[1], box[3])) out.add(s.left + x)
        return out.toIntArray()
    }

    /** Ô chữ Hán ngắn mà cách đọc lần đầu đáng ngờ. */
    fun isDoubtful(p: Piece): Boolean {
        if (p.han.isEmpty() || p.han.size > MAX_CELL_CHARS) return false
        return p.trimmed || (p.mixed && p.minConf < DOUBT_CONF) || p.minConf < VERY_LOW_CONF
    }

    /**
     * Bỏ mảnh chữ Hán trùng: bộ nhận dạng có lúc trả về cùng một chỗ hai lần ("10。真" và "真的Trán to").
     * Giữ mảnh nhiều chữ hơn.
     */
    fun dedupe(pieces: List<Piece>): List<Piece> {
        val kept = ArrayList<Piece>()
        for (p in pieces.sortedByDescending { it.han.size }) {
            if (p.han.isEmpty() || kept.none { k -> k.han.isNotEmpty() && overlapOfSmaller(k.line, p.line) >= 0.5f }) kept.add(p)
        }
        return pieces.filter { it in kept }
    }

    private fun overlapOfSmaller(a: TextLine, b: TextLine): Float {
        val iw = min(a.right, b.right) - max(a.left, b.left)
        val ih = min(a.bottom, b.bottom) - max(a.top, b.top)
        if (iw <= 0 || ih <= 0) return 0f
        val area = min(a.width.toLong() * a.height, b.width.toLong() * b.height).coerceAtLeast(1)
        return (iw.toLong() * ih).toFloat() / area
    }

    /** Vùng tìm nét chữ của một ô và các mốc dùng khi phân tích mực (toạ độ ảnh gốc). */
    class Search(
        val left: Int, val top: Int, val right: Int, val bottom: Int,
        /** Chiều cao ký tự ước lượng (khung ký tự của bộ nhận dạng, thường cao hơn nét chữ thật). */
        val glyphHeight: Int,
        /** Hàng giữa của các chữ Hán. */
        val centerY: Int,
        /** Chỗ bắt đầu của chữ khác liền sau/liền trước ô trên cùng dòng (-1 nếu không có). */
        val nextLeft: Int, val prevRight: Int,
    ) {
        val width get() = right - left
        val height get() = bottom - top
    }

    /**
     * Vùng ảnh để tìm nét chữ của ô: khung các chữ Hán nới thêm lề (khung ký tự của bộ nhận dạng chỉ
     * là lát cắt ước lượng, có khi hụt mất nửa chữ đầu), nhưng không lấn sang từ La-tinh cùng hàng mà
     * bộ La-tinh đọc rõ. [lineGlyphs] = mọi ký tự của dòng gốc: chỗ trống giữa ký tự liền trước/sau và
     * ô chữ Hán cũng thuộc vùng tìm.
     */
    fun searchRect(p: Piece, lineGlyphs: List<OcrGlyph>, latinWords: List<OcrGlyph>, w: Int, h: Int): Search {
        val han = p.han
        val l = han.minOf { it.left }
        val r = han.maxOf { it.right }
        val t = han.minOf { it.top }
        val b = han.maxOf { it.bottom }
        val gh = han.map { it.height }.sorted()[han.size / 2]
        val m = (0.3f * gh).toInt()
        var left = l - m
        var right = r + m
        // Lỗ hổng giữa ký tự liền trước/sau của dòng và ô chữ Hán
        val prev = lineGlyphs.filter { cls(it) != true && (it.left + it.right) / 2 < l }.maxOfOrNull { it.right }
        val next = lineGlyphs.filter { cls(it) != true && (it.left + it.right) / 2 > r }.minOfOrNull { it.left }
        if (prev != null && prev < left) left = max(prev, l - (1.5f * gh).toInt())
        if (next != null && next > right) right = min(next, r + (1.5f * gh).toInt())
        val cx = (l + r) / 2
        for (wd in latinWords) {
            if (!isReliableWord(wd) || !sameRow(wd, t, b)) continue
            if (wd.left > cx) right = min(right, wd.left - 1)
            else if (wd.right < cx) left = max(left, wd.right + 1)
        }
        val my = (0.15f * gh).toInt()
        val adj = (0.2f * gh).toInt()
        return Search(
            max(0, left), max(0, t - my), min(w, right), min(h, b + my), gh, (t + b) / 2,
            nextLeft = if (next != null && next - r <= adj) next else -1,
            prevRight = if (prev != null && l - prev <= adj) prev else -1,
        )
    }

    /**
     * Khung sát nét chữ của ô trong ảnh xám đã chuẩn hoá (chữ đen, nền trắng) của vùng tìm [s]: dải
     * ngang chứa hàng giữa của ô (bỏ phiên âm phía trên, gạch chân/đường kẻ phía dưới), rồi bỏ mảng mực
     * ở hai đầu không thuộc ô: mảng chạm mép vùng tìm, hoặc nằm ở chỗ chữ khác của dòng bắt đầu, và
     * cách phần còn lại một khoảng rõ (chữ cái của ô bên cạnh lọt vào vùng tìm).
     * Trả về [left, top, right, bottom] theo toạ độ của ảnh xám, hoặc null.
     */
    fun tightBox(gray: ByteArray, s: Search): IntArray? {
        val w = s.width
        val h = s.height
        val band = LineImage.inkBox(gray, w, h, max(4, (0.45f * s.glyphHeight).toInt()), s.centerY - s.top)
            ?: return null
        val top = band[1]
        val bottom = band[3]
        val bh = bottom - top
        // Các cột có mực trong dải -> các mảng liền nhau [from, to)
        val segs = ArrayList<IntArray>()
        var x = 0
        while (x < w) {
            if (!colHasInk(gray, w, x, top, bottom)) { x++; continue }
            val from = x
            while (x < w && colHasInk(gray, w, x, top, bottom)) x++
            segs.add(intArrayOf(from, x))
        }
        if (segs.isEmpty()) return null
        val gap = max(3, (0.25f * bh).toInt())
        val tol = (0.15f * s.glyphHeight).toInt()
        val nextX = if (s.nextLeft >= 0) s.nextLeft - s.left - tol else Int.MAX_VALUE
        val prevX = if (s.prevRight >= 0) s.prevRight - s.left + tol else Int.MIN_VALUE
        var lo = 0
        var hi = segs.size - 1
        while (hi > lo && segs[hi][0] - segs[hi - 1][1] >= gap && (segs[hi][1] >= w - 1 || segs[hi][0] >= nextX)) hi--
        while (hi > lo && segs[lo + 1][0] - segs[lo][1] >= gap && (segs[lo][0] <= 0 || segs[lo][1] <= prevX)) lo++
        return intArrayOf(segs[lo][0], top, segs[hi][1], bottom)
    }

    private fun colHasInk(gray: ByteArray, w: Int, x: Int, top: Int, bottom: Int): Boolean {
        for (y in top until bottom) if ((gray[y * w + x].toInt() and 0xFF) < 128) return true
        return false
    }

    /**
     * Lề quanh khung sát nét chữ khi cắt ảnh đưa vào bộ nhận dạng (tỉ lệ theo chiều cao chữ). Đo trên
     * ảnh mẫu: lề ~0,2 x ~0,15 chiều cao chữ đọc đúng cả 12/12 ô; thêm lề trắng rộng thì đọc sai nhiều.
     */
    const val PAD_X = 0.19f
    const val PAD_Y = 0.15f

    /** Vùng cắt cuối cùng (toạ độ ảnh gốc) quanh khung sát nét chữ [box] của vùng tìm [s]. */
    fun cropRect(s: Search, box: IntArray, w: Int, h: Int): IntArray {
        val bh = box[3] - box[1]
        val px = Math.round(PAD_X * bh)
        val py = Math.round(PAD_Y * bh)
        return intArrayOf(
            max(0, s.left + box[0] - px), max(0, s.top + box[1] - py),
            min(w, s.left + box[2] + px), min(h, s.top + box[3] + py)
        )
    }

    /** Lần đọc lại phải tin cậy cỡ này mới được sửa một chữ của lần đọc đầu khi chỉ có một mình nó. */
    private const val STRONG_CONF = 0.7f

    /**
     * [r] sửa lần đọc đầu [first] đúng ở chỗ lần đầu thiếu tin cậy: cùng số chữ, có chữ trùng nhau, và
     * mọi chữ khác nhau đều là chữ lần đầu đọc thiếu tin cậy còn lần đọc lại thì đọc rõ ("制謝" -> "謝謝").
     */
    fun repairs(first: Reading, r: Reading): Boolean {
        if (r.text.isEmpty() || r.text.length != first.text.length || r.text == first.text) return false
        if (r.confs.size != r.text.length || first.confs.size != first.text.length) return false
        var same = 0
        for (i in r.text.indices) {
            if (r.text[i] == first.text[i]) { same++; continue }
            if (first.confs[i] >= LOW_CONF || r.confs[i] < STRONG_CONF) return false
        }
        return same > 0
    }

    /**
     * Chọn cách đọc cuối cùng của ô. [first] = lần đọc đầu (cả màn hình), [reads] = các lần đọc lại
     * trên ảnh cắt sát đã có, [more] = còn cách đọc lại khác chưa thử.
     * Trả về chữ Hán của ô, "" nếu ô không có chữ Hán nào (lần đầu là đọc nhầm), null nếu cần đọc thêm.
     *
     * Căn cứ, theo thứ tự: (1) một lần đọc lại trùng lần đầu; (2) hai lần đọc lại trùng nhau; (3) một
     * lần đọc lại sửa đúng chỗ lần đầu thiếu tin cậy ([repairs]). Lần đọc thiếu chữ không được tính.
     */
    fun decide(first: Reading, reads: List<Reading>, more: Boolean): String? {
        val valid = reads.filter { it.text.isNotEmpty() && it.complete }
        if (first.text.isNotEmpty() && valid.any { it.text == first.text }) return first.text
        val agreed = valid.groupBy { it.text }.filter { it.value.size >= 2 }
            .maxByOrNull { e -> e.value.size + e.value.sumOf { r -> (r.confs.minOrNull() ?: 0f).toDouble() } / 100 }
        if (agreed != null) return agreed.key
        valid.firstOrNull { repairs(first, it) }?.let { return it.text }
        // Không cách đọc nào thấy chữ Hán (thử ít nhất ba cách nếu có): lần đầu là đọc nhầm
        val none = reads.all { it.text.isEmpty() }
        if (none && reads.size >= 3) return ""
        if (more) return null
        return if (none && reads.size >= 2) "" else first.text
    }

    /**
     * Phần còn lại của một dòng La-tinh sau khi bỏ các từ đè lên chữ của bộ chữ chính (bộ La-tinh đọc
     * chữ Hán thành rác: "2o T gD hảo ba" -> "2o" và "hảo ba"). Từ có độ tin cậy rất thấp chỉ cần
     * chạm vào chữ Hán là bỏ.
     */
    fun cutAround(words: List<OcrGlyph>, script: List<TextLine>): List<TextLine> {
        val out = ArrayList<TextLine>()
        var cur = ArrayList<OcrGlyph>()
        for (wd in words) {
            val covered = script.any { s ->
                val iw = min(wd.right, s.right) - max(wd.left, s.left)
                val ih = min(wd.bottom, s.bottom) - max(wd.top, s.top)
                iw > 0 && ih > 0 && (wd.conf < GARBAGE_CONF || iw.toLong() * ih >=
                    0.3f * min(wd.width.toLong() * wd.height, s.width.toLong() * s.height))
            }
            if (covered) {
                if (cur.isNotEmpty()) out.add(wordsLine(cur))
                cur = ArrayList()
            } else cur.add(wd)
        }
        if (cur.isNotEmpty()) out.add(wordsLine(cur))
        return out
    }

    /** Từ La-tinh dưới mức tin cậy này mà chạm vào chữ Hán thì là chữ Hán bị đọc thành rác. */
    private const val GARBAGE_CONF = 0.3f

    private fun wordsLine(ws: List<OcrGlyph>) = TextLine(
        ws.joinToString(" ") { it.text }, ws.minOf { it.left }, ws.minOf { it.top },
        ws.maxOf { it.right }, ws.maxOf { it.bottom }
    )
}
