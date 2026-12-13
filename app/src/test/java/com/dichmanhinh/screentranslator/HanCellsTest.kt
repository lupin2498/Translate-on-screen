package com.dichmanhinh.screentranslator

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Ô chữ Hán của bảng từ vựng (ảnh mẫu video_table_zh.jpg). Khung và độ tin cậy của ký tự dưới đây
 * là số liệu thật của bộ nhận dạng chữ Trung trên máy ảo (ảnh đặt trên màn hình 1080x2400).
 */
class HanCellsTest {
    private fun g(t: String, conf: Int, l: Int, top: Int, r: Int, b: Int, start: Boolean = false) =
        OcrGlyph(t, conf / 100f, l, top, r, b, start)

    /** Hàng 2: "2。好吧 hảo ba" bị đọc thành "2。妇好吧do ba". */
    private val row2 = listOf(
        g("2", 82, 7, 702, 104, 761, true), g("。", 23, 103, 700, 187, 758), g("妇", 22, 187, 698, 243, 756),
        g("好", 35, 243, 697, 303, 755), g("吧", 8, 304, 695, 425, 754), g("d", 16, 425, 692, 514, 751),
        g("o", 20, 514, 692, 542, 749), g("b", 55, 569, 691, 607, 748, true), g("a", 50, 607, 690, 649, 747),
    )
    private val row2Line = TextLine("2。妇好吧do ba", 7, 689, 649, 761)

    /** Các từ bộ La-tinh đọc được quanh hàng 2 (phiên âm phía trên, chữ Hán thành rác, phiên âm bên phải). */
    private val row2Latin = listOf(
        g("hắo", 68, 204, 674, 259, 698), g("ba", 82, 316, 676, 350, 698),
        g("2o", 53, 46, 701, 172, 760), g("T", 9, 198, 698, 261, 756), g("gD", 7, 301, 696, 365, 754),
        g("hảo", 60, 430, 692, 539, 751), g("ba", 73, 562, 690, 631, 748),
    )

    @Test
    fun mixedRowIsSplitBySymbolBoxesAndEnumeratorIsDropped() {
        val pieces = HanCells.split(row2Line, row2)
        assertEquals(listOf("妇好吧", "do ba"), pieces.map { it.line.text })
        val han = pieces[0]
        // Khung của ô = khung các ký tự Hán, không còn số thứ tự "2。"
        assertEquals(listOf(187, 695, 425, 756), listOf(han.line.left, han.line.top, han.line.right, han.line.bottom))
        assertEquals("妇好吧", han.hanText)
        assertTrue(han.mixed)
        assertEquals(0.08f, han.minConf, 0.001f)
        assertTrue(HanCells.isDoubtful(han))
        assertFalse(HanCells.isDoubtful(pieces[1]))
    }

    @Test
    fun shortCellKeepsWordsOfOtherScriptsApart() {
        val syms = listOf(
            g("1", 77, 31, 574, 58, 636, true), g("o", 19, 97, 582, 196, 644, true), g("好", 88, 195, 579, 294, 641),
            g("的", 55, 295, 577, 399, 639), g("h", 78, 398, 575, 477, 636), g("á", 34, 478, 575, 518, 635),
            g("o", 29, 518, 574, 547, 634), g("t", 37, 567, 573, 597, 633, true), g("o", 9, 597, 571, 647, 632),
        )
        val pieces = HanCells.split(TextLine("1 o好的háo to", 30, 565, 648, 645), syms)
        assertEquals(listOf("1 o", "好的", "háo to"), pieces.map { it.line.text })
    }

    @Test
    fun enumeratorOnlyDroppedWhenItIsOne() {
        // "3。不是": dòng chỉ có chữ Hán, số thứ tự bỏ, không đáng ngờ (độ tin cậy cao)
        val a = HanCells.split(
            TextLine("3。不是", 24, 821, 365, 883),
            listOf(g("3", 64, 24, 821, 74, 883, true), g("。", 36, 116, 821, 143, 883), g("不", 87, 199, 821, 264, 883), g("是", 76, 300, 821, 365, 883))
        )
        assertEquals(listOf("不是"), a.map { it.line.text })
        assertEquals(199, a[0].line.left)
        assertFalse(HanCells.isDoubtful(a[0]))
        // "2024年": chữ số là một phần của từ, không phải số thứ tự
        val b = HanCells.split(
            TextLine("2024年", 0, 0, 150, 30),
            listOf(g("2", 90, 0, 0, 20, 30, true), g("0", 90, 20, 0, 40, 30), g("2", 90, 40, 0, 60, 30), g("4", 90, 60, 0, 80, 30), g("年", 90, 80, 0, 110, 30))
        )
        assertEquals(listOf("2024年"), b.map { it.line.text })
    }

    @Test
    fun longSentenceAndLinesWithoutSymbolsAreKept() {
        val text = "今天天氣很好我們去公園"
        val syms = text.mapIndexed { i, c -> g(c.toString(), 40, i * 30, 0, i * 30 + 30, 30, i == 0) }
        val line = TextLine(text, 0, 0, 330, 30)
        val p = HanCells.split(line, syms)
        assertEquals(1, p.size)
        assertTrue(p[0].line === line)
        assertFalse(HanCells.isDoubtful(p[0]))
        // Không có khung ký tự: tách theo cách ước lượng cũ
        assertEquals(listOf("好的", "hao to"), HanCells.split(TextLine("好的hao to", 0, 0, 300, 40), emptyList()).map { it.line.text })
    }

    @Test
    fun hanGlyphMisreadFromLatinNeighbourIsTrimmed() {
        // "不用 pú dung" đọc thành "不用西": "西" đè lên từ "pú" mà bộ La-tinh đọc rõ
        val syms = listOf(g("不", 92, 208, 1416, 340, 1481, true), g("用", 67, 340, 1417, 414, 1481), g("西", 3, 440, 1418, 498, 1482))
        val p = HanCells.split(TextLine("不用西", 208, 1415, 498, 1485), syms)[0]
        val latin = listOf(g("pú", 73, 420, 1420, 505, 1484), g("dung", 90, 520, 1420, 658, 1484))
        val t = HanCells.trimCovered(p, latin)
        assertNotNull(t)
        assertEquals("不用", t!!.line.text)
        assertEquals(414, t.line.right)
        assertTrue(t.trimmed)
        assertTrue(HanCells.isDoubtful(t))
        // Từ La-tinh mờ nhạt (bộ La-tinh đọc chính chữ Hán thành rác) không làm mất chữ Hán
        assertTrue(HanCells.trimCovered(p, listOf(g("Sp", 30, 420, 1420, 505, 1484))) === p)
        // Cả ô là chữ đọc nhầm: bỏ
        val stray = HanCells.split(TextLine("い", 919, 551, 946, 599), listOf(g("い", 3, 919, 551, 946, 599)))[0]
        assertNull(HanCells.trimCovered(stray, listOf(g("đúng", 80, 890, 548, 1000, 612))))
    }

    @Test
    fun doubtfulCells() {
        fun cell(text: String, conf: Int, mixed: Boolean): HanCells.Piece {
            val syms = ArrayList<OcrGlyph>()
            text.forEachIndexed { i, c -> syms.add(g(c.toString(), conf, i * 50, 0, i * 50 + 50, 50, i == 0)) }
            if (mixed) syms.add(g("a", 90, text.length * 50, 0, text.length * 50 + 20, 50))
            return HanCells.split(TextLine(text, 0, 0, 400, 50), syms)[0]
        }
        assertTrue(HanCells.isDoubtful(cell("好吧", 55, true)))
        assertFalse(HanCells.isDoubtful(cell("好吧", 75, true)))
        assertFalse(HanCells.isDoubtful(cell("好吧", 55, false)))
        assertTrue(HanCells.isDoubtful(cell("好吧", 20, false)))
        assertFalse(HanCells.isDoubtful(cell("一二三四五六七", 20, true)))
    }

    @Test
    fun duplicatePiecesAreDropped() {
        val a = HanCells.split(TextLine("真", 220, 1289, 270, 1354), listOf(g("真", 33, 220, 1289, 270, 1354)))[0]
        val b = HanCells.split(
            TextLine("真的", 208, 1293, 418, 1356),
            listOf(g("真", 36, 208, 1293, 336, 1356), g("的", 65, 335, 1294, 418, 1356))
        )[0]
        assertEquals(listOf(b), HanCells.dedupe(listOf(a, b)))
    }

    @Test
    fun searchAreaStopsAtReliableLatinWords() {
        val han = HanCells.trimCovered(HanCells.split(row2Line, row2)[0], row2Latin)!!
        val s = HanCells.searchRect(han, row2, row2Latin, 1080, 2400)
        // Trái: khung ký tự nới 0,3 chiều cao; phải: dừng trước "hảo" (430); phiên âm phía trên không tính
        assertEquals(170, s.left)
        assertEquals(429, s.right)
        assertEquals(687, s.top)
        assertEquals(764, s.bottom)
        assertEquals(425, s.nextLeft)
        assertEquals(187, s.prevRight)
    }

    /** Ảnh xám tổng hợp: phiên âm phía trên có nét thấp chạm ô chữ Hán, mẩu chữ La-tinh ở mép phải. */
    @Test
    fun tightBoxDropsRubyAboveAndNeighbourFragments() {
        val w = 260; val h = 90
        val gray = ByteArray(w * h) { -1 }
        fun fill(l: Int, t: Int, r: Int, b: Int) { for (y in t until b) for (x in l until r) gray[y * w + x] = 0 }
        fill(40, 0, 180, 10)       // phiên âm
        fill(100, 10, 103, 22)     // nét thấp của "y" chạm tới đỉnh chữ Hán
        fill(30, 22, 85, 76)       // chữ Hán thứ nhất
        fill(125, 22, 190, 76)     // chữ Hán thứ hai (cách chữ đầu một khoảng lớn)
        fill(236, 30, 260, 76)     // nửa chữ cái của ô bên phải, chạm mép
        fill(0, 86, w, 88)         // đường kẻ bảng
        val s = HanCells.Search(1000, 500, 1000 + w, 500 + h, glyphHeight = 70, centerY = 500 + 48, nextLeft = -1, prevRight = -1)
        assertEquals(listOf(30, 22, 190, 76), HanCells.tightBox(gray, s)!!.toList())
        // Vùng cắt cuối: nới lề theo chiều cao chữ (54): ngang 10, dọc 8
        assertEquals(listOf(1020, 514, 1200, 584), HanCells.cropRect(s, intArrayOf(30, 22, 190, 76), 1080 + 1000, 2400).toList())
        // Mẩu chữ không chạm mép nhưng nằm đúng chỗ chữ khác của dòng bắt đầu: cũng bỏ
        val gray2 = gray.copyOf()
        for (y in 0 until h) for (x in 252 until w) gray2[y * w + x] = -1
        val s2 = HanCells.Search(1000, 500, 1000 + w, 500 + h, 70, 500 + 48, nextLeft = 1000 + 238, prevRight = -1)
        assertEquals(listOf(30, 22, 190, 76), HanCells.tightBox(gray2, s2)!!.toList())
        assertNull(HanCells.tightBox(ByteArray(w * h) { -1 }, s))
    }

    @Test
    fun readingOfCellImage() {
        // Hai "dòng" chồng nhau "不" và "不要": không lặp chữ
        val syms = listOf(g("不", 60, 17, 8, 73, 62), g("不", 85, 18, 8, 72, 62), g("要", 80, 111, 8, 168, 62))
        assertEquals("不要", HanCells.readingOf(syms))
        // Thứ tự theo vị trí, bỏ chữ La-tinh và dấu
        assertEquals("可以", HanCells.readingOf(listOf(g("以", 80, 110, 0, 160, 50), g("|", 8, 0, 0, 5, 50), g("可", 80, 10, 0, 60, 50), g("k", 50, 170, 0, 180, 50))))
        assertEquals("", HanCells.readingOf(listOf(g("pu", 80, 0, 0, 40, 20))))
    }

    @Test
    fun decideBetweenReadings() {
        // Lần đọc lại đầu tiên trùng lần đầu: xong, không cần đọc thêm
        assertEquals("好的", HanCells.decide("好的", "好的", null))
        // Khác: cần lần đọc thứ hai
        assertNull(HanCells.decide("妇好吧", "好吧", null))
        assertEquals("好吧", HanCells.decide("妇好吧", "好吧", "好吧"))
        assertEquals("好四", HanCells.decide("好四", "好吧", "好四"))
        // Ba cách đọc khác nhau: cần lần thứ ba phân xử
        assertNull(HanCells.decide("制謝", "謝謝", "射謝"))
        assertEquals("謝謝", HanCells.decide("制謝", "謝謝", "射謝", "謝謝"))
        assertEquals("制謝", HanCells.decide("制謝", "謝謝", "射謝", "剧謝"))
        assertEquals("制謝", HanCells.decide("制謝", "謝謝", "射謝", ""))
        // Cả hai lần đọc lại đều không thấy chữ Hán
        assertEquals("", HanCells.decide("匹", "", ""))
    }

    @Test
    fun latinLineIsCutAroundHan() {
        val han = listOf(TextLine("好吧", 200, 708, 366, 759))
        val line = listOf(row2Latin[2], row2Latin[3], row2Latin[4], row2Latin[5], row2Latin[6])
        assertEquals(listOf("2o", "hảo ba"), HanCells.cutAround(line, han).map { it.text })
        assertEquals(430, HanCells.cutAround(line, han)[1].left)
        // Từ rác độ tin cậy rất thấp chỉ chạm vào chữ Hán cũng bỏ ("Oi" phủ dấu chấm tròn và nửa chữ đầu)
        val oi = listOf(g("Oi", 11, 116, 1324, 264, 1379), g("xia", 80, 451, 1317, 533, 1371))
        assertEquals(listOf("xia"), HanCells.cutAround(oi, listOf(TextLine("謝謝", 200, 1318, 365, 1372))).map { it.text })
    }
}
