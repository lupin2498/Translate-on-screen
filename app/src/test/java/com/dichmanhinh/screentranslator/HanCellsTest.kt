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

    private fun rd(text: String, vararg conf: Int, complete: Boolean = true) =
        HanCells.Reading(text, conf.map { it / 100f }, complete)

    @Test
    fun readingOfCellImage() {
        // Hai "dòng" chồng nhau "不" và "不要": không lặp chữ, giữ ký tự tin cậy hơn
        val syms = listOf(g("不", 60, 17, 8, 73, 62), g("不", 85, 18, 8, 72, 62), g("要", 80, 111, 8, 168, 62))
        val r = HanCells.readingOf(syms)
        assertEquals("不要", r.text)
        assertEquals(listOf(0.85f, 0.80f), r.confs)
        assertTrue(r.complete)
        // Thứ tự theo vị trí, bỏ chữ La-tinh và dấu
        assertEquals("可以", HanCells.readingOf(listOf(g("以", 80, 110, 0, 160, 50), g("|", 8, 0, 0, 5, 50), g("可", 80, 10, 0, 60, 50), g("k", 50, 170, 0, 180, 50))).text)
        assertEquals("", HanCells.readingOf(listOf(g("pu", 80, 0, 0, 40, 20))).text)
    }

    /** Số liệu thật của ô "不要" (ảnh cắt 185x70): bộ nhận dạng có lúc chỉ trả về một trong hai chữ. */
    @Test
    fun readingThatMissesAGlyphIsIncomplete() {
        // Mực của hai chữ nằm ở cột 17..72 và 110..168
        val ink = ((17 until 73) + (110 until 169)).toIntArray()
        assertTrue(HanCells.readingOf(listOf(g("不", 76, 17, 6, 73, 64), g("要", 50, 110, 6, 169, 64)), ink, 5).complete)
        // Chỉ đọc được "不" (độ tin cậy cao) hoặc chỉ "要": thiếu chữ
        val half = HanCells.readingOf(listOf(g("不", 84, 17, 11, 73, 64)), ink, 5)
        assertEquals("不", half.text)
        assertFalse(half.complete)
        assertFalse(HanCells.readingOf(listOf(g("要", 63, 110, 7, 169, 64)), ink, 5).complete)
        // Khung ký tự chỉ là lát cắt ước lượng: khung chữ đầu kéo dài tới chữ sau vẫn là đọc đủ
        assertTrue(HanCells.readingOf(listOf(g("好", 87, 16, 6, 118, 62), g("吧", 61, 118, 6, 170, 62)), ink, 5).complete)
        // Không có chữ CJK nào: không xét
        assertTrue(HanCells.readingOf(listOf(g("pu", 80, 0, 0, 40, 20)), ink, 5).complete)
    }

    @Test
    fun inkColumnsOfTightBox() {
        val w = 40
        val h = 20
        val gray = ByteArray(w * h) { -1 }
        for (y in 5 until 15) { for (x in 4 until 10) gray[y * w + x] = 0; for (x in 20 until 26) gray[y * w + x] = 0 }
        gray[2 * w + 30] = 0 // mực ngoài dải của ô: không tính
        val s = HanCells.Search(100, 50, 100 + w, 50 + h, 12, 60, -1, -1)
        assertEquals(((104 until 110) + (120 until 126)), HanCells.inkColumns(gray, s, intArrayOf(4, 5, 32, 15)).toList())
    }

    @Test
    fun decideBetweenReadings() {
        // Lần đọc lại đầu tiên trùng lần đầu: xong, không cần đọc thêm
        assertEquals("好的", HanCells.decide(rd("好的", 88, 55), listOf(rd("好的", 89, 91)), more = true))
        // Lần đầu đọc thừa chữ: cần hai lần đọc lại trùng nhau
        val extra = rd("妇好吧", 22, 35, 8)
        assertNull(HanCells.decide(extra, listOf(rd("好吧", 90, 75)), more = true))
        assertEquals("好吧", HanCells.decide(extra, listOf(rd("好吧", 90, 75), rd("好吧", 90, 37)), more = true))
        // Số liệu thật của ô "謝謝" bị đọc thành "制謝": hai cách đọc đầu hỏng, cách thứ ba đọc rõ đúng
        // chữ mà lần đầu thiếu tin cậy
        val thanks = rd("制謝", 18, 62)
        val reads = arrayListOf(rd("亚", 30), rd(""))
        assertNull(HanCells.decide(thanks, reads, more = true))
        reads.add(rd("謝謝", 82, 73))
        assertEquals("謝謝", HanCells.decide(thanks, reads, more = true))
        // Lần đọc lại chưa đủ rõ thì chưa sửa; có thêm một lần trùng với nó mới sửa
        val weak = arrayListOf(rd("亚", 30), rd(""), rd("謝謝", 60, 55))
        assertNull(HanCells.decide(thanks, weak, more = true))
        assertEquals("制謝", HanCells.decide(thanks, weak, more = false))
        weak.add(rd("謝謝", 86, 80))
        assertEquals("謝謝", HanCells.decide(thanks, weak, more = true))
        // Chữ mà lần đầu đọc chắc thì một lần đọc lại không đổi được
        val sure = rd("好四", 88, 72)
        assertNull(HanCells.decide(sure, listOf(rd("好吧", 90, 80)), more = true))
        assertEquals("好四", HanCells.decide(sure, listOf(rd("好吧", 90, 80)), more = false))
        assertEquals("好四", HanCells.decide(sure, listOf(rd("好吧", 90, 80), rd("好四", 70, 66)), more = true))
        // Lần đọc thiếu chữ không được tính: "不" (rất tự tin) không thắng được "不要"
        val want = rd("不要", 84, 30)
        val half = rd("不", 87, complete = false)
        assertNull(HanCells.decide(want, listOf(half, half), more = true))
        assertEquals("不要", HanCells.decide(want, listOf(half, half), more = false))
        assertEquals("不要", HanCells.decide(want, listOf(half, rd("不要", 76, 50)), more = true))
        // Không cách đọc nào thấy chữ Hán: thử đủ ba cách (nếu có) mới kết luận ô không có chữ
        val ghost = rd("匹", 12)
        assertNull(HanCells.decide(ghost, listOf(rd(""), rd("")), more = true))
        assertEquals("", HanCells.decide(ghost, listOf(rd(""), rd("")), more = false))
        assertEquals("", HanCells.decide(ghost, listOf(rd(""), rd(""), rd("")), more = true))
        assertEquals("匹", HanCells.decide(ghost, listOf(rd("")), more = false))
    }

    @Test
    fun repairNeedsAnAnchorAndAConfidentReading() {
        // Cùng số chữ, chữ khác nhau là chữ lần đầu thiếu tin cậy, lần đọc lại rõ
        assertTrue(HanCells.repairs(rd("好四", 88, 31), rd("好吧", 90, 75)))
        // Khác số chữ, hoặc không còn chữ nào trùng: không phải sửa
        assertFalse(HanCells.repairs(rd("妇好吧", 22, 35, 8), rd("好吧", 90, 75)))
        assertFalse(HanCells.repairs(rd("匹", 12), rd("四", 90)))
        assertFalse(HanCells.repairs(rd("好四", 88, 31), rd("好四", 90, 75)))
        assertFalse(HanCells.repairs(rd("好四", 88, 31), rd("", complete = true)))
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
