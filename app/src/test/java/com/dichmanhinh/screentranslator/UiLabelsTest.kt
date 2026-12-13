package com.dichmanhinh.screentranslator

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UiLabelsTest {
    private fun item(text: String, left: Int, top: Int, target: Boolean, h: Int = 40, lines: Int = 1) =
        UiLabels.Item(text, left, top, left + text.length * 20, top + h, lines, target)

    @Test
    fun knownFeatureNamesAreKept() {
        assertTrue(UiLabels.isKnownName("Shorts"))
        assertTrue(UiLabels.isKnownName("REELS"))
        assertTrue(UiLabels.isKnownName(" Messenger "))
        assertFalse("từ thường của tiếng Anh vẫn phải dịch", UiLabels.isKnownName("Files"))
        assertFalse("động từ thường, không phải tên nút", UiLabels.isKnownName("shorts"))
        assertFalse(UiLabels.isKnownName("Shorts are fun"))
        assertFalse(UiLabels.isKnownName("Home"))
    }

    /** Thanh điều hướng YouTube tiếng Việt: "Shorts" không được dịch thành "quần short". */
    @Test
    fun brandLabelInLocalizedNavBarIsKept() {
        val items = listOf(
            item("Trang chủ", 40, 2300, true),
            item("Shorts", 280, 2302, false),
            item("Kênh đăng ký", 620, 2300, true),
            item("Bạn", 940, 2301, true),
            item("The weather is beautiful today", 100, 600, false),
        )
        assertEquals(setOf(1), UiLabels.keep(items))
    }

    /** Tên riêng chưa có trong danh sách vẫn được giữ khi cả hàng nhãn đã Việt hoá. */
    @Test
    fun unknownCapitalizedNameInLocalizedRowIsKept() {
        val items = listOf(
            item("Trang chủ", 40, 100, true),
            item("Lotus", 300, 100, false),
            item("Tin nhắn", 560, 100, true),
        )
        assertEquals(setOf(1), UiLabels.keep(items))
    }

    /** Màn hình tiếng nước ngoài: hàng nhãn toàn tiếng Anh thì vẫn dịch bình thường. */
    @Test
    fun foreignRowIsStillTranslated() {
        val items = listOf(
            item("Home", 40, 100, false),
            item("Search", 300, 100, false),
            item("Library", 560, 100, false),
        )
        assertTrue(UiLabels.keep(items).isEmpty())
    }

    /** Chỉ có một nhãn tiếng Việt bên cạnh: chưa đủ bằng chứng, vẫn dịch. */
    @Test
    fun oneTargetSiblingIsNotEnough() {
        val items = listOf(item("Trang chủ", 40, 100, true), item("Search", 300, 100, false))
        assertTrue(UiLabels.keep(items).isEmpty())
    }

    /** Hàng có câu chữ nước ngoài khác thì không coi là thanh điều hướng đã Việt hoá. */
    @Test
    fun rowWithForeignPhraseIsStillTranslated() {
        val items = listOf(
            item("Trang chủ", 40, 100, true),
            item("Search", 300, 100, false),
            item("Tin nhắn", 560, 100, true),
            item("latest news", 800, 100, false),
        )
        assertTrue(UiLabels.keep(items).isEmpty())
    }

    /** Từ thường viết thường, cụm nhiều từ, đoạn nhiều dòng, nhãn khác hàng: không thuộc luật này. */
    @Test
    fun onlySingleCapitalizedWordsOnTheSameRow() {
        val row = listOf(item("Trang chủ", 40, 100, true), item("Tin nhắn", 560, 100, true))
        assertTrue(UiLabels.keep(row + item("search", 300, 100, false)).isEmpty())
        assertTrue(UiLabels.keep(row + item("Search more", 300, 100, false)).isEmpty())
        assertTrue(UiLabels.keep(row + item("Search", 300, 100, false, lines = 2)).isEmpty())
        assertTrue("khác hàng", UiLabels.keep(row + item("Search", 300, 400, false)).isEmpty())
        assertTrue("cỡ chữ khác hẳn", UiLabels.keep(row + item("Search", 300, 80, false, h = 90)).isEmpty())
    }

    /** Tên quen thuộc đứng một mình (tiêu đề trang Shorts) được giữ dù không nằm trong hàng nhãn. */
    @Test
    fun knownNameAloneIsKept() {
        val items = listOf(item("Shorts", 40, 100, false), item("Xin chào các bạn", 40, 600, true))
        assertEquals(setOf(0), UiLabels.keep(items))
    }
}
