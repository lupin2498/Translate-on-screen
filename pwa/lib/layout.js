/* Từ các dòng chữ đọc được tới các khối để dịch, và chỗ đặt bản dịch trên ảnh.
 * Quy tắc theo bản iOS/Android (ParagraphBuilder, RegionStyle, OverlayLayout), chỉnh ngưỡng cho khung của PP-OCR:
 * khung này cao hơn nét chữ khoảng 1/3 nên khoảng cách giữa hai dòng nhỏ hơn. */
(function (root, make) {
  const node = typeof module === 'object' && module.exports;
  const api = make(node ? require('./text.js') : root.DMS.text);
  if (node) module.exports = api;
  else root.DMS.layout = api;
})(typeof self === 'undefined' ? globalThis : self, function (T) {
  'use strict';

  const LEADING = '"\'“‘«([¿¡ ';
  const TRAILING = '"\'”’»)]—–- ';
  const TERMINAL = '.!?…:;。！？';
  const BULLETS = '•·▪●◦■□►▶✓✔☐☑';
  const height = (b) => b.bottom - b.top;
  const width = (b) => b.right - b.left;
  const midY = (b) => (b.top + b.bottom) / 2;
  const union = (a, b) => ({ left: Math.min(a.left, b.left), top: Math.min(a.top, b.top), right: Math.max(a.right, b.right), bottom: Math.max(a.bottom, b.bottom) });
  const byRow = (a, b) => a.top - b.top || a.left - b.left;
  const hanLike = (c) => T.isHan(c) || T.isKana(c);

  // ---- Màu nền ----------------------------------------------------------------------------------
  /** Lấy mẫu thưa các điểm ảnh trong một vùng. */
  function samples(img, x0, y0, x1, y1, across, down) {
    const out = [];
    x0 = Math.max(0, x0); y0 = Math.max(0, y0); x1 = Math.min(img.width, x1); y1 = Math.min(img.height, y1);
    if (x1 <= x0 || y1 <= y0) return out;
    const sx = Math.max(1, Math.floor((x1 - x0) / Math.max(1, across)));
    const sy = Math.max(1, Math.floor((y1 - y0) / Math.max(1, down)));
    for (let y = y0, r = 0; y < y1; y += sy, r++) {
      // Lệch điểm bắt đầu theo từng hàng để không trùng nhịp với hoạ tiết lặp lại
      for (let x = x0 + ((r * 7) % sx); x < x1; x += sx) {
        const o = (y * img.width + x) * 4;
        out.push((img.data[o] << 16) | (img.data[o + 1] << 8) | img.data[o + 2]);
      }
    }
    return out;
  }

  const rgb = (c) => [(c >> 16) & 255, (c >> 8) & 255, c & 255];
  const far = (a, b) => Math.max(Math.abs(a[0] - b[0]), Math.abs(a[1] - b[1]), Math.abs(a[2] - b[2]));

  /** Màu chiếm nhiều nhất và tỉ lệ của nó: gom theo ô màu thô rồi tinh chỉnh quanh tâm. */
  function dominant(list, tolerance = 28) {
    if (!list.length) return null;
    const bins = new Map();
    for (const c of list) {
      const k = ((c >> 20) & 15) << 8 | ((c >> 12) & 15) << 4 | ((c >> 4) & 15);
      const b = bins.get(k) || [0, 0, 0, 0];
      const v = rgb(c);
      b[0]++; b[1] += v[0]; b[2] += v[1]; b[3] += v[2];
      bins.set(k, b);
    }
    let best = null;
    for (const b of bins.values()) if (!best || b[0] > best[0]) best = b;
    let color = [best[1] / best[0], best[2] / best[0], best[3] / best[0]];
    let n = best[0];
    for (let pass = 0; pass < 2; pass++) {
      const near = list.map(rgb).filter((v) => far(v, color) <= tolerance);
      if (!near.length) break;
      n = near.length;
      // Trung vị chứ không phải trung bình: nền trắng của ảnh JPEG vẫn ra đúng 255, không thành xám nhạt
      color = [0, 1, 2].map((i) => near.map((v) => v[i]).sort((a, b) => a - b)[n >> 1]);
    }
    return { color: color.map(Math.round), share: n / list.length };
  }

  /**
   * Màu nền của một vùng chữ: màu chiếm đa số trong khung; chữ rất đậm hoặc có viền thì lấy dải hẹp quanh khung.
   * flat = nền một màu rõ ràng (không phải ảnh chụp).
   */
  function regionStyle(img, box, lineHeight) {
    const x0 = Math.floor(box.left), y0 = Math.floor(box.top), x1 = Math.ceil(box.right), y1 = Math.ceil(box.bottom);
    const inner = dominant(samples(img, x0, y0, x1, y1, 96, 40));
    const m = Math.round(Math.min(16, Math.max(3, 0.14 * (lineHeight || y1 - y0))));
    const ring = dominant([
      ...samples(img, x0 - 1 - m, y0 - 1 - m, x1 + 1 + m, y0 - 1, 96, m), ...samples(img, x0 - 1 - m, y1 + 1, x1 + 1 + m, y1 + 1 + m, 96, m),
      ...samples(img, x0 - 1 - m, y0, x0 - 1, y1, m, 40), ...samples(img, x1 + 1, y0, x1 + 1 + m, y1, m, 40)]);
    if (inner && inner.share >= 0.5) return { color: inner.color, flat: true };
    // Chữ đậm, sát nhau che gần nửa khung: bỏ màu chữ ra rồi mới tính tỉ lệ nền
    if (inner && inner.share >= 0.33) {
      const rest = samples(img, x0, y0, x1, y1, 96, 40).filter((c) => far(rgb(c), inner.color) > 28);
      const ink = dominant(rest, 60);
      if (ink && inner.share / Math.max(0.01, 1 - ink.share * (1 - inner.share)) >= 0.5) return { color: inner.color, flat: true };
    }
    if (ring && ring.share >= 0.5) return { color: ring.color, flat: true };
    const top = inner && (!ring || inner.share > ring.share) ? inner : ring;
    return top && { color: top.color, flat: false };
  }

  /** Màu chữ của một vùng: màu khác nền chiếm nhiều nhất trong khung. */
  function inkColor(img, box, background) {
    const ink = samples(img, Math.floor(box.left), Math.floor(box.top), Math.ceil(box.right), Math.ceil(box.bottom), 160, 40)
      .filter((c) => far(rgb(c), background) > 70);
    const top = dominant(ink, 40);
    // Chữ sáng viền đen trong video: chữ nhỏ thì viền chiếm nhiều điểm ảnh hơn ruột chữ
    if (top && luminance(top.color) < 0.25) {
      const bright = ink.filter((c) => luminance(rgb(c)) > Math.max(0.6, 2 * luminance(background)));
      const fill = dominant(bright, 40);
      if (fill && fill.share * bright.length >= 0.15 * ink.length) return fill.color;
    }
    return top && top.share >= 0.35 ? top.color : null;
  }

  // ---- Dòng -------------------------------------------------------------------------------------
  const middle = (list) => list.slice().sort((a, b) => a - b)[list.length >> 1];

  /**
   * Bộ đọc hay nuốt dấu cách ở chữ IN HOA và tiếng Hàn ("ОНАПОЗВОНИЛА"): thêm lại ở chỗ khoảng trống giữa hai chữ
   * rộng hẳn so với các chữ khác trong dòng. Chỉ xét được khi nền một màu.
   */
  function restoreSpaces(line, img) {
    const h = height(line);
    const w = width(line);
    const word = (c) => T.isHangul(c) || (T.isLetter(c) && !T.isCjk(c) && !/[\u0e00-\u0e7f\u0600-\u06ff\u0900-\u097f]/.test(c));
    const pairs = [];
    line.chars.forEach((c, i) => { if (word(c) && word(line.chars[i + 1])) pairs.push(i); });
    if (pairs.length < 3 || h > w) return line;
    const style = regionStyle(img, line);
    if (!style || !style.flat) return line;
    const y0 = Math.round(line.top + 0.12 * h);
    const y1 = Math.round(line.bottom - 0.12 * h);
    const gapsWith = (isInk) => {
      const blank = new Uint8Array(w);
      for (let x = 0; x < w; x++) {
        let ink = 0;
        for (let y = y0; y < y1 && ink < 2; y++) {
          const o = (y * img.width + line.left + x) * 4;
          if (isInk([img.data[o], img.data[o + 1], img.data[o + 2]])) ink++;
        }
        blank[x] = ink < 2 ? 1 : 0;
      }
      return pairs.map((i) => {
        let best = 0;
        let run = 0;
        for (let x = Math.round(line.pos[i] * w); x < line.pos[i + 1] * w; x++) { run = blank[x] ? run + 1 : 0; if (run > best) best = run; }
        return best;
      });
    };
    // Chữ có viền đậm: viền lấp kín khoảng trống giữa các từ, phải xét theo màu ruột chữ (trắng hoặc đen)
    let wide = new Set();
    for (const ink of [null, [255, 255, 255], [0, 0, 0]]) {
      if (ink && far(ink, style.color) < 120) continue;
      const gaps = gapsWith(ink ? (c) => far(c, ink) <= 90 : (c) => far(c, style.color) > 60);
      // Dòng ngắn: tới nửa số khoảng trống là dấu cách ("너 정말 나를") nên lấy mốc thấp hơn trung vị
      const usual = gaps.slice().sort((a, b) => a - b)[Math.floor(gaps.length * (gaps.length < 10 ? 0.34 : 0.5))];
      if (usual > 0.15 * h) continue;
      wide = new Set(pairs.filter((_, k) => gaps[k] >= Math.max(0.16 * h, 2.2 * usual + 2)));
      if (wide.size) break;
    }
    if (!wide.size) return line;
    const chars = [];
    const pos = [];
    line.chars.forEach((c, i) => {
      chars.push(c); pos.push(line.pos[i]);
      if (wide.has(i)) { chars.push(' '); pos.push((line.pos[i] + line.pos[i + 1]) / 2); }
    });
    return { ...line, chars, pos };
  }

  /**
   * Tách một dòng khi bộ tìm khung gộp nhiều ô của bảng: chỗ trống lớn, hoặc đổi từ chữ Hán sang chữ La-tinh
   * ở đúng vị trí một cột của bảng ("的 | Trân to"). Vị trí từng chữ lấy từ bộ đọc.
   */
  function splitLine(line, all) {
    const h = height(line);
    const w = width(line);
    const solid = [];
    line.chars.forEach((c, i) => { if (c.trim()) solid.push(i); });
    if (solid.length < 2 || h > 1.5 * w) return [line];
    const x = (i) => line.left + line.pos[i] * w;
    const pace = middle(solid.slice(1).map((j, k) => x(j) - x(solid[k])));
    const square = (c) => hanLike(c) || T.isHangul(c);
    const parts = [];
    let from = 0;
    for (let k = 1; k < solid.length; k++) {
      const i = solid[k - 1];
      const j = solid[k];
      const dist = x(j) - x(i);
      const a = line.chars[i];
      const b = line.chars[j];
      // Hàng thẻ "同城  关注  推荐": khoảng trống chưa tới 1,9 lần chiều cao nhưng hơn hẳn nhịp chữ trong dòng
      let cut = dist > 1.9 * h || (square(a) && square(b) && dist > 1.5 * h && dist > 1.7 * pace);
      if (!cut && dist > 0.78 * h && (hanLike(a) ? T.isLatin(b) : T.isLatin(a) && hanLike(b))) {
        const edge = x(j) - (hanLike(b) ? 0.38 : 0.25) * h;
        cut = dist > 1.1 * h || all.filter((o) => o !== line && Math.abs(o.left - edge) <= 0.5 * h).length >= 2;
      }
      if (cut) {
        parts.push([from, i + 1, x(i), x(j)]);
        from = j;
      }
    }
    if (!parts.length) return [line];
    parts.push([from, line.chars.length, null, null]);
    let left = line.left;
    return parts.map(([a, b, endX, nextX]) => {
      const last = line.chars[b - 1];
      const right = endX === null ? line.right : Math.min((endX + nextX) / 2, endX + (hanLike(last) ? 0.5 : 0.35) * h);
      const part = { ...line, left: Math.round(left), right: Math.round(right), chars: line.chars.slice(a, b) };
      part.pos = line.pos.slice(a, b).map((p) => (line.left + p * w - part.left) / Math.max(1, part.right - part.left));
      if (endX !== null) left = Math.max(right, nextX - (hanLike(line.chars[b]) ? 0.5 : 0.35) * h);
      return part;
    });
  }

  const SHORT_HAN = '一二三四口日曰工土士小';

  /**
   * Tách chỗ đổi cỡ chữ ngay cạnh một chữ số: "¥59.90" in to rồi tới "1万+人付款" in nhỏ. Bộ tìm khung gộp làm một,
   * bộ đọc nuốt khoảng trống, giá thành "59.901万". Chỉ đo chữ số và chữ Hán vì các chữ này cao đều nhau.
   */
  function splitSizes(line, img) {
    const h = height(line);
    const w = width(line);
    if (h > w || !line.chars.some(T.isDigit)) return [line];
    const style = regionStyle(img, line);
    if (!style || !style.flat) return [line];
    const x = (i) => line.left + line.pos[i] * w;
    const last = line.chars.length - 1;
    const glyphs = line.chars.map((c, i) => {
      if (!T.isDigit(c) && (!T.isHan(c) || SHORT_HAN.includes(c))) return null;
      const from = Math.round(Math.max(line.left, x(i) - 0.5 * h, i ? (x(i - 1) + x(i)) / 2 : 0));
      const to = Math.round(Math.min(line.right, x(i) + 0.5 * h, i < last ? (x(i) + x(i + 1)) / 2 : Infinity));
      let top = -1;
      let bottom = -1;
      for (let y = Math.max(0, Math.round(line.top)); y < Math.min(img.height, line.bottom); y++) {
        for (let k = from; k < to; k++) {
          const o = (y * img.width + k) * 4;
          if (far([img.data[o], img.data[o + 1], img.data[o + 2]], style.color) <= 60) continue;
          if (top < 0) top = y;
          bottom = y + 1;
          break;
        }
      }
      return top < 0 ? null : { top, bottom, size: (bottom - top) / (T.isDigit(c) ? 0.72 : 0.88) };
    });
    let cut = null;
    for (let b = 1; b <= last; b++) {
      if (!T.isDigit(line.chars[b - 1]) && !T.isDigit(line.chars[b])) continue;
      const before = glyphs.slice(0, b).filter(Boolean).slice(-4).map((g) => g.size);
      const after = glyphs.slice(b).filter(Boolean).slice(0, 4).map((g) => g.size);
      if (!before.length || !after.length || before.length + after.length < 3) continue;
      if ([before, after].some((l) => Math.max(...l) > 1.25 * Math.min(...l))) continue;
      const ratio = Math.max(middle(before) / middle(after), middle(after) / middle(before));
      if (ratio >= 1.3 && (!cut || ratio > cut.ratio)) cut = { b, ratio };
    }
    if (!cut) return [line];
    const reach = (i, list) => { const g = glyphs[i]; return (T.isHan(line.chars[i]) ? 0.52 : 0.32) * (g ? g.size : middle(list.map((e) => e.size))); };
    const end = x(cut.b - 1) + reach(cut.b - 1, glyphs.slice(0, cut.b).filter(Boolean));
    const start = x(cut.b) - reach(cut.b, glyphs.slice(cut.b).filter(Boolean));
    const half = (end + start) / 2;
    return [[0, cut.b, line.left, Math.min(end, Math.max(half, x(cut.b - 1)))], [cut.b, last + 1, Math.max(start, Math.min(half, x(cut.b))), line.right]].map(([a, b, left, right]) => {
      const ink = glyphs.slice(a, b).filter(Boolean);
      const pad = 0.17 * (Math.max(...ink.map((g) => g.bottom)) - Math.min(...ink.map((g) => g.top)));
      const part = { ...line, sized: true, left: Math.round(left), right: Math.round(right), chars: line.chars.slice(a, b) };
      part.top = Math.max(line.top, Math.round(Math.min(...ink.map((g) => g.top)) - pad));
      part.bottom = Math.min(line.bottom, Math.round(Math.max(...ink.map((g) => g.bottom)) + pad));
      part.pos = line.pos.slice(a, b).map((p) => (line.left + p * w - part.left) / Math.max(1, part.right - part.left));
      return part;
    });
  }

  /** Chữ giống phiên âm: toàn kana, hoặc toàn chữ thường La-tinh (pinyin). */
  function looksLikeRuby(text) {
    const letters = [...text].filter(T.isLetter);
    return letters.length > 0 && (letters.every(T.isKana) || letters.every((c) => T.isLatin(c) && !T.isUpper(c)));
  }

  /** Phiên âm in nhỏ sát trên chữ Hán ("hǎo de" trên "好的"): không dịch, chỉ dùng để nới khung che. */
  function findRuby(lines) {
    const han = lines.filter((l) => [...l.text].some(T.isHan));
    return lines.filter((e) => looksLikeRuby(e.text) && han.some((b) => b !== e
      && height(e) <= 0.82 * height(b)
      && b.top - e.bottom >= -0.5 * height(e) && b.top - e.bottom <= 0.6 * height(b)
      && Math.min(e.right, b.right) - Math.max(e.left, b.left) >= 0.3 * width(e)));
  }

  /** Nối các mảnh cùng hàng, cách nhau ít, cùng cỡ chữ và cùng nền (bộ tìm khung tách rời "好" và "的"). */
  function joinRows(lines, sameBackground) {
    const out = [];
    for (const l of lines.slice().sort((a, b) => a.left - b.left)) {
      const h = height(l);
      const prev = out.find((p) => {
        const big = Math.max(height(p), h);
        const gap = l.left - p.right;
        const a = p.text[p.text.length - 1];
        const b = l.text[0];
        const han = hanLike(a) || hanLike(b);
        if (han && T.isLetter(a) && T.isLetter(b) && hanLike(a) !== hanLike(b)) return false;
        const small = Math.min(height(p), h);
        if (p.sized && l.sized && big > 1.2 * small) return false;
        // Một chữ Hán có khung ôm luôn phiên âm phía trên: chân chữ vẫn thẳng hàng
        const level = big <= 1.4 * small ? Math.abs(midY(p) - midY(l)) <= 0.3 * big : hanLike(a) && hanLike(b) && big <= 2 * small && Math.abs(p.bottom - l.bottom) <= 0.2 * small;
        return level && gap > -0.6 * small && gap <= (han ? 0.5 * big : 0.3 * small) && sameBackground(p, l);
      });
      if (!prev) { out.push({ ...l }); continue; }
      const glue = T.noSpace(prev.text[prev.text.length - 1]) || T.noSpace(l.text[0]) ? '' : ' ';
      Object.assign(prev, union(prev, l), { text: prev.text + glue + l.text, score: Math.min(prev.score, l.score) });
    }
    return out.sort(byRow);
  }

  // ---- Đoạn -------------------------------------------------------------------------------------
  const endsSentence = (t) => { const s = T.trimEnd(t, TRAILING); return !!s && TERMINAL.includes(s[s.length - 1]); };
  const firstChar = (t) => T.trimStart(t, LEADING)[0] || '';
  const isContinuation = (a, b) => !endsSentence(a) && T.isLower(firstChar(b));

  /** Ô bảng/thanh nút: chữ ngắn có chữ khác nằm ngang hàng, cách một khoảng. */
  function isCell(l, all) {
    const t = l.text.trim();
    const cjk = T.count(t, T.isCjk);
    const short = cjk ? cjk <= 6 : t.length <= 20 && t.split(/\s+/).filter((w) => /[\p{L}\p{N}]/u.test(w)).length <= 3;
    return short && all.some((o) => o !== l
      && Math.min(l.bottom, o.bottom) - Math.max(l.top, o.top) >= 0.5 * Math.min(height(l), height(o))
      && Math.max(o.left - l.right, l.left - o.right) >= 0.5 * Math.min(height(l), height(o))
      && Math.abs(midY(l) - midY(o)) <= 0.4 * Math.max(height(l), height(o)));
  }

  /** Bề rộng cột: dòng dài nhất có cùng lề và cỡ chữ. */
  function columnWidth(l, all, rtl) {
    const edge = rtl ? 'right' : 'left';
    return all.reduce((w, o) => (Math.abs(o[edge] - l[edge]) <= height(l) && height(o) <= 1.4 * height(l) && height(l) <= 1.4 * height(o) ? Math.max(w, width(o)) : w), width(l));
  }

  /** Tên hàng trong lưới: dòng trên viết kín cột, dòng dưới là phần còn lại ("…短袖男士宽松 / 圆领上衣"). */
  function isWrapped(prev, l, all) {
    const long = T.count(prev.text, T.isCjk) >= 8 || prev.text.length >= 18;
    return long && !endsSentence(prev.text) && width(l) < width(prev) && Math.abs(prev.left - l.left) <= 0.35 * height(l)
      && l.top - prev.bottom <= 0.25 * height(l) && width(prev) >= 0.85 * columnWidth(prev, all, false);
  }

  /** Chỗ bắt đầu câu hoặc ý mới: không ghép với dòng trên. */
  function isHardBreak(prev, next, all) {
    const c = firstChar(next.text);
    if (BULLETS.includes(c)) return true;
    if ((T.isUpper(c) || T.isDigit(c)) && endsSentence(prev.text)) return true;
    if (T.isAllCaps(prev.text) && !T.isAllCaps(next.text) && T.isUpper(c) && T.count(next.text, T.isLower)) return true;
    const h = Math.max(height(prev), height(next));
    const shift = Math.abs(prev.left + prev.right - next.left - next.right) / 2;
    const indent = Math.abs(prev.left - next.left);
    const centered = (shift <= h && indent > h) || (shift <= 0.25 * h && indent > 0.5 * h);
    if (centered) return false;
    const rtl = next.script === 'arabic';
    const cased = T.isUpper(c) && (T.trimStart(next.text, LEADING).length === 1 || !T.isUpper(T.trimStart(next.text, LEADING)[1]));
    const room = width(prev) < 0.8 * columnWidth(prev, all, rtl);
    // Chữ không phân biệt hoa thường (Hán, Nhật, Hàn, Thái, Ả Rập): dòng ngắn hẳn hoặc hết câu là hết đoạn
    if (T.isLetter(c) && !T.isUpper(c) && !T.isLower(c)) return room && (endsSentence(prev.text) || width(prev) < 0.6 * columnWidth(prev, all, rtl));
    return cased && room;
  }

  /** Nối các dòng của một đoạn: bỏ gạch nối cuối dòng, không thêm dấu cách giữa chữ Hán. */
  function joinLines(texts) {
    let s = '';
    for (const raw of texts) {
      const t = raw.trim();
      if (!t) continue;
      if (!s) { s = t; continue; }
      const last = s[s.length - 1];
      if (last === '-' && T.isLetter(s[s.length - 2]) && T.isLetter(t[0])) s = (T.isLower(t[0]) ? s.slice(0, -1) : s) + t;
      else s += (T.noSpace(last) || T.noSpace(t[0]) ? '' : ' ') + t;
    }
    return s;
  }

  /**
   * Biểu tượng cảm xúc giữa dòng làm dòng chữ bị đọc thành hai nửa: nối lại khi giữa hai nửa có hình
   * và dòng kề trên hoặc dưới vắt ngang qua chỗ đó (hai ô của một bảng thì không có).
   */
  function joinAcross(rows, img, style, sameInk) {
    const out = rows.slice();
    const alike = (a, b) => Math.max(height(a), height(b)) <= 1.35 * Math.min(height(a), height(b));
    for (const b of rows.slice().sort((x, y) => x.left - y.left)) {
      const h = height(b);
      const a = out.filter((o) => o !== b && o.right <= b.left && Math.abs(midY(o) - midY(b)) <= 0.3 * h).sort((x, y) => y.right - x.right)[0];
      if (!a || b.left - a.right > 2.6 * h || !alike(a, b) || !sameInk(a, b)) continue;
      const bridge = rows.some((o) => o !== a && o !== b && alike(o, b) && o.left <= a.right - h && o.right >= b.left + h
        && Math.max(o.top - b.bottom, b.top - o.bottom) <= 0.6 * h);
      const back = bridge && style(b);
      if (!back || !back.flat) continue;
      let busy = 0;
      for (let x = Math.round(a.right); x < b.left; x++) {
        let odd = 0;
        for (let y = Math.round(b.top + 0.15 * h); y < b.bottom - 0.15 * h && odd < 3; y++) {
          const o = (y * img.width + x) * 4;
          if (far([img.data[o], img.data[o + 1], img.data[o + 2]], back.color) > 60) odd++;
        }
        if (odd >= 3) busy++;
      }
      if (busy < 0.35 * (b.left - a.right)) continue;
      const [first, second] = b.script === 'arabic' ? [b, a] : [a, b];
      // Nửa trái nhận cả dòng; nửa phải bỏ đi
      out[out.indexOf(a)] = { ...a, ...union(a, b), text: joinLines([first.text, second.text]), score: Math.min(a.score, b.score) };
      out.splice(out.indexOf(b), 1);
    }
    return out.sort(byRow);
  }

  /** Hình bị đọc thành chữ, nút nằm đè lên một đoạn: bản dịch của đoạn sẽ che mất nên bỏ. */
  function dropInside(paras) {
    const shared = (a, b) => Math.max(0, Math.min(a.right, b.right) - Math.max(a.left, b.left)) * Math.max(0, Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top));
    return paras.filter((q) => q.lines.length > 1 || !paras.some((p) => p !== q && p.lines.length > 1 && shared(q, p) >= 0.8 * width(q) * height(q)));
  }

  /** Lề mà các dòng cùng bắt đầu: chữ Ả Rập viết từ phải sang trái. */
  const startEdge = (l) => (l.script === 'arabic' ? 'right' : 'left');

  /** Đoạn nhiều dòng tự cho biết nó thẳng lề hay căn giữa; không rõ thì null. */
  function alignment(lines) {
    if (lines.length < 2) return null;
    const near = 0.5 * lines.reduce((s, l) => s + height(l), 0) / lines.length;
    const agree = (f) => {
      const v = lines.map(f).sort((a, b) => a - b);
      return v.filter((x) => Math.abs(x - v[v.length >> 1]) <= near).length >= 0.8 * v.length;
    };
    const start = startEdge(lines[0]);
    const straight = agree((l) => l[start]);
    // Các dòng dài bằng nhau thì thẳng cả lề lẫn tâm: chưa kết luận được
    return straight === agree((l) => (l.left + l.right) / 2) ? null : straight ? start : 'center';
  }

  function paragraphs(lines, sameBackground, sameInk = () => true) {
    const list = lines.slice().sort(byRow);
    const cell = new Map(list.map((l) => [l, isCell(l, list)]));
    const paras = [];
    for (const l of list) {
      let best = null;
      let bestGap = Infinity;
      for (const p of paras) {
        const prev = p.lines[p.lines.length - 1];
        const small = Math.min(height(l), height(prev));
        const big = Math.max(height(l), height(prev));
        const gap = l.top - prev.bottom;
        if (big > 1.4 * small || gap < -0.5 * small || gap > 0.5 * big || Math.abs(gap) >= Math.abs(bestGap)) continue;
        // Khoảng cách rộng hơn hẳn các dòng trước trong đoạn: sang đoạn mới
        if (p.gap !== null && gap > p.gap + 0.3 * big) continue;
        const overlap = Math.min(l.right, p.right) - Math.max(l.left, p.left);
        const aligned = Math.abs(l.left - p.left) <= small || Math.abs(l.right - p.right) <= small * (l.script === 'arabic' ? 1 : 0)
          || overlap >= 0.6 * Math.min(width(l), p.right - p.left);
        // Một bên ngắn hẳn mà không thẳng lề cũng không giữa: nhãn của nút nằm đè lên đoạn, không phải dòng kế
        const start = l.script === 'arabic' ? p.right - l.right : l.left - p.left;
        const stray = Math.min(width(l), width(p)) < 0.35 * Math.max(width(l), width(p))
          && Math.abs(start) > 2.5 * small && Math.abs(p.left + p.right - l.left - l.right) / 2 > small;
        if (!aligned || stray || isHardBreak(prev, l, list) || !sameBackground(prev, l)) continue;
        if (cell.get(prev) || (cell.get(l) && !isContinuation(prev.text, l.text) && !(isWrapped(prev, l, list) && sameInk(prev, l)))) continue;
        best = p;
        bestGap = gap;
      }
      if (best) { Object.assign(best, union(best, l)); best.gap = Math.max(bestGap, best.gap === null ? -Infinity : best.gap); best.lines.push(l); } else paras.push({ ...union(l, l), lines: [l], gap: null });
    }
    return dropInside(paras).map((p) => ({
      left: p.left, top: p.top, right: p.right, bottom: p.bottom, lines: p.lines.length,
      lineHeight: p.lines.reduce((s, l) => s + height(l), 0) / p.lines.length, align: alignment(p.lines),
      text: T.clean(T.fixOcrCase(joinLines(p.lines.map((l) => l.text)))),
      score: Math.min(...p.lines.map((l) => l.score)), script: p.lines[0].script,
    })).sort(byRow);
  }

  /** Dòng đọc không chắc mà lại rất ngắn thường là hình, biểu tượng bị đọc thành chữ. */
  const isNoise = (l) => {
    const n = T.count(l.text, (c) => T.isLetter(c) || T.isDigit(c));
    return !n || l.score < 0.4 || (l.score < 0.6 && n <= 3) || (l.score < 0.75 && n <= 1) || (l.score < 0.93 && /^[a-z]{1,3}$/.test(l.text));
  };

  /** Tách các dòng bị gộp: nhiều ô của bảng, hoặc hai cỡ chữ cạnh nhau. */
  const split = (read, img) => read.flatMap((l) => splitLine(l, read)).flatMap((l) => splitSizes(l, img));

  /**
   * Từ các dòng đã tách tới các khối chữ đáng dịch.
   * @param {Array} separate  kết quả của recognize.readPage đã qua split()
   * @param {ImageData} img
   */
  function blocks(separate, img) {
    const styles = new Map();
    const style = (l) => { if (!styles.has(l)) styles.set(l, regionStyle(img, l)); return styles.get(l); };
    const sameBackground = (a, b) => {
      const x = style(a);
      const y = style(b);
      return !x || !y || !x.flat || !y.flat || far(x.color, y.color) <= 60;
    };
    const ink = (l) => { const s = style(l); return s && inkColor(img, l, s.color); };
    const sameInk = (a, b) => { const x = ink(a); const y = ink(b); return !x || !y || far(x, y) <= 90; };
    const lines = separate.map((l) => restoreSpaces(l, img))
      .map((l) => ({ ...l, text: l.chars.join('').trim() })).filter((l) => l.text && !isNoise(l));
    const rows = joinAcross(joinRows(lines, sameBackground), img, style, sameInk);
    const ruby = new Set(findRuby(rows));
    return paragraphs(rows.filter((l) => !ruby.has(l)), sameBackground, sameInk).filter((b) => T.isTranslatable(b.text)).map((b) => {
      // Phiên âm là cách đọc của chính đoạn chữ Hán bên dưới: che luôn khi vẽ bản dịch
      if (![...b.text].some(T.isHan)) return b;
      for (const r of ruby) {
        const shared = Math.min(b.right, r.right) - Math.max(b.left, r.left);
        if (shared >= 0.5 * width(r) && midY(r) < b.top + 0.2 * b.lineHeight && b.top - r.bottom <= 0.6 * height(r)) b = { ...b, ...union(b, r), rubyTop: b.top };
      }
      return b;
    });
  }

  // ---- Chỗ đặt bản dịch -------------------------------------------------------------------------
  /** Kích thước khi vẽ, tính theo "điểm" của màn hình điện thoại rộng 390. */
  function metrics(w, h) {
    const unit = Math.max(0.5, Math.min(w, h) / 390);
    return { unit, minText: 9 * unit, maxText: 30 * unit, pad: 2 * unit, radius: 3 * unit, step: 0.5 * unit };
  }

  /** Khoảng trống một màu quanh khung `f`, dò trên ảnh từ mép khung ra tới `reach` điểm ảnh về hướng `dir`. */
  function freeSpace(img, f, color, dir, reach) {
    const sideways = dir === 'left' || dir === 'right';
    const sign = dir === 'left' || dir === 'up' ? -1 : 1;
    const from = Math.round(dir === 'left' ? f.left - 1 : dir === 'right' ? f.right : dir === 'up' ? f.top - 1 : f.bottom);
    const lo = Math.max(0, Math.round(sideways ? f.top : f.left));
    const hi = Math.min(sideways ? img.height : img.width, Math.round(sideways ? f.bottom : f.right));
    const end = sideways ? img.width : img.height;
    let clear = 0;
    const shade = [];
    for (let k = 0; k < reach; k++) {
      const at = from + sign * k;
      if (at < 0 || at >= end) break;
      const sum = [0, 0, 0];
      // Sát mép chữ ảnh JPEG bị nhòe (khối 8 điểm ảnh) nên cho lệch màu nhiều hơn
      const limit = k < 8 ? 110 : 36;
      let odd = 0;
      for (let j = lo; j < hi && odd < 2; j++) {
        const o = 4 * (sideways ? at + j * img.width : j + at * img.width);
        if (Math.abs(img.data[o] - color[0]) + Math.abs(img.data[o + 1] - color[1]) + Math.abs(img.data[o + 2] - color[2]) > limit) odd++;
        for (let c = 0; c < 3; c++) sum[c] += img.data[o + c];
      }
      if (odd >= 2) break;
      // Mép thẻ trắng trên nền xám nhạt: từng điểm lệch ít nhưng cả hàng cùng đổi màu một lúc
      shade.push(sum.map((v) => v / Math.max(1, hi - lo)));
      const drift = (ref) => shade[k].reduce((d, v, c) => d + Math.abs(v - ref[c]), 0);
      // Gần chữ màu, ảnh JPEG loang màu tới 16 điểm ảnh nhưng độ sáng vẫn đúng
      const before = k >= 12 ? shade[k - 4] : color;
      if (k >= 8 && Math.abs(luminance(shade[k]) - luminance(before)) > 0.02) return k - 4;
      if (k >= 20 && drift(before) > 12) return k - 4;
      clear = k + 1;
    }
    return clear;
  }

  /**
   * Khung nền, cỡ chữ và màu của từng bản dịch.
   * @param {Array} items  khối chữ gốc kèm `translated`
   * @param {{width, height, data}} img  điểm ảnh của ảnh gốc
   * @param {(text: string, size: number, width: number, bold: boolean) => {lines: string[], width: number}} wrap
   * @param {Array} blockers  khung các chữ không dịch: không được che
   */
  function place(items, img, wrap, blockers = []) {
    const w = img.width;
    const h = img.height;
    const m = metrics(w, h);
    const heights = items.map((b) => b.lineHeight).sort((a, b) => a - b);
    const usual = heights[heights.length >> 1] || 0;
    const frames = items.map((b) => {
      const dx = Math.max(m.pad, 0.06 * b.lineHeight);
      const dy = 0.04 * b.lineHeight;
      return { left: Math.max(0, b.left - dx), top: Math.max(0, b.top - dy), right: Math.min(w, b.right + dx), bottom: Math.min(h, b.bottom + dy) };
    });
    // Hai khối xếp trên dưới lấn vào nhau: cắt tại điểm giữa để khối dưới không che dòng cuối của khối trên
    for (let i = 0; i < frames.length; i++) {
      for (let j = 0; j < frames.length; j++) {
        const a = frames[i];
        const b = frames[j];
        if (i === j || items[i].top >= items[j].top || items[i].bottom >= items[j].bottom) continue;
        const over = a.bottom - b.top;
        if (Math.min(a.right, b.right) <= Math.max(a.left, b.left) || over <= 0 || over > 0.5 * Math.min(height(a), height(b))) continue;
        a.bottom = b.top = (a.bottom + b.top) / 2;
      }
    }
    const inside = (o) => items.some((b) => Math.min(b.right, o.right) - Math.max(b.left, o.left) > 0.5 * width(o) && Math.min(b.bottom, o.bottom) - Math.max(b.top, o.top) > 0.5 * height(o));
    const others = [...frames.map((f, i) => ({ f, i })), ...blockers.filter((o) => !inside(o)).map((f) => ({ f, i: -1 }))];

    const looks = items.map((b, i) => {
      const back = regionStyle(img, b) || { color: [255, 255, 255], flat: false };
      const bold = b.lines <= 3 && (b.lineHeight >= 1.3 * usual || !back.flat);
      // Khung của chữ nhỏ có phần đệm lớn hơn nên trừ thêm
      const wish = Math.min(m.maxText, Math.max(m.minText, Math.min(b.lineHeight / 1.2, b.lineHeight - 3.5 * m.unit)));
      const full = wrap(b.translated, wish, 1e6, bold).width + 2 * m.pad + 1;
      return { back, bold, wish, full, tight: full > b.lines * width(frames[i]) };
    });

    return items.map((b, i) => {
      const f = { ...frames[i] };
      const { back, bold, wish, full } = looks[i];
      const ink = inkColor(img, b, back.color);
      const rtl = b.script === 'arabic';
      const gap = 0.35 * b.lineHeight;
      const beside = others.filter((o) => o.i !== i && Math.min(o.f.bottom, f.bottom) - Math.max(o.f.top, f.top) > 0.15 * b.lineHeight);
      const stacked = (x) => others.filter((o) => o.i !== i && Math.min(o.f.right, x.right) - Math.max(o.f.left, x.left) > 0);
      // Chỗ trống mỗi bên: nền một màu thì dò tới khi gặp vật khác; ảnh, video thì chỉ tránh các chữ khác
      const space = (dir, x) => {
        const near = dir === 'left' || dir === 'right' ? beside : stacked(x);
        const edge = 5 * m.unit;
        let free;
        if (dir === 'left') free = (o) => (o.f.right <= x.left + 2 * m.pad ? x.left - o.f.right - gap : Infinity);
        if (dir === 'right') free = (o) => (o.f.left >= x.right - 2 * m.pad ? o.f.left - gap - x.right : Infinity);
        if (dir === 'up') free = (o) => (o.f.bottom <= x.top + 2 * m.pad ? x.top - o.f.bottom - 1 : Infinity);
        if (dir === 'down') free = (o) => (o.f.top >= x.bottom - 2 * m.pad ? o.f.top - 1 - x.bottom : Infinity);
        const border = { left: x.left - edge, right: w - edge - x.right, up: x.top, down: h - x.bottom }[dir];
        const sideways = dir === 'left' || dir === 'right';
        const room = Math.min(border, ...near.map(free));
        if (room <= 0) return 0;
        if (back.flat) {
          const margin = sideways ? gap : 0.4 * gap;
          const clear = freeSpace(img, x, back.color, dir, Math.ceil(room + margin));
          if (clear < room + margin) return Math.max(0, clear - margin);
        }
        // Khối bên cạnh chưa đặt mà cũng thiếu chỗ: chia đôi khoảng trống ở giữa
        return sideways ? Math.min(border, ...near.map((o) => (o.i > i && looks[o.i].tight ? free(o) / 2 : free(o)))) : room;
      };
      const LINE = 1.22;
      const room = () => Math.max(1, width(f) - 2 * m.pad);
      let size = wish;
      let t = wrap(b.translated, size, room(), bold);
      const need = () => t.lines.length * size * (t.lines.length > 1 || b.lines > 1 ? LINE : 1);
      const fits = () => need() <= height(f) + 1 && t.width <= room() + 1;
      const shrinkTo = (least) => {
        while (!fits() && size > least) { size = Math.max(least, size - m.step); t = wrap(b.translated, size, room(), bold); }
      };
      const left = fits() ? 0 : space('left', f);
      const right = fits() ? 0 : space('right', f);
      const off = (rtl ? w - f.right : f.left) > 0.08 * w ? Math.abs((f.left + f.right) / 2 - w / 2) : Infinity;
      // Thẳng lề với dòng ngay trên hoặc dưới mà lệch tâm: không phải chữ căn giữa
      const start = startEdge(b);
      const column = items.some((o) => o !== b && Math.abs(o[start] - b[start]) <= 0.35 * b.lineHeight && Math.abs(o.left + o.right - b.left - b.right) > b.lineHeight
        && Math.max(o.top - b.bottom, b.top - o.bottom) <= 2 * b.lineHeight);
      const between = back.flat && !rtl && left > 1.5 * gap && Math.abs(left - right) < 0.25 * Math.min(left, right) && b.lines === 1 && left < 0.3 * w;
      const centered = b.align ? b.align === 'center' : off < 0.006 * w || (!column && (off < 0.03 * w || between));
      let align = centered ? 'center' : rtl ? 'right' : 'left';

      // Bản dịch tiếng Việt thường dài hơn: lấy chỗ trống cạnh khối trước khi thu nhỏ chữ
      if (!fits()) {
        const want = b.lines === 1 ? full : Math.min(full, Math.max(1.15 * width(f), full / b.lines * 1.08));
        const more = want - width(f);
        if (more > 0 && centered) { const d = Math.min(more / 2, left, right); f.left -= d; f.right += d; }
        else if (more > 0 && rtl) f.left -= Math.min(more, left);
        else if (more > 0) {
          const d = Math.min(more, right);
          f.right += d;
          // Chữ ở mép phải (giá trị trong trang cài đặt): bên phải hết chỗ thì nới sang trái
          const rest = b.lines === 1 && !column && left > 2 * right + gap ? Math.min(more - d, left) : 0;
          if (rest > 0) { f.left -= rest; align = 'right'; }
        }
        t = wrap(b.translated, size, room(), bold);
      }
      shrinkTo(Math.max(m.minText, 0.84 * wish));
      // Vẫn thiếu: nới xuống (rồi lên) phần trống, sau đó mới thu chữ nhỏ hơn nữa
      if (!fits()) f.bottom += Math.min(Math.max(0, need() - height(f)), space('down', f));
      if (!fits()) f.top -= Math.min(Math.max(0, need() - height(f)), space('up', f));
      shrinkTo(Math.max(m.minText, 0.6 * wish));
      if (!fits()) f.bottom += Math.min(Math.max(0, need() - height(f)), space('down', f));
      shrinkTo(0.75 * m.minText);
      // Đoạn nhiều dòng còn dư chỗ (chữ gốc đậm, sát nhau): phóng lên cho dễ đọc
      while (b.lines > 2 && size < Math.min(m.maxText, 1.2 * wish)) {
        const bigger = wrap(b.translated, size + m.step, room(), bold);
        if (bigger.lines.length * (size + m.step) * LINE > height(f) || bigger.width > room() + 1) break;
        size += m.step;
        t = bigger;
      }
      // Phụ đề căn giữa: chia đều chữ giữa các dòng, không để lẻ một từ ở dòng cuối
      if (centered && t.lines.length > 1) {
        let lo = t.width / 2;
        let hi = room();
        for (let k = 0; k < 7; k++) {
          const mid = (lo + hi) / 2;
          const x = wrap(b.translated, size, mid, bold);
          if (x.lines.length <= t.lines.length && x.width <= mid + 1) { hi = mid; t = x; } else lo = mid;
        }
      }
      const pitch = t.lines.length > 1 ? Math.min(1.5 * size, height(f) / t.lines.length) : height(f);
      Object.assign(frames[i], f);
      return {
        left: f.left, top: f.top, right: f.right, bottom: f.bottom, size, bold, lines: t.lines, pitch,
        align, pad: m.pad, background: back.color, flat: back.flat, color: textColor(ink, back.color),
      };
    });
  }

  const luminance = (c) => (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) / 255;
  /** Màu chữ dịch: giữ màu chữ gốc nếu đủ tương phản với nền, không thì đen hoặc trắng. */
  function textColor(ink, background) {
    if (ink && Math.abs(luminance(ink) - luminance(background)) >= 0.3) return ink;
    return luminance(background) > 0.55 ? [20, 20, 20] : [255, 255, 255];
  }

  return { split, blocks, splitLine, splitSizes, restoreSpaces, findRuby, joinRows, paragraphs, joinLines, isNoise, regionStyle, inkColor, dominant, metrics, freeSpace, place, textColor, luminance };
});
