/* Quy tắc xử lý chữ đọc được từ ảnh: loại ký tự, tiếng Việt hay không, làm sạch, nhãn tên riêng.
 * Phần lớn lấy từ bản iOS/Android (TextPrep, LangRouting, UiLabels) để ba bản cho kết quả giống nhau. */
(function (root, make) {
  const api = make();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else (root.DMS = root.DMS || {}).text = api;
})(typeof self === 'undefined' ? globalThis : self, function () {
  'use strict';

  const test = (re) => (c) => re.test(c || '');
  const isHan = test(/^[\u3400-\u4dbf\u4e00-\u9fff]/);
  const isKana = test(/^[\u3040-\u30ff]/);
  const isHangul = test(/^[\uac00-\ud7af\u1100-\u11ff\u3130-\u318f]/);
  /** Kana, chữ Hán, hangul, dấu câu CJK và ký tự toàn độ rộng. */
  const isCjk = test(/^[\u3000-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af\uff00-\uffef]/);
  /** Các chữ viết không dùng dấu cách giữa từ (không gồm hangul). */
  const noSpace = test(/^[\u3000-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uff00-\uff9f]/);
  const isLetter = test(/^\p{L}/u);
  const isUpper = test(/^\p{Lu}/u);
  const isLower = test(/^\p{Ll}/u);
  const isDigit = test(/^\p{Nd}/u);
  const isLatin = test(/^[A-Za-z\u00aa\u00ba\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u02b8\u1e00-\u1eff]/);
  const isCyrillic = test(/^[\u0400-\u052f]/);
  const count = (s, f) => { let n = 0; for (const c of s) if (f(c)) n++; return n; };

  const trimStart = (s, set) => { let i = 0; while (i < s.length && set.includes(s[i])) i++; return s.slice(i); };
  const trimEnd = (s, set) => { let i = s.length; while (i > 0 && set.includes(s[i - 1])) i--; return s.slice(0, i); };

  /** Ngôn ngữ nhận chắc theo chữ viết, khi chữ Hán/kana/hangul chiếm ≥ 30% số chữ cái. */
  function scriptLanguage(text) {
    const letters = count(text, isLetter);
    if (!letters) return null;
    const kana = count(text, isKana);
    const han = count(text, isHan);
    if (kana && kana + han >= 0.3 * letters) return 'ja';
    if (count(text, isHangul) >= 0.3 * letters) return 'ko';
    if (han >= 0.3 * letters) return 'zh';
    return null;
  }

  /** Có nội dung đáng dịch: ít nhất 2 chữ cái liền nhau, hoặc một chữ Hán/kana/hangul. */
  function isTranslatable(text) {
    let run = 0;
    for (const c of text) {
      if (isLetter(c) && isCjk(c)) return true;
      run = isLetter(c) || (run && /^\p{M}/u.test(c)) ? run + 1 : 0;
      if (run >= 2) return true;
    }
    return false;
  }

  // ---- Tiếng Việt -------------------------------------------------------------------------------
  // Mô hình đọc chữ không có đủ chữ cái tiếng Việt ("Cảm ơn bạn" thành "Cåm on ban"), nên không thể hỏi Google đây
  // là tiếng gì. Nhận theo cấu trúc: mỗi từ tiếng Việt là đúng một âm tiết, và nhiều từ có dấu.
  const SYLLABLE = new RegExp('^(?:ngh|ng|nh|gh|gi|kh|ph|th|tr|ch|qu|[bcdghklmnprstvx])?'
    + '(?:ieu|yeu|oai|oay|oao|oeo|uay|uoi|uou|uya|uye|uyu|ai|ao|au|ay|eo|eu|ia|ie|iu|oa|oe|oi|oo|ua|ue|ui|uo|uu|uy|ye|[aeiouy])'
    + '(?:ng|nh|ch|[cmnpt])?$');
  const bare = (w) => w.toLowerCase().replace(/đ/g, 'd').normalize('NFD').replace(/\p{M}/gu, '');

  function vietnameseSigns(text) {
    const words = text.split(/[^\p{L}\p{M}\d]+/u).filter((w) => w && !/\d/.test(w) && isLatin(w));
    let valid = 0;
    let marked = 0;
    for (const w of words) {
      if (SYLLABLE.test(bare(w))) valid++;
      if (/[^\x00-\x7f]/.test(w)) marked++;
    }
    return { words: words.length, valid, marked };
  }

  /**
   * Đoạn nào đã là tiếng Việt. Đoạn ngắn không đủ dấu hiệu thì xét theo các đoạn khác trên cùng màn hình.
   * @param {string[]} texts
   * @returns {boolean[]}
   */
  function vietnamese(texts) {
    const signs = texts.map((t) => (count(t, isLatin) >= 0.7 * Math.max(1, count(t, isLetter)) ? vietnameseSigns(t) : null));
    const sure = signs.map((s) => !!s && s.words >= 3 && s.valid >= 0.7 * s.words && s.marked >= 0.25 * s.words);
    const yes = sure.filter(Boolean).length;
    const no = signs.filter((s, i) => s && !sure[i] && s.words >= 3 && s.valid < 0.6 * s.words).length;
    return signs.map((s, i) => {
      if (!s || !s.words) return false;
      if (sure[i]) return true;
      const all = s.valid === s.words;
      if (yes > no) {
        // Màn hình tiếng Việt: từ ngắn đúng dạng âm tiết là tiếng Việt, kể cả khi mất dấu
        return all || (s.marked > 0 && s.valid >= 0.5 * s.words);
      }
      if (yes) return all && s.marked > 0;
      return !no && all && s.marked > 0 && s.words >= 2;
    });
  }

  // ---- Làm sạch ---------------------------------------------------------------------------------
  const LAT_CYR = { a: 'а', c: 'с', e: 'е', o: 'о', p: 'р', x: 'х', y: 'у', k: 'к', A: 'А', B: 'В', C: 'С', E: 'Е', H: 'Н', K: 'К', M: 'М', O: 'О', P: 'Р', T: 'Т', X: 'Х', Y: 'У' };
  const CYR_LAT = Object.fromEntries(Object.entries(LAT_CYR).map(([a, b]) => [b, a]));

  /** Từ lẫn chữ La-tinh và Kirin trông giống nhau ("Пpивeт"): đổi về bộ chữ chiếm đa số trong từ. */
  function fixMixedScript(s) {
    if (!/[\u0400-\u04ff]/.test(s) || !/[A-Za-z]/.test(s)) return s;
    return s.replace(/\p{L}+/gu, (w) => {
      const cyr = count(w, test(/^[\u0400-\u04ff]/));
      const lat = count(w, test(/^[A-Za-z]/));
      if (!cyr || !lat) return w;
      const map = cyr >= lat ? LAT_CYR : CYR_LAT;
      const minor = cyr >= lat ? /^[A-Za-z]/ : /^[\u0400-\u04ff]/;
      if (![...w].every((c) => !minor.test(c) || map[c])) return w;
      return [...w].map((c) => map[c] || c).join('');
    });
  }

  /** Khoảng trắng giữa chữ Hán/kana là do máy đọc: "不 是" bị dịch thành "không, nó đấy". */
  function joinCjkSpaces(text) {
    let out = '';
    for (let i = 0; i < text.length; i++) {
      if (text[i] === ' ' && out && noSpace(out[out.length - 1])) {
        let j = i;
        while (text[j] === ' ') j++;
        if (j < text.length && noSpace(text[j])) { i = j - 1; continue; }
      }
      out += text[i];
    }
    return out;
  }

  /** Bỏ dấu đóng ngoặc không có dấu mở đứng sau một từ: "ПРЯМО).ПЕРЕД" thành "ПРЯМО ПЕРЕД". Giữ "1)" và ":)". */
  function dropUnbalancedClosers(s) {
    let out = '';
    let depth = 0;
    for (let i = 0; i < s.length; i++) {
      const c = s[i];
      if ('([{'.includes(c)) { depth++; out += c; continue; }
      if (!')]}'.includes(c)) { out += c; continue; }
      if (depth > 0) { depth--; out += c; continue; }
      if (!/\p{L}{2}$/u.test(out)) { out += c; continue; }
      if (/^[.,;:]\p{L}/u.test(s.slice(i + 1))) { out += ' '; i++; } else if (isLetter(s[i + 1])) out += ' ';
    }
    return out;
  }

  function clean(text) {
    let s = joinCjkSpaces(fixMixedScript(text));
    s = s.replace(/(\p{L})\s+[©®™]+\s+(?=\p{L})/gu, '$1 ');
    s = s.replace(/(\p{L})[/|\\`)\]}]*[/|\\`][/|\\`)\]}]*\d*(?=\s|$)/gu, '$1');
    // Hình trang trí cạnh chữ bị đọc thành số dính vào từ: "сопернице и720"
    s = s.replace(/(^|\s)([а-яё]+)\d+(?=\s|$)/gu, '$1$2');
    return dropUnbalancedClosers(s).replace(/[ \t]{2,}/g, ' ').trim();
  }

  // ---- Chữ IN HOA -------------------------------------------------------------------------------
  /** Đoạn viết IN HOA toàn bộ, từ 2 từ: máy dịch kém hơn chữ thường (coi như viết tắt, tên riêng). */
  function isAllCaps(text) {
    const up = count(text, isUpper);
    const low = count(text, isLower);
    if (up + low < 6 || up < 0.9 * (up + low)) return false;
    return text.split(/\s+/).filter((w) => count(w, isLetter) >= 2).length >= 2;
  }

  /** "ОНА ПОЗВОНИЛА. ПЕРЕД СВАДЬБОЙ" thành "Она позвонила. Перед свадьбой". */
  function toSentenceCase(text) {
    return text.toLowerCase().replace(/(^|[.!?…]\s+|\n)([^\p{L}]*)(\p{L})/gu, (m, a, b, c) => a + b + c.toUpperCase());
  }

  /** Từ viết hoa sai kiểu máy đọc: "SOciaux" thành "sociaux" giữa câu, "Sociaux" đầu câu. */
  function fixOcrCase(text) {
    return text.replace(/(^|[^\p{L}])(\p{Lu})(\p{Lu})(\p{Ll}{2,})(?!\p{L})/gu, (m, pre, a, b, rest, at) => {
      const before = trimEnd(text.slice(0, at + pre.length), '"\'”’»)]—–- ');
      const start = !before || '.!?…:;。！？'.includes(before[before.length - 1]);
      return pre + (start ? a : a.toLowerCase()) + b.toLowerCase() + rest;
    });
  }

  // ---- Nhãn tên riêng ---------------------------------------------------------------------------
  const NAMES = new Set(['shorts', 'reels', 'messenger', 'youtube', 'facebook', 'instagram', 'tiktok', 'zalo',
    'telegram', 'whatsapp', 'gmail', 'google', 'safari', 'chrome', 'wifi', 'wi-fi', 'bluetooth', 'iphone', 'ipad']);

  /**
   * Nhãn là tên ứng dụng/tính năng ("Shorts" bị dịch thành "quần short"): giữ nguyên.
   * Một từ viết hoa nằm trong hàng nhãn mà các nhãn khác đã là tiếng Việt cũng là tên riêng.
   * @param {{text: string, top: number, bottom: number, lines: number, target: boolean}[]} items
   */
  function keepLabels(items) {
    const name = (t) => /^[A-Z][A-Za-z0-9+.'’-]{2,13}$/.test(t);
    const sameRow = (a, b) => {
      const ha = a.bottom - a.top;
      const hb = b.bottom - b.top;
      return Math.max(ha, hb) <= 1.7 * Math.min(ha, hb)
        && Math.abs(a.top + a.bottom - b.top - b.bottom) <= Math.max(ha, hb);
    };
    return items.map((it, i) => {
      const t = it.text.trim();
      if (it.target || it.lines !== 1) return false;
      if (isUpper(t) && NAMES.has(t.toLowerCase())) return true;
      if (!name(t)) return false;
      const row = items.filter((o, j) => j !== i && o.lines === 1 && sameRow(it, o));
      const target = row.filter((o) => o.target && o.text.trim().split(/\s+/).length <= 3).length;
      return target >= 2 && !row.some((o) => !o.target && !name(o.text.trim()) && count(o.text, isLetter));
    });
  }

  /** Giống nhau nếu chỉ khác hoa/thường, dấu câu, khoảng trắng. */
  function sameText(a, b) {
    const norm = (s) => s.toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');
    return norm(a) === norm(b);
  }

  return { isHan, isKana, isHangul, isCjk, isLetter, isUpper, isLower, isDigit, isLatin, isCyrillic, noSpace, count, trimStart, trimEnd,
    scriptLanguage, isTranslatable, vietnameseSigns, vietnamese, fixMixedScript, joinCjkSpaces, dropUnbalancedClosers, clean,
    isAllCaps, toSentenceCase, fixOcrCase, keepLabels, sameText };
});
