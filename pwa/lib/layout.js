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
      const s = [0, 0, 0, 0];
      for (const c of list) {
        const v = rgb(c);
        if (far(v, color) <= tolerance) { s[0]++; s[1] += v[0]; s[2] += v[1]; s[3] += v[2]; }
      }
      if (!s[0]) break;
      n = s[0];
      color = [s[1] / n, s[2] / n, s[3] / n];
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
    if (ring && ring.share >= 0.5) return { color: ring.color, flat: true };
    const top = inner && (!ring || inner.share > ring.share) ? inner : ring;
    return top && { color: top.color, flat: false };
  }

  /** Màu chữ của một vùng: màu khác nền chiếm nhiều nhất trong khung. */
  function inkColor(img, box, background) {
    const ink = samples(img, Math.floor(box.left), Math.floor(box.top), Math.ceil(box.right), Math.ceil(box.bottom), 160, 40)
      .filter((c) => far(rgb(c), background) > 70);
    const top = dominant(ink, 40);
    return top && top.share >= 0.35 ? top.color : null;
  }

  // ---- Dòng -------------------------------------------------------------------------------------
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
    if (pairs.length < 5 || h > w) return line;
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
      const usual = gaps.slice().sort((a, b) => a - b)[gaps.length >> 1];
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
    const parts = [];
    let from = 0;
    for (let k = 1; k < solid.length; k++) {
      const i = solid[k - 1];
      const j = solid[k];
      const dist = x(j) - x(i);
      const a = line.chars[i];
      const b = line.chars[j];
      let cut = dist > 1.9 * h;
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

  /** Chỗ bắt đầu câu hoặc ý mới: không ghép với dòng trên. */
  function isHardBreak(prev, next, all) {
    const c = firstChar(next.text);
    if (BULLETS.includes(c)) return true;
    if ((T.isUpper(c) || T.isDigit(c)) && endsSentence(prev.text)) return true;
    if (T.isAllCaps(prev.text) && !T.isAllCaps(next.text) && T.isUpper(c) && T.count(next.text, T.isLower)) return true;
    const h = Math.max(height(prev), height(next));
    const centered = Math.abs(prev.left + prev.right - next.left - next.right) / 2 <= h && Math.abs(prev.left - next.left) > h;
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

  function paragraphs(lines, sameBackground) {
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
        if (big > 1.4 * small || gap < -0.5 * small || gap > 0.5 * big || gap >= bestGap) continue;
        // Khoảng cách rộng hơn hẳn các dòng trước trong đoạn: sang đoạn mới
        if (p.gap !== null && gap > p.gap + 0.3 * big) continue;
        const overlap = Math.min(l.right, p.right) - Math.max(l.left, p.left);
        const aligned = Math.abs(l.left - p.left) <= small || Math.abs(l.right - p.right) <= small * (l.script === 'arabic' ? 1 : 0)
          || overlap >= 0.6 * Math.min(width(l), p.right - p.left);
        if (!aligned || isHardBreak(prev, l, list) || !sameBackground(prev, l)) continue;
        if (cell.get(prev) || (cell.get(l) && !isContinuation(prev.text, l.text))) continue;
        best = p;
        bestGap = gap;
      }
      if (best) { Object.assign(best, union(best, l)); best.gap = Math.max(bestGap, best.gap === null ? -Infinity : best.gap); best.lines.push(l); } else paras.push({ ...union(l, l), lines: [l], gap: null });
    }
    return paras.map((p) => ({
      left: p.left, top: p.top, right: p.right, bottom: p.bottom, lines: p.lines.length,
      lineHeight: p.lines.reduce((s, l) => s + height(l), 0) / p.lines.length,
      text: T.clean(T.fixOcrCase(joinLines(p.lines.map((l) => l.text)))),
      score: Math.min(...p.lines.map((l) => l.score)), script: p.lines[0].script,
    })).sort(byRow);
  }

  /** Dòng đọc không chắc mà lại rất ngắn thường là hình, biểu tượng bị đọc thành chữ. */
  const isNoise = (l) => {
    const n = T.count(l.text, (c) => T.isLetter(c) || T.isDigit(c));
    return !n || l.score < 0.4 || (l.score < 0.6 && n <= 3) || (l.score < 0.75 && n <= 1) || (l.score < 0.93 && /^[a-z]{1,3}$/.test(l.text));
  };

  /**
   * Từ kết quả đọc tới các khối chữ đáng dịch.
   * @param {Array} read  kết quả của recognize.readPage
   * @param {ImageData} img
   */
  function blocks(read, img) {
    const styles = new Map();
    const style = (l) => { if (!styles.has(l)) styles.set(l, regionStyle(img, l)); return styles.get(l); };
    const sameBackground = (a, b) => {
      const x = style(a);
      const y = style(b);
      return !x || !y || !x.flat || !y.flat || far(x.color, y.color) <= 60;
    };
    const lines = read.flatMap((l) => splitLine(l, read)).map((l) => restoreSpaces(l, img))
      .map((l) => ({ ...l, text: l.chars.join('').trim() })).filter((l) => l.text && !isNoise(l));
    const rows = joinRows(lines, sameBackground);
    const ruby = new Set(findRuby(rows));
    return paragraphs(rows.filter((l) => !ruby.has(l)), sameBackground).filter((b) => T.isTranslatable(b.text)).map((b) => {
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

  /**
   * Khung nền và cỡ chữ của từng bản dịch.
   * @param {{left, top, right, bottom, lines, text}[]} items  khung chữ gốc + bản dịch
   * @param {(text: string, size: number, width: number) => {lines: string[], height: number}} wrap
   */
  function place(items, w, h, wrap, blockers = []) {
    const m = metrics(w, h);
    const frames = items.map((b) => {
      const dx = Math.max(m.pad, 0.05 * b.lineHeight);
      return { left: Math.max(0, b.left - dx), top: Math.max(0, b.top), right: Math.min(w, b.right + dx), bottom: Math.min(h, b.bottom) };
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
    const others = [...frames.map((f, i) => ({ f, i })), ...blockers.map((f) => ({ f, i: -1 }))];
    return items.map((b, i) => {
      const f = { ...frames[i] };
      const rtl = b.script === 'arabic';
      // Bản dịch tiếng Việt thường dài hơn: lấy thêm chỗ trống cạnh khối (không đụng chữ khác) trước khi thu nhỏ chữ
      const sameBand = others.filter((o) => o.i !== i && Math.min(o.f.bottom, f.bottom) - Math.max(o.f.top, f.top) > 0.15 * b.lineHeight);
      const limit = rtl
        ? Math.max(4 * m.unit, ...sameBand.filter((o) => o.f.right <= f.left + m.pad * 2).map((o) => o.f.right + 4 * m.unit))
        : Math.min(w - 4 * m.unit, ...sameBand.filter((o) => o.f.left >= f.right - m.pad * 2).map((o) => o.f.left - 4 * m.unit));
      const centered = Math.abs((f.left + f.right) / 2 - w / 2) < 0.03 * w && f.left > 0.08 * w;
      const room = (x) => Math.max(1, width(x) - 2 * m.pad);
      let size = Math.min(m.maxText, Math.max(m.minText, (b.lineHeight / 1.32) * 0.98));
      const wish = size;
      let t = wrap(b.text, size, room(f));
      const fits = (x) => x.height <= height(f) + 0.5;
      if (!fits(t)) {
        const grow = wrap(b.text, size, 1e6).width + 2 * m.pad + 1;
        const want = b.lines === 1 ? Math.min(grow, 2.2 * width(f)) : width(f) * 1.15;
        if (centered) {
          const half = Math.min((want - width(f)) / 2, f.left - 4 * m.unit, limit - f.right);
          if (half > 0) { f.left -= half; f.right += half; }
        } else if (rtl) f.left = Math.min(f.left, Math.max(limit, f.right - want));
        else f.right = Math.max(f.right, Math.min(limit, f.left + want));
        t = wrap(b.text, size, room(f));
      }
      while (!fits(t) && size > Math.max(m.minText, 0.62 * wish)) { size = Math.max(m.minText, size - m.step); t = wrap(b.text, size, room(f)); }
      if (!fits(t)) {
        // Vẫn thiếu: nới xuống phần trống bên dưới, rồi lên trên, cuối cùng mới thu chữ nhỏ hơn nữa
        const col = others.filter((o) => o.i !== i && Math.min(o.f.right, f.right) - Math.max(o.f.left, f.left) > 0);
        const floor = Math.min(h, ...col.filter((o) => o.f.top >= f.bottom - 1).map((o) => o.f.top));
        const roof = Math.max(0, ...col.filter((o) => o.f.bottom <= f.top + 1).map((o) => o.f.bottom));
        f.bottom = Math.min(floor, f.top + t.height);
        if (!fits(t)) f.top = Math.max(roof, f.bottom - t.height);
        while (!fits(t) && size > m.minText) { size = Math.max(m.minText, size - m.step); t = wrap(b.text, size, room(f)); }
        if (!fits(t)) {
          f.bottom = Math.min(h, f.top + t.height);
          f.top = Math.max(0, f.bottom - Math.max(t.height, height(f)));
        }
      }
      return { ...f, size, text: t, align: centered ? 'center' : rtl ? 'right' : 'left' };
    });
  }

  const luminance = (c) => (0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]) / 255;
  /** Màu chữ dịch: giữ màu chữ gốc nếu đủ tương phản với nền, không thì đen hoặc trắng. */
  function textColor(ink, background) {
    if (ink && Math.abs(luminance(ink) - luminance(background)) >= 0.4) return ink;
    return luminance(background) > 0.55 ? [20, 20, 20] : [255, 255, 255];
  }

  return { blocks, splitLine, restoreSpaces, findRuby, joinRows, paragraphs, joinLines, isNoise, regionStyle, inkColor, dominant, metrics, place, textColor, luminance };
});
