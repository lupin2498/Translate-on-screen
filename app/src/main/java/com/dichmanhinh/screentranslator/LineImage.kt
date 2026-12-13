package com.dichmanhinh.screentranslator

import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Chuẩn hoá ảnh của MỘT dòng chữ trước khi nhận dạng: phân cụm màu để tìm màu nền và màu chữ, rồi
 * đổi thành ảnh xám "chữ đen trên nền trắng".
 *
 * Tesseract đọc rất kém chữ có viền hoặc chữ sáng trên nền màu (tiêu đề video: chữ trắng viền đen
 * trên nền đỏ) vì nó tự nhị phân hoá theo độ sáng: viền và nền lẫn vào nét chữ. Ở đây mỗi điểm ảnh
 * được tính theo khoảng cách màu tới màu chữ, nên viền, biểu tượng giao diện đè lên dòng (màu khác
 * màu chữ) và nền đều thành trắng.
 *
 * Mã thuần Kotlin (không phụ thuộc Android) để kiểm thử được trên JVM.
 */
object LineImage {
    /** Ba cụm màu của ảnh: [centers] (r, g, b), số điểm ảnh, cụm nền và các cụm còn lại (lớn trước). */
    class Colors(val centers: Array<FloatArray>, val counts: IntArray, val bg: Int, val others: List<Int>)

    private const val K = 3

    /** Phân cụm màu (k-means, k = 3). Trả null nếu ảnh quá nhỏ hoặc chỉ có một màu. */
    fun analyze(px: IntArray, w: Int, h: Int): Colors? {
        if (w < 4 || h < 4 || px.size < w * h) return null
        val n = w * h
        val step = max(1, n / 20_000)
        // Khởi tạo: điểm tối nhất, sáng nhất và sặc sỡ nhất
        var dark = 0; var bright = 0; var vivid = 0
        var dMin = Int.MAX_VALUE; var bMax = -1; var sMax = -1
        var i = 0
        while (i < n) {
            val c = px[i]
            val r = (c shr 16) and 0xFF; val g = (c shr 8) and 0xFF; val b = c and 0xFF
            val sum = r + g + b
            val sat = max(r, max(g, b)) - min(r, min(g, b))
            if (sum < dMin) { dMin = sum; dark = i }
            if (sum > bMax) { bMax = sum; bright = i }
            if (sat > sMax) { sMax = sat; vivid = i }
            i += step
        }
        val centers = Array(K) { FloatArray(3) }
        for ((k, idx) in intArrayOf(dark, bright, vivid).withIndex()) {
            val c = px[idx]
            centers[k][0] = ((c shr 16) and 0xFF).toFloat()
            centers[k][1] = ((c shr 8) and 0xFF).toFloat()
            centers[k][2] = (c and 0xFF).toFloat()
        }
        val sums = Array(K) { FloatArray(3) }
        val cnt = IntArray(K)
        repeat(8) {
            for (k in 0 until K) { sums[k].fill(0f); cnt[k] = 0 }
            i = 0
            while (i < n) {
                val c = px[i]
                val r = ((c shr 16) and 0xFF).toFloat(); val g = ((c shr 8) and 0xFF).toFloat(); val b = (c and 0xFF).toFloat()
                val k = nearest(centers, r, g, b)
                sums[k][0] += r; sums[k][1] += g; sums[k][2] += b; cnt[k]++
                i += step
            }
            for (k in 0 until K) if (cnt[k] > 0) {
                centers[k][0] = sums[k][0] / cnt[k]; centers[k][1] = sums[k][1] / cnt[k]; centers[k][2] = sums[k][2] / cnt[k]
            }
        }
        // Đếm trên toàn ảnh + trên viền ảnh (nền là cụm chiếm viền nhiều nhất)
        val counts = IntArray(K)
        val border = IntArray(K)
        for (y in 0 until h) {
            val edgeRow = y == 0 || y == h - 1
            for (x in 0 until w) {
                val c = px[y * w + x]
                val k = nearest(
                    centers, ((c shr 16) and 0xFF).toFloat(), ((c shr 8) and 0xFF).toFloat(), (c and 0xFF).toFloat()
                )
                counts[k]++
                if (edgeRow || x == 0 || x == w - 1) border[k]++
            }
        }
        var bg = 0
        for (k in 1 until K) {
            if (border[k] > border[bg] || (border[k] == border[bg] && counts[k] > counts[bg])) bg = k
        }
        val others = (0 until K).filter { it != bg && counts[it] > 0 && dist(centers[it], centers[bg]) > 24f }
            .sortedByDescending { counts[it] }
        if (others.isEmpty()) return null
        return Colors(centers, counts, bg, others)
    }

    /** Số cách chọn màu chữ có thể thử ([textGray] với variant 0 until variants). */
    fun variants(colors: Colors): Int = colors.others.size

    /**
     * Ảnh xám (0 = màu chữ, 255 = nền) với màu chữ là cụm màu thứ [variant] (0 = cụm lớn nhất không
     * phải nền, 1 = cụm còn lại – dùng cho chữ có viền, khi phần viền nhiều điểm ảnh hơn phần ruột).
     */
    fun textGray(px: IntArray, w: Int, h: Int, colors: Colors, variant: Int): ByteArray? {
        if (variant !in colors.others.indices) return null
        val t = colors.centers[colors.others[variant]]
        val b = colors.centers[colors.bg]
        // Cụm thứ ba: nếu là màu trung gian giữa chữ và nền (khử răng cưa) thì bỏ qua; nếu là màu
        // riêng (viền chữ, biểu tượng) thì coi như nền.
        var third: FloatArray? = null
        for (k in colors.others) {
            if (k == colors.others[variant]) continue
            val c = colors.centers[k]
            val detour = (dist(c, t) + dist(c, b)) / max(dist(t, b), 1f) - 1f
            if (detour > 0.25f) third = c
        }
        val out = ByteArray(w * h)
        for (i in 0 until w * h) {
            val c = px[i]
            val r = ((c shr 16) and 0xFF).toFloat(); val g = ((c shr 8) and 0xFF).toFloat(); val bl = (c and 0xFF).toFloat()
            val dt = dist(t, r, g, bl)
            var dOther = dist(b, r, g, bl)
            if (third != null) dOther = min(dOther, dist(third, r, g, bl))
            val v = dt / max(dt + dOther, 0.001f)
            out[i] = (255f * ((v - inkBelow) / (paperAbove - inkBelow)).coerceIn(0f, 1f)).toInt().toByte()
        }
        clearEdgeBars(out, w, h)
        dropFaintSpecks(out, w, h)
        return out
    }

    /**
     * Đường cong tương phản: điểm ảnh có tỉ lệ khoảng cách màu ≤ [inkBelow] là mực (đen), ≥ [paperAbove]
     * là giấy (trắng). Ngưỡng lệch về phía màu chữ để bóng đổ/viền mờ của biểu tượng không thành nét.
     */
    @JvmField var inkBelow = 0.2f
    @JvmField var paperAbove = 0.5f

    /**
     * Xoá vạch đặc chạy suốt mép ảnh (mép khung chữ, đường viền nền lọt vào vùng cắt): Tesseract đọc
     * chúng thành "|", "I" hoặc làm hỏng chữ bên cạnh. Nét chữ không bao giờ cao/dài trọn vùng cắt vì
     * vùng cắt đã nới thêm lề.
     */
    fun clearEdgeBars(gray: ByteArray, w: Int, h: Int) {
        fun colInk(x: Int): Int { var n = 0; for (y in 0 until h) if ((gray[y * w + x].toInt() and 0xFF) < 128) n++; return n }
        fun rowInk(y: Int): Int { var n = 0; for (x in 0 until w) if ((gray[y * w + x].toInt() and 0xFF) < 128) n++; return n }
        val maxCols = max(1, w / 8)
        val maxRows = max(1, h / 4)
        var x = 0
        while (x < maxCols && colInk(x) >= 0.95f * h) { for (y in 0 until h) gray[y * w + x] = -1; x++ }
        x = w - 1
        while (x >= w - maxCols && colInk(x) >= 0.95f * h) { for (y in 0 until h) gray[y * w + x] = -1; x-- }
        var y = 0
        while (y < maxRows && rowInk(y) >= 0.95f * w) { for (i in 0 until w) gray[y * w + i] = -1; y++ }
        y = h - 1
        while (y >= h - maxRows && rowInk(y) >= 0.95f * w) { for (i in 0 until w) gray[y * w + i] = -1; y-- }
    }

    /** Mực đậm (lõi nét chữ) của ảnh xám đã chuẩn hoá. */
    private const val SOLID_INK = 64

    /**
     * Xoá các mảng xám nhạt không dính vào lõi mực đậm nào: bóng đổ, viền mờ của biểu tượng hay con số
     * khác màu đè lên dòng chữ (số bình luận "5" màu trắng có bóng đen ngay sau chữ "путь" bị đọc
     * thành "путь:"). Nét chữ thật luôn có lõi đậm nên phần răng cưa quanh nó được giữ nguyên.
     */
    fun dropFaintSpecks(gray: ByteArray, w: Int, h: Int) {
        val n = w * h
        val keep = BooleanArray(n)
        val stack = IntArray(n)
        var sp = 0
        for (i in 0 until n) {
            if ((gray[i].toInt() and 0xFF) <= SOLID_INK) { keep[i] = true; stack[sp++] = i }
        }
        while (sp > 0) {
            val i = stack[--sp]
            val x = i % w
            val y = i / w
            for (dy in -1..1) {
                val ny = y + dy
                if (ny < 0 || ny >= h) continue
                for (dx in -1..1) {
                    val nx = x + dx
                    if (nx < 0 || nx >= w) continue
                    val j = ny * w + nx
                    if (!keep[j] && (gray[j].toInt() and 0xFF) < 255) { keep[j] = true; stack[sp++] = j }
                }
            }
        }
        for (i in 0 until n) if (!keep[i]) gray[i] = -1
    }

    /**
     * Khung bao phần chữ chính của ảnh xám đã chuẩn hoá: một dải ngang liền mực rồi phạm vi cột có mực
     * trong dải đó. Mẩu chữ của dòng trên/dưới lọt vào vùng cắt (phiên âm pinyin phía trên chữ Hán, gạch
     * chân, đường kẻ bảng) nằm ở dải khác nên bị loại.
     *
     * Hàng "trống" là hàng có rất ít mực so với các hàng đậm của ảnh (≤ [VALLEY] lần mức mực của nhóm
     * hàng đậm nhất): nét thấp của phiên âm ("y", "g") hay chạm tới đỉnh chữ Hán nên giữa hai dòng
     * không có hàng nào trắng hẳn, chỉ có một "thung lũng" vài điểm mực.
     *
     * Chọn dải chứa hàng [centerY] (hoặc gần nó nhất); [centerY] < 0 thì chọn dải nhiều mực nhất. Dải
     * còn thấp hơn [minHeight] (chữ có nét rời như "二") thì gộp thêm dải kề gần nhất.
     * Trả về [left, top, right, bottom] (right/bottom không tính), null nếu ảnh không có mực.
     */
    fun inkBox(gray: ByteArray, w: Int, h: Int, minHeight: Int, centerY: Int = -1): IntArray? {
        val rows = IntArray(h)
        for (y in 0 until h) {
            var n = 0
            for (x in 0 until w) if ((gray[y * w + x].toInt() and 0xFF) < 128) n++
            rows[y] = n
        }
        val nonZero = rows.filter { it > 0 }.sorted()
        if (nonZero.isEmpty()) return null
        val level = nonZero[(0.9f * (nonZero.size - 1)).toInt()]
        val empty = (VALLEY * level).toInt()
        // Các dải hàng liên tiếp có mực: [top, bottom) và tổng mực
        val bands = ArrayList<IntArray>()
        var y = 0
        while (y < h) {
            if (rows[y] <= empty) { y++; continue }
            val top = y
            var ink = 0
            while (y < h && rows[y] > empty) { ink += rows[y]; y++ }
            bands.add(intArrayOf(top, y, ink))
        }
        if (bands.isEmpty()) return null
        var lo = if (centerY < 0) bands.indices.maxByOrNull { bands[it][2] }!!
        else bands.indices.minByOrNull { i ->
            val b = bands[i]
            if (centerY < b[0]) b[0] - centerY else if (centerY >= b[1]) centerY - b[1] + 1 else 0
        }!!
        var hi = lo
        while (bands[hi][1] - bands[lo][0] < minHeight && (lo > 0 || hi < bands.size - 1)) {
            val gapUp = if (lo > 0) bands[lo][0] - bands[lo - 1][1] else Int.MAX_VALUE
            val gapDown = if (hi < bands.size - 1) bands[hi + 1][0] - bands[hi][1] else Int.MAX_VALUE
            if (gapUp <= gapDown) lo-- else hi++
        }
        val top = bands[lo][0]
        val bottom = bands[hi][1]
        var left = w
        var right = -1
        for (yy in top until bottom) for (x in 0 until w) {
            if ((gray[yy * w + x].toInt() and 0xFF) < 128) {
                if (x < left) left = x
                if (x > right) right = x
            }
        }
        if (right < left) return null
        return intArrayOf(left, top, right + 1, bottom)
    }

    /** Hàng có lượng mực ≤ tỉ lệ này so với nhóm hàng đậm nhất thì coi là khe giữa hai dòng chữ. */
    private const val VALLEY = 0.12f

    /** Ảnh xám theo độ sáng, tự đảo để nền (màu chiếm viền ảnh) là trắng. */
    fun lumaGray(px: IntArray, w: Int, h: Int): ByteArray {
        val out = ByteArray(w * h)
        var borderSum = 0L
        var borderN = 0
        var lo = 255
        var hi = 0
        val lum = IntArray(w * h)
        for (y in 0 until h) for (x in 0 until w) {
            val c = px[y * w + x]
            val l = (((c shr 16) and 0xFF) * 299 + ((c shr 8) and 0xFF) * 587 + (c and 0xFF) * 114) / 1000
            lum[y * w + x] = l
            if (l < lo) lo = l
            if (l > hi) hi = l
            if (y == 0 || y == h - 1 || x == 0 || x == w - 1) { borderSum += l; borderN++ }
        }
        val range = max(1, hi - lo)
        val invert = borderN > 0 && borderSum / borderN < (lo + hi) / 2
        for (i in lum.indices) {
            val v = (lum[i] - lo) * 255 / range
            out[i] = (if (invert) 255 - v else v).toByte()
        }
        return out
    }

    /** Phóng/thu ảnh xám bằng nội suy song tuyến tính. */
    fun scale(gray: ByteArray, w: Int, h: Int, nw: Int, nh: Int): ByteArray {
        val out = ByteArray(nw * nh)
        val fx = w.toFloat() / nw
        val fy = h.toFloat() / nh
        for (y in 0 until nh) {
            val sy = ((y + 0.5f) * fy - 0.5f).coerceIn(0f, (h - 1).toFloat())
            val y0 = sy.toInt()
            val y1 = min(h - 1, y0 + 1)
            val wy = sy - y0
            for (x in 0 until nw) {
                val sx = ((x + 0.5f) * fx - 0.5f).coerceIn(0f, (w - 1).toFloat())
                val x0 = sx.toInt()
                val x1 = min(w - 1, x0 + 1)
                val wx = sx - x0
                val a = (gray[y0 * w + x0].toInt() and 0xFF) * (1 - wx) + (gray[y0 * w + x1].toInt() and 0xFF) * wx
                val b = (gray[y1 * w + x0].toInt() and 0xFF) * (1 - wx) + (gray[y1 * w + x1].toInt() and 0xFF) * wx
                out[y * nw + x] = (a * (1 - wy) + b * wy).toInt().toByte()
            }
        }
        return out
    }

    /** Thêm lề trắng [pad] điểm ảnh quanh ảnh xám, trả về điểm ảnh ARGB (để tạo Bitmap). */
    fun toArgbPadded(gray: ByteArray, w: Int, h: Int, pad: Int): IntArray {
        val ow = w + 2 * pad
        val oh = h + 2 * pad
        val out = IntArray(ow * oh) { -1 } // 0xFFFFFFFF
        for (y in 0 until h) {
            val o = (y + pad) * ow + pad
            for (x in 0 until w) {
                val v = gray[y * w + x].toInt() and 0xFF
                out[o + x] = (0xFF shl 24) or (v shl 16) or (v shl 8) or v
            }
        }
        return out
    }

    private fun nearest(c: Array<FloatArray>, r: Float, g: Float, b: Float): Int {
        var best = 0
        var bd = Float.MAX_VALUE
        for (k in c.indices) {
            val dr = c[k][0] - r; val dg = c[k][1] - g; val db = c[k][2] - b
            val d = dr * dr + dg * dg + db * db
            if (d < bd) { bd = d; best = k }
        }
        return best
    }

    private fun dist(a: FloatArray, b: FloatArray) = dist(a, b[0], b[1], b[2])

    private fun dist(a: FloatArray, r: Float, g: Float, b: Float): Float {
        val dr = a[0] - r; val dg = a[1] - g; val db = a[2] - b
        return sqrt(dr * dr + dg * dg + db * db)
    }
}
