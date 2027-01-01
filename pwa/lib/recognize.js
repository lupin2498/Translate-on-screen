/* Đọc toàn bộ chữ trong một ảnh, tự nhận ra loại chữ: Latinh và chữ Hán đọc bằng mô hình cơ bản;
 * gặp chữ Nhật, Hàn, Nga, Thái, Ả Rập, Hindi thì nạp thêm đúng mô hình của loại chữ đó. */
(function (root, make) {
  const node = typeof module === 'object' && module.exports;
  const api = make(node ? require('./script-weights.js') : root.DMS.scriptWeights);
  if (node) { module.exports = api; api.make = make; }
  else root.DMS.recognize = api;
})(typeof self === 'undefined' ? globalThis : self, function (WEIGHTS) {
  'use strict';

  /** Các loại chữ theo thứ tự trọng số. `own`: chữ cái riêng của loại đó. */
  const SCRIPTS = [
    { id: 'cyrillic', model: 'v5-cyrillic-rec', own: /[\u0400-\u052f]/g },
    { id: 'japanese', model: 'v6-small-rec', own: /[\u3041-\u30ff]/g, wide: true },
    { id: 'korean', model: 'v5-korean-rec', own: /[\uac00-\ud7a3\u3131-\u318e\u1100-\u11ff]/g },
    { id: 'thai', model: 'v5-thai-rec', own: /[\u0e01-\u0e5b]/g },
    { id: 'arabic', model: 'v5-arabic-rec', own: /[\u0600-\u06ff\u0750-\u077f\ufb50-\ufdff\ufe70-\ufefc]/g },
    { id: 'devanagari', model: 'v5-devanagari-rec', own: /[\u0900-\u097f]/g },
  ];
  /** Đủ bằng chứng trên cả ảnh mới nạp thêm mô hình (một dòng rõ ràng, hoặc vài dòng nghi ngờ). */
  const ENOUGH = 12;
  const LETTER = /\p{L}/gu;

  const count = (text, re) => (text.match(re) || []).length;

  /**
   * Đặc điểm của một dòng mà mô hình cơ bản đọc ra, dùng chung cho lúc nhận và lúc tính trọng số
   * (pwa-tests/scripts/train.js). Số đứng riêng và dấu câu thường không nói lên điều gì nên bỏ qua.
   */
  function features(text, score) {
    const out = [];
    const c = Array.from(text);
    const word = /[^\W\d_]|[\u00aa-\u2fff]/; // chữ cái không phải chữ Hán
    c.forEach((ch, i) => {
      if (/[\s!-\/:-@[-`{}~·•…“”‘’，。、：；！？（）—–]/.test(ch)) return;
      if (/\d/.test(ch) && !word.test(c[i - 1] || '') && !word.test(c[i + 1] || '')) return;
      out.push(ch);
    });
    const times = (key, n) => { while (n-- > 0) out.push(key); };
    times('~up', count(text, /[a-zà-ÿ][A-ZÀ-Þ]/g));
    times('~dig', count(text, /[A-Za-zÀ-ÿ]\d(?=[A-Za-zÀ-ÿ])/g));
    times('~mix', count(text, /[\u3400-\u9fff][A-Za-z0-9|]|[A-Za-z0-9|][\u3400-\u9fff]/g));
    times('~c' + Math.floor(Math.min(9, Math.max(0, (score - 0.5) * 20))), 3);
    return out;
  }

  /** Bằng chứng (log khả năng so với "mô hình cơ bản đọc được") cho từng loại chữ. */
  function evidence(text, score) {
    const sum = new Array(SCRIPTS.length).fill(0);
    for (const f of features(text, score)) {
      const w = WEIGHTS[f];
      if (w) for (let i = 0; i < sum.length; i++) sum[i] += w[i] / 10;
    }
    return sum;
  }

  /** Loại chữ đáng ngờ nhất của một dòng, hoặc null nếu dòng đọc bình thường. */
  function suspect(line) {
    const text = line.chars.join('');
    const s = evidence(text, line.score);
    let best = 0;
    for (let i = 1; i < s.length; i++) if (s[i] > s[best]) best = i;
    // Dòng quá ngắn không đủ để kết luận một mình
    const most = count(text, LETTER) >= 4 ? 20 : 6;
    return s[best] > 0 ? { index: best, weight: Math.min(most, s[best]) } : null;
  }

  /** Mô hình Ả Rập đọc từ trái sang phải: đảo lại đúng chiều, giữ nguyên số và chữ La-tinh xen giữa. */
  function fromVisualOrder(chars, pos) {
    const c = chars.slice().reverse();
    const p = pos.slice().reverse();
    const ltr = /[0-9A-Za-z\u0660-\u0669\u06f0-\u06f9]/;
    for (let i = 0; i < c.length; i++) {
      if (!ltr.test(c[i])) continue;
      let j = i;
      while (j + 1 < c.length && (ltr.test(c[j + 1]) || (/[.,:/%\- ]/.test(c[j + 1]) && j + 2 < c.length && ltr.test(c[j + 2])))) j++;
      for (const a of [c, p]) a.splice(i, j - i + 1, ...a.slice(i, j + 1).reverse());
      i = j;
    }
    return { chars: c, pos: p };
  }

  /**
   * Mô hình Ả Rập hay bỏ trống chỗ có chữ số ("قبل 3 ساعات"): lấy số ở lần đọc đầu đặt vào đúng chỗ trống đó.
   * Số nằm trùng chỗ với chữ Ả Rập là chữ Ả Rập bị đọc sai ở lần đầu, không lấy.
   */
  function fillDigits(r, line) {
    const text = r.text.slice();
    const pos = r.pos.slice();
    const half = 0.25 * (line.bottom - line.top) / Math.max(1, line.right - line.left);
    for (const m of line.chars.join('').matchAll(/\d+(?:[.,:]\d+)*%?/g)) {
      const from = line.pos[m.index];
      const to = line.pos[m.index + m[0].length - 1];
      if (pos.some((p, i) => text[i] !== ' ' && p > from - half && p < to + half)) continue;
      let k = pos.findIndex((p) => p > from);
      if (k < 0) k = pos.length;
      text.splice(k, 0, ' ', ...m[0], ' ');
      pos.splice(k, 0, from, ...Array.from(m[0], (_, i) => line.pos[m.index + i]), to);
    }
    return { text, pos };
  }

  function apply(line, script, r) {
    const full = script.id === 'arabic' ? fillDigits(r, line) : r;
    const fixed = script.id === 'arabic' ? fromVisualOrder(full.text, full.pos) : { chars: r.text, pos: r.pos };
    Object.assign(line, fixed, { score: r.score, script: script.id, settled: true });
  }

  /**
   * Chữ phiên âm nhỏ dính vào chữ Hán bên dưới thành một khung cao: chỗ cắt là hàng ít nét nhất giữa hai phần.
   * @returns {[object, object] | null} khung trên (phiên âm) và khung dưới (chữ Hán)
   */
  function splitRuby(b, img) {
    const x0 = Math.max(0, Math.floor(b.left)), x1 = Math.min(img.width, Math.ceil(b.right));
    const y0 = Math.max(0, Math.floor(b.top)), y1 = Math.min(img.height, Math.ceil(b.bottom));
    const at = (x, y, i) => img.data[4 * (y * img.width + x) + i];
    const ink = [];
    for (let y = y0; y < y1; y++) {
      const edge = [0, 1, 2].map((i) => (at(x0, y, i) + at(x1 - 1, y, i)) / 2);
      let n = 0;
      for (let x = x0; x < x1; x++) if (Math.abs(at(x, y, 0) - edge[0]) + Math.abs(at(x, y, 1) - edge[1]) + Math.abs(at(x, y, 2) - edge[2]) > 150) n++;
      ink.push(n);
    }
    const first = ink.findIndex((n) => n > 0);
    const last = ink.length - 1 - ink.slice().reverse().findIndex((n) => n > 0);
    const h = last - first;
    if (first < 0 || h < 20) return null;
    let cut = -1;
    for (let y = first + Math.round(0.2 * h); y < first + 0.45 * h; y++) if (cut < 0 || ink[y] <= ink[cut]) cut = y;
    if (ink[cut] > 0.12 * (x1 - x0)) return null;
    return [{ ...b, top: y0 + first, bottom: y0 + cut }, { ...b, top: y0 + cut, bottom: y0 + last + 1 }];
  }

  /**
   * @param {{detect: Function, read: Function}} engine  lib/ocr.js
   * @param {ImageData} img
   * @param {{baseModel: string, limit?: number, onScript?: (id: string) => void}} opt
   * @returns {Promise<Array<{left,top,right,bottom,chars: string[], pos: number[], score, script}>>}
   */
  async function readPage(engine, img, opt) {
    const boxes = await engine.detect(img, opt.limit);
    const first = await engine.read(img, opt.baseModel, boxes);
    const lines = boxes.map((b, i) => ({
      left: b.left, top: b.top, right: b.right, bottom: b.bottom,
      chars: first[i].text, pos: first[i].pos, score: first[i].score, script: 'base', settled: false,
    }));
    const usual = lines.map((l) => l.bottom - l.top).sort((a, b) => a - b)[lines.length >> 1];
    const stuck = lines.filter((l) => l.score < 0.9 && l.bottom - l.top > 1.35 * usual && l.right - l.left < 3 * (l.bottom - l.top))
      .map((line) => ({ line, parts: splitRuby(line, img) })).filter((x) => x.parts);
    if (stuck.length) {
      const got = await engine.read(img, opt.baseModel, stuck.flatMap((x) => x.parts));
      stuck.forEach(({ line, parts }, i) => {
        const low = got[2 * i + 1];
        if (low.score < line.score + 0.1 || !/[\u3400-\u9fff]/.test(low.text.join(''))) return;
        lines.splice(lines.indexOf(line), 1, ...parts.map((p, k) => ({ ...line, top: p.top, bottom: p.bottom, chars: got[2 * i + k].text, pos: got[2 * i + k].pos, score: got[2 * i + k].score })));
      });
    }
    const tried = new Set();
    while (tried.size < 3) {
      const votes = SCRIPTS.map(() => ({ weight: 0, lines: [] }));
      for (const l of lines) {
        const s = l.settled ? null : suspect(l);
        if (s) { votes[s.index].weight += s.weight; votes[s.index].lines.push(l); }
      }
      let pick = -1;
      votes.forEach((v, i) => { if (!tried.has(i) && v.weight >= ENOUGH && (pick < 0 || v.weight > votes[pick].weight)) pick = i; });
      if (pick < 0) break;
      tried.add(pick);
      const script = SCRIPTS[pick];
      if (opt.onScript) opt.onScript(script.id);
      // Đọc thử vài dòng rõ nhất; đúng loại chữ thì mới đọc lại cả ảnh
      const sample = votes[pick].lines.slice().sort((a, b) => b.right - b.left - (a.right - a.left)).slice(0, 4);
      const got = await engine.read(img, script.model, sample);
      const isOwn = (r) => count(r.text.join(''), script.own) > 0 && r.score >= 0.6;
      const sure = got.some((r) => isOwn(r) && count(r.text.join(''), script.own) >= 0.2 * count(r.text.join(''), LETTER));
      if (!sure && !script.wide) continue;
      // Chữ lạ có khi bị đọc thành toàn chữ số ("الأخبار" thành "4581"): dòng đọc không chắc cũng phải đọc lại
      const pool = sure ? lines.filter((l) => !l.settled && (l.score < 0.9 || /\p{L}/u.test(l.chars.join('')))) : votes[pick].lines;
      const rest = pool.filter((l) => !sample.includes(l));
      const more = await engine.read(img, script.model, rest);
      const all = [...sample.map((l, i) => [l, got[i]]), ...rest.map((l, i) => [l, more[i]])];
      // Cả màn hình cùng một loại chữ: từ toàn chữ cái giống chữ La-tinh ("Мама") cũng là loại chữ đó
      const mostly = all.filter(([, r]) => isOwn(r)).length >= 0.6 * all.length;
      for (const [line, r] of all) {
        if (!r.text.length) continue;
        // Mô hình "wide" (Nhật) đọc được mọi chữ Hán và La-tinh; mô hình khác chỉ đáng tin khi ra chữ riêng của nó
        if (script.wide ? r.score >= line.score - 0.03 : isOwn(r) && (r.score >= line.score - (mostly ? 0.15 : 0.02) || evidence(line.chars.join(''), line.score)[pick] > 0)) {
          apply(line, script, r);
        }
      }
    }
    return lines;
  }

  return { readPage, splitRuby, features, evidence, suspect, fromVisualOrder, fillDigits, SCRIPTS, ENOUGH };
});
