package com.dichmanhinh.screentranslator

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Nhãn giao diện là tên riêng / tên tính năng ("Shorts", "Reels"...) không nên dịch.
 *
 * Google dịch một từ đứng riêng theo nghĩa đen: nút "Shorts" của YouTube thành "quần short",
 * "Reels" thành "cuộn phim". Hai dấu hiệu nhận ra loại nhãn này:
 * 1. Tên tính năng/ứng dụng quen thuộc đứng một mình cả khối ([isKnownName]).
 * 2. Một từ viết hoa đứng riêng trong một hàng nhãn mà các nhãn khác đã ở ngôn ngữ đích (thanh điều
 *    hướng của ứng dụng đã Việt hoá: "Trang chủ | Shorts | Kênh đăng ký | Bạn"): ứng dụng đã dịch
 *    mọi nhãn, nhãn còn để nguyên là tên riêng.
 */
object UiLabels {
    /** Một khối chữ trên màn hình. [isTarget] = đã ở ngôn ngữ đích. */
    class Item(
        val text: String, val left: Int, val top: Int, val right: Int, val bottom: Int,
        val lines: Int, val isTarget: Boolean,
    ) {
        val height get() = bottom - top
        val centerY get() = (top + bottom) / 2
    }

    /**
     * Tên tính năng/ứng dụng mà nghĩa đen sai hẳn (viết thường để so sánh). Chỉ gồm tên không thể
     * nhầm với từ thường: "Keep", "Files", "Drive"... vẫn cần dịch khi ứng dụng là tiếng nước ngoài.
     */
    private val NAMES = setOf(
        "shorts", "reels", "messenger", "youtube", "facebook", "instagram", "tiktok", "zalo",
        "telegram", "whatsapp", "gmail", "google",
    )

    private val SINGLE_NAME = Regex("^[A-Z][A-Za-z0-9+.'’-]{2,13}$")

    /** Khối chỉ gồm đúng một tên tính năng/ứng dụng quen thuộc, viết hoa chữ đầu ("Shorts", "REELS"). */
    fun isKnownName(text: String): Boolean {
        val t = text.trim()
        return t.isNotEmpty() && t[0].isUpperCase() && t.lowercase() in NAMES
    }

    /** Một từ La-tinh viết hoa chữ đầu, 3–14 ký tự: dạng của tên riêng trên nhãn. */
    private fun looksLikeName(text: String): Boolean = SINGLE_NAME.matches(text.trim())

    private fun words(text: String) = text.trim().split(Regex("\\s+")).count { it.isNotEmpty() }

    private fun sameRow(a: Item, b: Item): Boolean {
        val big = max(a.height, b.height)
        val small = min(a.height, b.height)
        if (small <= 0 || big > 1.7f * small) return false
        return abs(a.centerY - b.centerY) <= 0.5f * big
    }

    /** Chỉ số các khối là nhãn tên riêng nên giữ nguyên, không gửi đi dịch. */
    fun keep(items: List<Item>): Set<Int> {
        val out = HashSet<Int>()
        for ((i, it) in items.withIndex()) {
            if (it.isTarget || it.lines != 1) continue
            if (isKnownName(it.text)) {
                out.add(i); continue
            }
            if (!looksLikeName(it.text)) continue
            val row = items.indices.filter { j -> j != i && items[j].lines == 1 && sameRow(it, items[j]) }
            // Hàng nhãn ngắn, đã Việt hoá: ≥ 2 nhãn ở ngôn ngữ đích, không có câu chữ nước ngoài nào khác
            val target = row.count { j -> items[j].isTarget && words(items[j].text) <= 3 }
            val foreign = row.count { j -> !items[j].isTarget && !looksLikeName(items[j].text) && !isNumber(items[j].text) }
            if (target >= 2 && foreign == 0) out.add(i)
        }
        return out
    }

    private fun isNumber(text: String) = text.none { it.isLetter() }
}
