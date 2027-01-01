/* Phần tính toán thuần của bộ nhận chữ PP-OCR: đổi cỡ ảnh, tìm khung chữ, giải mã chữ.
 * Không dùng DOM hay thư viện ngoài, chạy được trong Worker lẫn Node (kiểm thử). */
(function (root, make) {
  const api = make();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else (root.DMS = root.DMS || {}).ocrCore = api;
})(typeof self === 'undefined' ? globalThis : self, function () {
  'use strict';

  // Thông số trong inference.yml của PP-OCRv6 (bộ tìm khung chữ)
  const DET = { limit: 1280, thresh: 0.2, boxThresh: 0.45, unclip: 1.4, minSide: 3, mean: [0.485, 0.456, 0.406], std: [0.229, 0.224, 0.225] };
  const REC = { height: 48, minWidth: 16, maxWidth: 2400, mean: [0.5, 0.5, 0.5], std: [0.5, 0.5, 0.5] };

  /** Kích thước ảnh vào của bộ tìm khung: cạnh dài ≤ limit, mỗi cạnh chia hết cho 32. */
  function detSize(w, h, limit = DET.limit) {
    const k = Math.min(1, limit / Math.max(w, h));
    const snap = (v) => Math.max(32, Math.round((v * k) / 32) * 32);
    return { width: snap(w), height: snap(h) };
  }

  /** Trọng số nội suy tam giác (thu nhỏ thì lấy trung bình vùng, nét mảnh không bị mất). */
  function weights(src, dst) {
    const scale = src / dst;
    const support = Math.max(1, scale);
    const start = new Int32Array(dst);
    const count = new Int32Array(dst);
    const taps = Math.ceil(support) * 2 + 1;
    const w = new Float32Array(dst * taps);
    for (let i = 0; i < dst; i++) {
      const center = (i + 0.5) * scale;
      const lo = Math.max(0, Math.floor(center - support + 0.5));
      const hi = Math.min(src, Math.floor(center + support + 0.5));
      let sum = 0;
      let n = 0;
      for (let x = lo; x < hi && n < taps; x++, n++) {
        const v = Math.max(0, 1 - Math.abs(x + 0.5 - center) / support);
        w[i * taps + n] = v;
        sum += v;
      }
      if (!sum) { w[i * taps] = 1; sum = 1; n = Math.max(1, n); }
      for (let k = 0; k < n; k++) w[i * taps + k] /= sum;
      start[i] = Math.min(lo, src - 1);
      count[i] = n;
    }
    return { start, count, w, taps };
  }

  /**
   * Cắt vùng (x0, y0, cw, ch) của ảnh RGBA, đổi cỡ thành W×H, trả về tensor BGR dạng kênh-trước
   * đã chuẩn hoá (mô hình được huấn luyện với thứ tự BGR).
   */
  function toTensor(rgba, imgW, x0, y0, cw, ch, W, H, mean, std) {
    const wx = weights(cw, W);
    const wy = weights(ch, H);
    const rows = new Float32Array(ch * W * 3);
    for (let y = 0; y < ch; y++) {
      const base = ((y0 + y) * imgW + x0) * 4;
      let o = y * W * 3;
      for (let x = 0; x < W; x++) {
        let r = 0, g = 0, b = 0;
        const t = x * wx.taps;
        for (let k = 0, p = base + wx.start[x] * 4; k < wx.count[x]; k++, p += 4) {
          const v = wx.w[t + k];
          r += rgba[p] * v; g += rgba[p + 1] * v; b += rgba[p + 2] * v;
        }
        rows[o++] = r; rows[o++] = g; rows[o++] = b;
      }
    }
    const plane = W * H;
    const out = new Float32Array(plane * 3);
    // Kênh 0 = B dùng mean/std thứ nhất, đúng như khi huấn luyện (ảnh BGR, thông số theo vị trí kênh)
    const k0 = 1 / (255 * std[0]), k1 = 1 / (255 * std[1]), k2 = 1 / (255 * std[2]);
    const m0 = mean[0] / std[0], m1 = mean[1] / std[1], m2 = mean[2] / std[2];
    const acc = new Float32Array(W * 3);
    for (let y = 0; y < H; y++) {
      acc.fill(0);
      const t = y * wy.taps;
      for (let k = 0; k < wy.count[y]; k++) {
        const v = wy.w[t + k];
        let p = (wy.start[y] + k) * W * 3;
        for (let i = 0; i < acc.length; i++) acc[i] += rows[p++] * v;
      }
      for (let x = 0, i = 0, o = y * W; x < W; x++, o++, i += 3) {
        out[o] = acc[i + 2] * k0 - m0;
        out[plane + o] = acc[i + 1] * k1 - m1;
        out[2 * plane + o] = acc[i] * k2 - m2;
      }
    }
    return out;
  }

  /** Xoay vùng cắt 90° ngược chiều kim đồng hồ (dòng chữ dọc). */
  function rotateCrop(rgba, imgW, x0, y0, cw, ch) {
    const out = new Uint8ClampedArray(cw * ch * 4);
    for (let y = 0; y < cw; y++) {
      for (let x = 0; x < ch; x++) {
        const p = ((y0 + x) * imgW + x0 + (cw - 1 - y)) * 4;
        const o = (y * ch + x) * 4;
        out[o] = rgba[p]; out[o + 1] = rgba[p + 1]; out[o + 2] = rgba[p + 2]; out[o + 3] = 255;
      }
    }
    return { data: out, width: ch, height: cw };
  }

  /**
   * Từ bản đồ xác suất (W×H) ra các khung chữ thẳng trục, đổi về toạ độ ảnh gốc.
   * Ảnh chụp màn hình không bị nghiêng nên không cần khung xoay.
   */
  function boxesFromMap(prob, W, H, imgW, imgH, opt = DET) {
    const seen = new Uint8Array(W * H);
    const stack = new Int32Array(W * H);
    const sx = imgW / W;
    const sy = imgH / H;
    const out = [];
    for (let s = 0; s < prob.length; s++) {
      if (seen[s] || prob[s] <= opt.thresh) continue;
      let top = 0;
      stack[top++] = s;
      seen[s] = 1;
      let minX = W, maxX = -1, minY = H, maxY = -1, sum = 0, n = 0;
      while (top) {
        const p = stack[--top];
        const x = p % W;
        const y = (p / W) | 0;
        sum += prob[p]; n++;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
        for (let ny = y > 0 ? y - 1 : 0; ny <= y + 1 && ny < H; ny++) {
          for (let nx = x > 0 ? x - 1 : 0; nx <= x + 1 && nx < W; nx++) {
            const q = ny * W + nx;
            if (!seen[q] && prob[q] > opt.thresh) { seen[q] = 1; stack[top++] = q; }
          }
        }
      }
      const bw = maxX - minX + 1;
      const bh = maxY - minY + 1;
      const score = sum / n;
      if (bw < opt.minSide || bh < opt.minSide || score < opt.boxThresh) continue;
      // Mô hình chỉ tô phần lõi của dòng chữ: nới khung ra để ôm trọn nét chữ
      const d = (bw * bh * opt.unclip) / (2 * (bw + bh));
      const x0 = Math.max(0, minX - d) * sx;
      const y0 = Math.max(0, minY - d) * sy;
      const x1 = Math.min(W, maxX + 1 + d) * sx;
      const y1 = Math.min(H, maxY + 1 + d) * sy;
      out.push({ left: Math.floor(x0), top: Math.floor(y0), right: Math.min(imgW, Math.ceil(x1)), bottom: Math.min(imgH, Math.ceil(y1)), score });
    }
    return out.sort((a, b) => a.top - b.top || a.left - b.left);
  }

  /** Bề rộng ảnh vào của bộ đọc chữ khi đưa dòng về chiều cao 48. */
  function recWidth(cw, ch) {
    return Math.min(REC.maxWidth, Math.max(REC.minWidth, Math.ceil((REC.height * cw) / ch)));
  }

  /**
   * Giải mã CTC: mỗi bước lấy ký tự xác suất cao nhất, bỏ ô trống và ký tự lặp.
   * @returns {{text: string, score: number, pos: number[]}} pos = vị trí ngang 0…1 của từng ký tự.
   */
  function decode(data, steps, classes, chars) {
    const text = [];
    const pos = [];
    let sum = 0;
    let prev = 0;
    for (let t = 0; t < steps; t++) {
      const from = t * classes;
      let best = 0;
      let bestP = data[from];
      for (let c = 1; c < classes; c++) {
        const p = data[from + c];
        if (p > bestP) { bestP = p; best = c; }
      }
      if (best && best !== prev) {
        text.push(chars[best]);
        pos.push((t + 0.5) / steps);
        sum += bestP;
      } else if (best && text.length) {
        // Ký tự kéo dài nhiều bước: lấy điểm giữa
        pos[pos.length - 1] += 0.25 / steps;
      }
      prev = best;
    }
    return { text, score: text.length ? sum / text.length : 0, pos };
  }

  /** Bảng ký tự của mô hình: 0 = ô trống, cuối = dấu cách. */
  function charTable(txt) {
    const list = txt.replace(/\r/g, '').split('\n');
    if (list[list.length - 1] === '') list.pop();
    return ['', ...list, ' '];
  }

  return { DET, REC, detSize, weights, toTensor, rotateCrop, boxesFromMap, recWidth, decode, charTable };
});
