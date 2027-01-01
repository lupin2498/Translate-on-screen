/* Dịch các khối chữ sang tiếng Việt bằng Google Dịch miễn phí: chọn khối cần dịch, gửi đi, nhận lại. */
(function (root, make) {
  const node = typeof module === 'object' && module.exports;
  const api = make(node ? require('./text.js') : root.DMS.text);
  if (node) module.exports = api;
  else root.DMS.translate = api;
})(typeof self === 'undefined' ? globalThis : self, function (T) {
  'use strict';

  const ENDPOINT = 'https://translate.googleapis.com/translate_a/t?client=gtx&tl=vi&sl=';
  const BATCH_LINES = 100;
  const BATCH_CHARS = 4000;

  /**
   * Nhãn nút mà Google dịch sai khi đứng một mình ("Save" thành "Cứu", "Post" thành "Bưu kiện").
   * Chỉ dùng khi cả khối chữ đúng bằng nhãn và màn hình là tiếng Anh.
   */
  const LABELS = {
    back: 'Quay lại', save: 'Lưu', cancel: 'Hủy', ok: 'OK', edit: 'Chỉnh sửa', delete: 'Xóa', follow: 'Theo dõi', following: 'Đang theo dõi',
    like: 'Thích', reply: 'Trả lời', block: 'Chặn', post: 'Đăng', posts: 'Bài viết', stories: 'Tin', live: 'Trực tiếp', feed: 'Bảng tin',
    more: 'Thêm', skip: 'Bỏ qua', refresh: 'Làm mới', email: 'Email', cart: 'Giỏ hàng', sale: 'Giảm giá', sort: 'Sắp xếp', subscribe: 'Đăng ký',
    get: 'Nhận', premium: 'Premium', on: 'Bật', off: 'Tắt', yes: 'Có', no: 'Không', decline: 'Từ chối', submit: 'Gửi', reset: 'Đặt lại', select: 'Chọn',
    snooze: 'Báo lại', attach: 'Đính kèm', theme: 'Giao diện', light: 'Sáng', dark: 'Tối', about: 'Giới thiệu', help: 'Trợ giúp', support: 'Hỗ trợ',
    feedback: 'Phản hồi', privacy: 'Quyền riêng tư', security: 'Bảo mật', general: 'Chung', display: 'Hiển thị', battery: 'Pin', storage: 'Bộ nhớ',
    level: 'Cấp độ', coins: 'Xu', gems: 'Đá quý', claim: 'Nhận', collect: 'Nhận', battle: 'Chiến đấu', resume: 'Tiếp tục', quit: 'Thoát', create: 'Tạo',
    add: 'Thêm', remove: 'Gỡ bỏ', recommended: 'Đề xuất', 'not now': 'Để sau', 'maybe later': 'Để sau', dismiss: 'Bỏ qua', forward: 'Chuyển tiếp',
    pay: 'Thanh toán', balance: 'Số dư', wallet: 'Ví', stop: 'Dừng', mode: 'Chế độ', discover: 'Khám phá',
  };

  /** Một từ La-tinh lẻ ra ngôn ngữ ngoài các tiếng này thì gần như chắc là chữ đọc sai ("Lưu" mờ thành "uru", tiếng Igbo). */
  const COMMON = new Set('en fr de es pt it nl pl cs sk ro hu tr id ms tl sv da no nb fi hr sl et lv lt ca la'.split(' '));

  const letters = (t) => T.count(t, T.isLetter);
  const family = (t) => {
    const n = Math.max(1, letters(t));
    // "YouTube で見る" phần lớn là chữ La-tinh nhưng vẫn là tiếng Nhật
    if (T.count(t, (c) => T.isLetter(c) && T.isCjk(c))) return 'other';
    if (T.count(t, T.isLatin) >= 0.7 * n) return 'latin';
    if (T.count(t, T.isCyrillic) >= 0.6 * n) return 'cyrillic';
    return 'other';
  };
  /** Tên tài khoản, địa chỉ web, email: giữ nguyên. */
  const isHandle = (t) => /^(?:@\S+|\S+@\S+\.\w+|(?:https?:\/\/|www\.)\S+|[\w-]+(?:\.[\w-]+)+(?:\/\S*)?)$/i.test(t.trim());

  const upperFirst = (t) => t.replace(/[^\s"'“”‘’«»(\[#@]/, (c) => c.toUpperCase());
  /** Chữ gốc không phân biệt hoa thường (Hán, Hàn, Thái…): Google lúc trả "KHÔNG", lúc "sai"; đưa về kiểu viết câu. */
  const asSentence = (t) => upperFirst(!T.count(t, T.isLower) && T.count(t, T.isUpper) > 1 && /[^\x00-\x7f]/.test(t) ? t.toLowerCase() : t);

  class TranslateError extends Error {}

  /** Gửi một lô, trả về [{text, lang}]. Google nhận ngôn ngữ riêng cho từng dòng khi sl=auto. */
  async function send(lines, sl, net) {
    // POST dạng form: trình duyệt không phải hỏi trước (preflight), và không bị giới hạn độ dài địa chỉ
    const body = new URLSearchParams();
    for (const t of lines) body.append('q', t);
    for (let attempt = 0; ; attempt++) {
      let res;
      try {
        res = await net.fetch(ENDPOINT + encodeURIComponent(sl), { method: 'POST', body });
      } catch (e) {
        // Khi tạm chặn, Google chuyển sang trang xác minh không có CORS nên fetch cũng báo lỗi mạng
        throw new TranslateError(net.offline()
          ? 'Không có mạng, chưa dịch được.'
          : 'Không kết nối được Google Dịch. Kiểm tra mạng; nếu vừa dịch nhiều, đợi vài phút rồi thử lại.');
      }
      if (res.ok) {
        const json = await res.json().catch(() => null);
        const out = Array.isArray(json) ? json.map((x) => (Array.isArray(x) ? { text: x[0], lang: String(x[1] || sl) } : { text: x, lang: sl })) : [];
        if (out.length !== lines.length || out.some((x) => typeof x.text !== 'string')) throw new TranslateError('Google Dịch trả về dữ liệu không hợp lệ.');
        return out;
      }
      if (attempt >= 2 || !(res.status === 429 || res.status >= 500)) {
        throw new TranslateError(res.status === 429 ? 'Google Dịch đang giới hạn lượt dịch. Đợi vài phút rồi thử lại.' : `Google Dịch báo lỗi HTTP ${res.status}.`);
      }
      await net.wait(700 * (attempt + 1));
    }
  }

  /** Dịch nhiều dòng, mỗi dòng có ngôn ngữ nguồn riêng; các lô chạy song song. */
  async function request(items, net) {
    const jobs = [];
    const open = new Map();
    items.forEach((it, i) => {
      let b = open.get(it.sl);
      if (!b || b.index.length >= BATCH_LINES || b.chars + it.text.length > BATCH_CHARS) {
        b = { sl: it.sl, index: [], chars: 0 };
        open.set(it.sl, b);
        jobs.push(b);
      }
      b.index.push(i);
      b.chars += it.text.length;
    });
    const out = new Array(items.length);
    await Promise.all(jobs.map(async (b) => {
      const r = await send(b.index.map((i) => items[i].text), b.sl, net);
      b.index.forEach((i, k) => { out[i] = r[k]; });
    }));
    return out;
  }

  const baseLang = (l) => l.toLowerCase().split('-')[0];

  /**
   * Dịch các khối chữ của một ảnh.
   * @param {Array} blocks  kết quả của layout.blocks
   * @returns {Promise<Array>} các khối có bản dịch khác bản gốc, thêm `translated` và `lang`
   */
  async function translatePage(blocks, options = {}) {
    const net = {
      fetch: options.fetch || ((...a) => fetch(...a)),
      offline: options.offline || (() => typeof navigator !== 'undefined' && navigator.onLine === false),
      wait: options.wait || ((ms) => new Promise((r) => setTimeout(r, ms))),
    };
    const texts = blocks.map((b) => b.text);
    const vi = T.vietnamese(texts);
    const names = T.keepLabels(blocks.map((b, i) => ({ text: b.text, top: b.top, bottom: b.bottom, lines: b.lines, target: vi[i] })));
    const kana = texts.some((t) => T.scriptLanguage(t) === 'ja');
    const han = texts.some((t) => T.scriptLanguage(t));
    const todo = [];
    blocks.forEach((b, i) => {
      if (vi[i] || names[i] || isHandle(b.text)) return;
      const caps = T.isAllCaps(b.text);
      // Nhãn toàn chữ Hán trên màn hình tiếng Nhật ("設定") cũng là tiếng Nhật
      const sl = kana && T.scriptLanguage(b.text) === 'zh' ? 'ja' : 'auto';
      todo.push({ i, caps, sl, text: caps ? T.toSentenceCase(b.text) : b.text, family: family(b.text) });
    });
    if (!todo.length) return [];
    const got = await request(todo, net);

    // Từ đứng một mình dễ bị nhận nhầm ngôn ngữ ("Chat" là tiếng Pháp): lấy theo ngôn ngữ chung của màn hình
    const again = [];
    for (const f of ['latin', 'cyrillic']) {
      const votes = new Map();
      let sum = 0;
      todo.forEach((t, k) => {
        if (t.family !== f || t.sl !== 'auto') return;
        const weight = Math.min(60, letters(t.text));
        sum += weight;
        votes.set(got[k].lang, (votes.get(got[k].lang) || 0) + weight);
      });
      const [main, weight] = [...votes].sort((a, b) => b[1] - a[1])[0] || [];
      if (!main || weight < 0.6 * sum) continue;
      todo.forEach((t, k) => {
        const short = t.text.split(/\s+/).length <= 3 && letters(t.text) <= 24;
        if (t.family === f && t.sl === 'auto' && short && got[k].lang !== main) again.push({ k, text: t.text, sl: main });
      });
    }
    if (again.length) {
      const second = await request(again, net).catch(() => null);
      if (second) again.forEach((a, n) => { got[a.k] = second[n]; });
    }

    const out = [];
    const mainLang = new Map();
    todo.forEach((t, k) => mainLang.set(got[k].lang, (mainLang.get(got[k].lang) || 0) + letters(t.text)));
    todo.forEach((t, k) => {
      const b = blocks[t.i];
      const lang = got[k].lang;
      const lone = t.family === 'latin' && !/\s/.test(b.text.trim()) && letters(b.text) <= 6;
      if (lone && !COMMON.has(baseLang(lang)) && mainLang.get(lang) <= 6) return;
      let text = got[k].text.trim();
      if (baseLang(lang) === 'vi') return;
      // Phiên âm La-tinh của chữ Hán/kana có sẵn trên màn hình: bản gốc đã được dịch rồi
      if (han && t.family === 'latin' && /^(?:zh|ja)$/.test(baseLang(lang))) return;
      const label = b.lines === 1 && baseLang(lang) === 'en' && LABELS[b.text.trim().toLowerCase()];
      if (label) text = T.isUpper(b.text.trim()[1]) && b.text.trim().length > 2 ? label.toUpperCase() : label;
      else if (t.caps) text = text.toUpperCase();
      else if (!T.count(b.text, (c) => c.toLowerCase() !== c.toUpperCase())) text = asSentence(text);
      // Nhãn viết hoa chữ đầu thì bản dịch cũng vậy ("Plans" thành "kế hoạch")
      else if (T.isUpper(b.text.trim()[0]) && T.isLower(text[0])) text = text[0].toUpperCase() + text.slice(1);
      if (!text || T.sameText(text, b.text)) return;
      out.push({ ...b, translated: text, lang });
    });
    return out;
  }

  return { translatePage, request, isHandle, TranslateError, LABELS, ENDPOINT };
});
