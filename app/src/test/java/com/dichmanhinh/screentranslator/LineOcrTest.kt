package com.dichmanhinh.screentranslator

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LineOcrTest {
    private val RED = 0xFFE01020.toInt()
    private val WHITE = 0xFFFFFFFF.toInt()
    private val BLACK = 0xFF000000.toInt()
    private val YELLOW = 0xFFFFEB00.toInt()

    /** Ảnh w×h nền [bg] với các hình chữ nhật (left, top, right, bottom, màu). */
    private fun image(w: Int, h: Int, bg: Int, vararg rects: IntArray): IntArray {
        val px = IntArray(w * h) { bg }
        for (r in rects) for (y in r[1] until r[3]) for (x in r[0] until r[2]) px[y * w + x] = r[4]
        return px
    }

    private fun gray(b: ByteArray, w: Int, x: Int, y: Int) = b[y * w + x].toInt() and 0xFF

    // ------------------------------------------------------------------ LineImage

    /** Chữ trắng viền đen trên nền đỏ (tiêu đề video): ruột chữ thành mực, viền và nền thành giấy. */
    @Test
    fun outlinedTextKeepsOnlyTheFill() {
        val w = 120; val h = 40
        // "nét chữ": viền đen dày bao quanh ruột trắng mảnh hơn (viền nhiều điểm ảnh hơn ruột)
        val px = image(w, h, RED, intArrayOf(20, 8, 60, 32, BLACK), intArrayOf(28, 14, 52, 26, WHITE))
        val colors = LineImage.analyze(px, w, h)!!
        assertEquals(2, LineImage.variants(colors))
        // Thử cả hai cách chọn màu chữ: đúng một cách cho "ruột trắng = mực, viền đen + nền đỏ = giấy"
        val ok = (0 until 2).count { v ->
            val g = LineImage.textGray(px, w, h, colors, v)!!
            gray(g, w, 40, 20) < 40 && gray(g, w, 22, 10) > 215 && gray(g, w, 5, 5) > 215
        }
        assertEquals(1, ok)
    }

    /** Chữ đen trên nền vàng có biểu tượng trắng đè lên: biểu tượng thành giấy, chữ thành mực. */
    @Test
    fun iconOfAnotherColorIsRemoved() {
        val w = 200; val h = 40
        val px = image(w, h, YELLOW, intArrayOf(10, 10, 150, 30, BLACK), intArrayOf(165, 6, 195, 34, WHITE))
        val colors = LineImage.analyze(px, w, h)!!
        val g = LineImage.textGray(px, w, h, colors, 0)!!
        assertTrue("chữ đen phải là mực", gray(g, w, 80, 20) < 40)
        assertTrue("biểu tượng trắng phải thành giấy", gray(g, w, 180, 20) > 215)
        assertTrue("nền vàng phải thành giấy", gray(g, w, 158, 3) > 215)
    }

    /** Mảng xám nhạt đứng riêng (bóng đổ của biểu tượng) bị xoá; răng cưa dính vào nét chữ được giữ. */
    @Test
    fun faintSpecksAwayFromInkAreRemoved() {
        val w = 60; val h = 20
        val g = ByteArray(w * h) { -1 } // toàn giấy trắng
        fun set(x: Int, y: Int, v: Int) { g[y * w + x] = v.toByte() }
        for (y in 5 until 15) for (x in 10 until 20) set(x, y, 0)       // nét chữ: mực đậm
        for (y in 5 until 15) set(20, y, 150)                            // răng cưa sát nét chữ
        for (y in 8 until 11) for (x in 40 until 43) set(x, y, 150)     // đốm xám đứng riêng
        LineImage.dropFaintSpecks(g, w, h)
        assertEquals(0, gray(g, w, 15, 10))
        assertEquals("răng cưa quanh nét chữ phải còn", 150, gray(g, w, 20, 10))
        assertEquals("đốm xám rời phải bị xoá", 255, gray(g, w, 41, 9))
    }

    /** Khung chữ chính: bỏ mẩu phiên âm lọt vào mép trên và gạch chân phía dưới. */
    @Test
    fun inkBoxKeepsTheMainBandOnly() {
        val w = 100; val h = 60
        val g = ByteArray(w * h) { -1 }
        fun fill(l: Int, t: Int, r: Int, b: Int) { for (y in t until b) for (x in l until r) g[y * w + x] = 0 }
        fill(30, 0, 60, 4)      // mẩu pinyin ở mép trên
        fill(20, 12, 80, 50)    // chữ Hán
        fill(5, 56, 95, 58)     // gạch chân
        assertEquals(listOf(20, 12, 80, 50), LineImage.inkBox(g, w, h, 30)!!.toList())
        // Chữ nét rời ("二"): dải mực chính còn thấp thì gộp dải kề gần nhất
        val g2 = ByteArray(w * h) { -1 }
        fun fill2(l: Int, t: Int, r: Int, b: Int) { for (y in t until b) for (x in l until r) g2[y * w + x] = 0 }
        fill2(30, 15, 70, 20)
        fill2(20, 40, 80, 46)
        assertEquals(listOf(20, 15, 80, 46), LineImage.inkBox(g2, w, h, 25)!!.toList())
        assertNull(LineImage.inkBox(ByteArray(w * h) { -1 }, w, h, 10))
    }

    /** Chữ sáng trên nền tối được đảo thành chữ đen trên nền trắng. */
    @Test
    fun lightTextOnDarkBackgroundIsInverted() {
        val w = 100; val h = 30
        val px = image(w, h, BLACK, intArrayOf(20, 8, 80, 22, WHITE))
        val colors = LineImage.analyze(px, w, h)!!
        val g = LineImage.textGray(px, w, h, colors, 0)!!
        assertTrue(gray(g, w, 50, 15) < 40)
        assertTrue(gray(g, w, 5, 5) > 215)
        val l = LineImage.lumaGray(px, w, h)
        assertTrue(gray(l, w, 50, 15) < 40)
        assertTrue(gray(l, w, 5, 5) > 215)
    }

    @Test
    fun singleColorImageHasNoText() {
        assertNull(LineImage.analyze(IntArray(40 * 20) { WHITE }, 40, 20))
        assertNull(LineImage.analyze(IntArray(4), 2, 2))
    }

    /** Vạch đặc suốt mép vùng cắt (mép khung nền) bị xoá; nét chữ thấp hơn vùng cắt thì giữ. */
    @Test
    fun fullHeightEdgeBarsAreCleared() {
        val w = 60; val h = 20
        val g = ByteArray(w * h) { -1 }
        for (y in 0 until h) { g[y * w] = 0; g[y * w + 1] = 0; g[y * w + w - 1] = 0 } // vạch ở hai mép
        for (y in 4 until 16) g[y * w + 10] = 0 // nét chữ (không cao trọn vùng cắt)
        for (x in 0 until w) g[x] = 0 // vạch ngang ở mép trên
        LineImage.clearEdgeBars(g, w, h)
        assertEquals(255, gray(g, w, 0, 10))
        assertEquals(255, gray(g, w, 1, 10))
        assertEquals(255, gray(g, w, w - 1, 10))
        assertEquals(255, gray(g, w, 30, 0))
        assertEquals(0, gray(g, w, 10, 8))
    }

    @Test
    fun scaleAndPadKeepGeometry() {
        val g = ByteArray(4 * 2) { 0 }
        val s = LineImage.scale(g, 4, 2, 8, 4)
        assertEquals(32, s.size)
        assertTrue(s.all { it.toInt() == 0 })
        val p = LineImage.toArgbPadded(g, 4, 2, 3)
        assertEquals(10 * 8, p.size)
        assertEquals(0xFFFFFFFF.toInt(), p[0])
        assertEquals(0xFF000000.toInt(), p[3 * 10 + 3])
    }

    // ------------------------------------------------------------------ LineOcr.clean

    private fun words(vararg w: Triple<String, Int, IntRange>) =
        w.map { OcrWord(it.first, it.second.toFloat(), it.third.first, it.third.last) }

    private fun cleaned(vararg w: Triple<String, Int, IntRange>) = LineOcr.clean(words(*w)).joinToString(" ") { it.text }

    /** Mép khung/biểu tượng ở cuối dòng bị đọc thành "|", "М", "Ш", "О": gọt bỏ. */
    @Test
    fun trailingJunkIsTrimmed() {
        assertEquals(
            "подали, свидетелем сам",
            cleaned(Triple("подали,", 93, 20..150), Triple("свидетелем", 96, 165..400), Triple("сам", 96, 415..480), Triple("|", 96, 560..566))
        )
        assertEquals(
            "Николай Губенко на",
            cleaned(Triple("Николай", 96, 20..180), Triple("Губенко", 96, 195..360), Triple("на", 96, 375..420), Triple("М", 64, 500..520))
        )
        assertEquals(
            "позвонила сопернице и",
            cleaned(Triple("позвонила", 93, 20..270), Triple("сопернице", 91, 287..550), Triple("и", 90, 567..593), Triple("О", 70, 642..665))
        )
        assertEquals(
            "стал последним",
            cleaned(Triple("стал", 96, 20..120), Triple("последним", 95, 140..410), Triple("у", 84, 465..478))
        )
        assertEquals(
            "министром культуры СССР.",
            cleaned(Triple("министром", 96, 20..240), Triple("культуры", 96, 256..436), Triple("СССР.", 95, 450..560), Triple("ци", 23, 730..768))
        )
    }

    /** Từ một chữ cái có nghĩa ở cuối dòng ("и" – "và") được giữ khi đứng sát phần chữ. */
    @Test
    fun realOneLetterWordsAreKept() {
        assertEquals(
            "позвонила сопернице и",
            cleaned(Triple("позвонила", 93, 20..270), Triple("сопернице", 91, 287..550), Triple("и", 51, 567..593))
        )
        assertEquals("А ведь путь", cleaned(Triple("А", 94, 10..36), Triple("ведь", 94, 50..140), Triple("путь", 90, 155..250)))
    }

    /** Biểu tượng cảm xúc giữa dòng đọc thành "®", "(2": bỏ; gạch nối và số thật thì giữ. */
    @Test
    fun midLineSymbolsAreDroppedButPunctuationKept() {
        assertEquals(
            "ЛАЙК, если ВЫ",
            cleaned(Triple("ЛАЙК,", 87, 20..140), Triple("®", 82, 160..190), Triple("если", 96, 210..300), Triple("ВЫ", 96, 315..375))
        )
        assertEquals(
            "ЛАЙК, если ВЫ",
            cleaned(Triple("ЛАЙК,", 83, 20..140), Triple("(2", 54, 160..190), Triple("если", 94, 210..300), Triple("ВЫ", 96, 315..375))
        )
        assertEquals(
            "СВАДЬБОЙ — И",
            cleaned(Triple("СВАДЬБОЙ", 93, 20..300), Triple("—", 91, 320..360), Triple("И", 96, 380..410))
        )
        assertEquals(
            "НА 57 ЛЕТ",
            cleaned(Triple("НА", 95, 20..90), Triple("57", 95, 110..170), Triple("ЛЕТ", 96, 190..290))
        )
    }

    // ------------------------------------------------------------------ LineOcr.read

    /** Cách chuẩn hoá đầu cho độ tin cậy thấp thì thử cách khác và lấy cách tốt nhất; toạ độ quy về vùng cắt. */
    @Test
    fun readFallsBackToTheBestVariant() {
        val w = 120; val h = 40
        val px = image(w, h, RED, intArrayOf(20, 8, 60, 32, BLACK), intArrayOf(28, 14, 52, 26, WHITE))
        var calls = 0
        val res = LineOcr.read(px, w, h) { _, aw, ah ->
            calls++
            assertEquals(w + 2 * LineOcr.PAD, aw)
            assertEquals(h + 2 * LineOcr.PAD, ah)
            if (calls == 1) listOf(OcrWord("ОНА\\ПО", 40f, 36, 76))
            else listOf(OcrWord("ОНА", 92f, 44, 68))
        }
        assertNotNull(res)
        assertEquals("ОНА", res!!.text)
        assertEquals(2, calls)
        assertEquals(28, res.left)
        assertEquals(52, res.right)
    }

    /** Đủ tin cậy ngay lần đầu thì không đọc lại (tiết kiệm thời gian). */
    @Test
    fun readStopsAtFirstConfidentVariant() {
        val w = 200; val h = 40
        val px = image(w, h, YELLOW, intArrayOf(10, 10, 150, 30, BLACK))
        var calls = 0
        val res = LineOcr.read(px, w, h) { _, _, _ ->
            calls++
            listOf(OcrWord("сорвалась.", 96f, 26, 166))
        }
        assertEquals(1, calls)
        assertEquals("сорвалась.", res!!.text)
    }

    /** Dòng thấp được phóng to trước khi nhận dạng; toạ độ kết quả vẫn theo vùng cắt gốc. */
    @Test
    fun smallLinesAreUpscaled() {
        val w = 100; val h = 20
        val px = image(w, h, WHITE, intArrayOf(10, 5, 60, 15, BLACK))
        val res = LineOcr.read(px, w, h) { _, aw, ah ->
            assertEquals(240 + 2 * LineOcr.PAD, aw) // 20 px -> 48 px (x2,4)
            assertEquals(48 + 2 * LineOcr.PAD, ah)
            listOf(OcrWord("да", 95f, LineOcr.PAD + 24, LineOcr.PAD + 144))
        }
        assertEquals(10, res!!.left)
        assertEquals(60, res.right)
    }

    @Test
    fun nothingReadableGivesNull() {
        val w = 100; val h = 30
        val px = image(w, h, WHITE, intArrayOf(10, 5, 60, 25, BLACK))
        assertNull(LineOcr.read(px, w, h) { _, _, _ -> emptyList() })
        assertNull(LineOcr.read(px, w, h) { _, _, _ -> listOf(OcrWord("|", 90f, 20, 24)) })
    }
}
