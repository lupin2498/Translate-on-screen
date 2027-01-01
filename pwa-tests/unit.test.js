/* Kiểm thử phần không cần trình duyệt: node --test pwa-tests/unit.test.js */
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const lib = path.join(__dirname, '../pwa/lib');
const link = require(path.join(lib, 'link.js'));
const text = require(path.join(lib, 'text.js'));
const layout = require(path.join(lib, 'layout.js'));
const recognize = require(path.join(lib, 'recognize.js'));
const translate = require(path.join(lib, 'translate.js'));

// ---- Ảnh trong link -------------------------------------------------------------------------------
const jpeg = fs.readFileSync(path.join(__dirname, 'samples/vi_app.jpg'));
const b64 = jpeg.toString('base64');
const same = (r) => { assert.equal(r.type, 'image/jpeg'); assert.equal(r.truncated, false); assert.ok(Buffer.from(r.bytes).equals(jpeg)); };

test('link: ảnh Base64 sau dấu #', () => {
  same(link.parse('#' + b64));
  same(link.parse('#' + encodeURIComponent(b64)));
  same(link.parse('#data:image/jpeg;base64,' + b64));
  same(link.parse('#img=' + b64));
  same(link.parse('#' + b64.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')));
  same(link.parse('#' + b64.replace(/(.{76})/g, '$1\r\n')));
  same(link.parse('#' + b64.replace(/(.{76})/g, '$1%0D%0A')));
});

test('link: không có ảnh, ảnh cắt cụt, dữ liệu lạ', () => {
  assert.equal(link.parse(''), null);
  assert.equal(link.parse('#'), null);
  assert.equal(link.parse('#iphone'), null);
  assert.deepEqual(link.parse('#' + b64.slice(0, 76)), { error: 'cut' });
  assert.equal(link.parse('#' + b64.slice(0, 20000)).truncated, true);
  assert.deepEqual(link.parse('#' + 'abcd'.repeat(200)), { error: 'format' });
  assert.deepEqual(link.parse('#' + 'xin chào '.repeat(60)), { error: 'format' });
  for (const k of ['cut', 'format']) assert.ok(link.MESSAGES[k].length > 20);
});

// ---- Quy tắc chữ ----------------------------------------------------------------------------------
test('nhận ra tiếng Việt, kể cả khi máy đọc mất dấu', () => {
  const vi = ['Cảm ơn bạn đã liên hệ với chúng tôi', 'Không cän', 'Cåm on ban', 'Bạn có thể đổi ngôn ngữ', 'Pin'];
  assert.deepEqual(text.vietnamese(vi), [true, true, true, true, true]);
  const other = ['Scientists find a new way to cool buildings', 'Où est la gare la plus proche ?', 'Öffnungszeiten', 'Read more', 'El desayuno está incluido en el precio'];
  assert.deepEqual(text.vietnamese(other), other.map(() => false));
});

test('làm sạch chữ đọc được', () => {
  assert.equal(text.clean('不 是'), '不是');
  assert.equal(text.clean('ПРЯМО).ПЕРЕД'), 'ПРЯМО ПЕРЕД');
  assert.equal(text.clean('сопернице и720'), 'сопернице и');
  assert.equal(text.clean('1) Xin chào :)'), '1) Xin chào :)');
  assert.equal(text.toSentenceCase('ОНА ПОЗВОНИЛА. ПЕРЕД СВАДЬБОЙ'), 'Она позвонила. Перед свадьбой');
});

test('hệ chữ: số, giờ và dấu câu không bị coi là chữ lạ', () => {
  for (const s of ['9:41', '100%', '1,284 comments · Share · Save', 'WORLD NEWS · 5 MIN READ']) {
    assert.equal(recognize.suspect({ chars: [...s], score: 0.97 }), null, s);
  }
});

// ---- Ghép dòng và chỗ đặt bản dịch ------------------------------------------------------------------
const W = 828;
function picture(h, paint = []) {
  const img = { width: W, height: h, data: new Uint8ClampedArray(W * h * 4).fill(255) };
  for (const [l, t, r, b, c] of paint) for (let y = t; y < b; y++) for (let x = l; x < r; x++) img.data.set(c, 4 * (y * W + x));
  return img;
}
const line = (left, top, width, height, s) => ({ left, top, right: left + width, bottom: top + height, chars: [...s], pos: [...s].map((_, i) => (i + 0.5) / s.length), score: 0.99, script: 'base', settled: false });
/** Chữ rộng trung bình 0,52 cỡ chữ. */
const wrap = (s, size, width) => {
  const lines = [];
  let cur = '';
  for (const w of s.split(' ')) { const n = cur ? cur + ' ' + w : w; if (n.length * size * 0.52 <= width || !cur) cur = n; else { lines.push(cur); cur = w; } }
  if (cur) lines.push(cur);
  return { lines, width: Math.max(...lines.map((l) => l.length * size * 0.52)) };
};

test('các dòng của một đoạn được ghép lại, tiêu đề và đoạn kế bên thì không', () => {
  const img = picture(600);
  const blocks = layout.blocks([
    line(40, 40, 600, 60, 'Scientists find a new way'),
    line(40, 130, 700, 38, 'Researchers at a university laboratory have'),
    line(40, 178, 690, 38, 'created a thin film that reflects almost'),
    line(40, 226, 300, 38, 'all of the sunlight.'),
    line(40, 320, 700, 38, 'The team tested the material on the roof'),
  ], img);
  assert.deepEqual(blocks.map((b) => b.lines), [1, 3, 1]);
  assert.equal(blocks[1].text, 'Researchers at a university laboratory have created a thin film that reflects almost all of the sunlight.');
});

test('bản dịch không tràn khung, không đè lên chữ khác, không ra khỏi ảnh', () => {
  // Danh sách cài đặt: nhãn ngắn bên trái, công tắc bên phải (vùng màu), đường kẻ giữa các hàng
  const paint = [];
  const items = [];
  const blockers = [];
  for (let i = 0; i < 8; i++) {
    const top = 40 + i * 110;
    paint.push([0, top + 90, W, top + 92, [220, 220, 220, 255]], [700, top, 790, top + 44, [52, 199, 89, 255]]);
    items.push({ left: 42, top, right: 42 + 120 + 20 * i, bottom: top + 42, lines: 1, lineHeight: 42, text: '设置', script: 'base', translated: 'Bản dịch tiếng Việt '.repeat(1 + (i % 4)).trim() });
  }
  blockers.push({ left: 400, top: 260, right: 640, bottom: 302 });
  const img = picture(960, paint);
  const out = layout.place(items, img, wrap, blockers);
  const hit = (a, b) => Math.min(a.right, b.right) - Math.max(a.left, b.left) > 1 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 1;
  out.forEach((f, i) => {
    assert.ok(f.left >= 0 && f.top >= 0 && f.right <= W && f.bottom <= 960, `hàng ${i} ra ngoài ảnh`);
    assert.ok(f.left <= items[i].left && f.right >= items[i].right && f.top <= items[i].top && f.bottom >= items[i].bottom, `hàng ${i} không che hết chữ gốc`);
    assert.ok(f.lines.length * f.size <= f.bottom - f.top + 1, `hàng ${i} tràn khung`);
    assert.ok(f.right <= 700, `hàng ${i} đè lên công tắc`);
    assert.ok(f.size >= 12, `hàng ${i} chữ quá nhỏ: ${f.size}`);
    blockers.forEach((b) => assert.ok(!hit(f, b), `hàng ${i} đè lên chữ không dịch`));
    out.forEach((g, j) => assert.ok(i === j || !hit(f, g), `hàng ${i} đè hàng ${j}`));
  });
});

test('nền trắng của ảnh JPEG không bị ngả xám, chữ xám nhạt vẫn giữ màu', () => {
  const img = picture(100);
  for (let i = 0; i < W * 100; i += 7) img.data.set([250, 250, 250, 255], 4 * i);
  assert.deepEqual(layout.regionStyle(img, { left: 50, top: 20, right: 300, bottom: 60 }).color, [255, 255, 255]);
  assert.deepEqual(layout.textColor([136, 136, 136], [236, 236, 236]), [136, 136, 136]);
  assert.deepEqual(layout.textColor([250, 250, 250], [236, 236, 236]), [20, 20, 20]);
});

// ---- Dịch -----------------------------------------------------------------------------------------
const block = (t, i = 0, more = {}) => ({ text: t, left: 0, right: 100, top: i * 60, bottom: i * 60 + 40, lines: 1, lineHeight: 40, script: 'base', ...more });
/** Google giả: trả lời theo bảng [câu] → [bản dịch, ngôn ngữ]. */
function google(table, log = []) {
  return async (url, { body }) => {
    const sl = new URL(url).searchParams.get('sl');
    const q = body.getAll('q');
    log.push({ sl, q });
    const rows = q.map((t) => { const r = table[`${sl}:${t}`] || table[t]; if (!r) throw new Error('thiếu câu: ' + t); return sl === 'auto' ? r : r[0]; });
    return { ok: true, status: 200, json: async () => rows };
  };
}

test('dịch: bỏ qua tiếng Việt, tên tài khoản; nhãn nút có bản dịch đúng', async () => {
  const log = [];
  const table = { 'How are you today my friend?': ['Hôm nay bạn thế nào?', 'en'], Save: ['Cứu', 'en'], Plans: ['kế hoạch', 'en'] };
  const out = await translate.translatePage(['How are you today my friend?', 'Save', 'Plans', '@travel.stories', 'https://example.com/a'].map((t, i) => block(t, i)), { fetch: google(table, log) });
  assert.deepEqual(out.map((b) => b.translated), ['Hôm nay bạn thế nào?', 'Lưu', 'Kế hoạch']);
  assert.deepEqual(log.map((l) => l.q.length), [3]);
  const none = await translate.translatePage([block('Cảm ơn bạn đã liên hệ')], { fetch: () => assert.fail('không được gọi mạng') });
  assert.deepEqual(none, []);
});

test('dịch: từ ngắn bị nhận nhầm tiếng được hỏi lại theo tiếng chung của màn hình', async () => {
  const log = [];
  const table = { 'The meeting starts at three in the afternoon': ['Cuộc họp bắt đầu lúc ba giờ chiều', 'en'], 'auto:Chat': ['Con mèo', 'fr'], 'en:Chat': ['Trò chuyện', 'en'] };
  const out = await translate.translatePage([block('The meeting starts at three in the afternoon'), block('Chat', 1)], { fetch: google(table, log) });
  assert.equal(out[1].translated, 'Trò chuyện');
  assert.deepEqual(log.map((l) => l.sl), ['auto', 'en']);
});

test('dịch: chữ IN HOA, chữ không có hoa thường, phiên âm, từ rác', async () => {
  const table = {
    'He waited 20 years for this moment': ['Anh đã chờ đợi 20 năm cho khoảnh khắc này', 'en'],
    不是: ['KHÔNG', 'zh-CN'], 不對: ['sai', 'en'], 'nǐ hǎo ma': ['bạn có khỏe không', 'zh-CN'], 'auto:uru': ['giá trị', 'ig'], 'en:uru': ['uru', 'en'],
  };
  const out = await translate.translatePage(['HE WAITED 20 YEARS FOR THIS MOMENT', '不是', '不對', 'nǐ hǎo ma', 'uru'].map((t, i) => block(t, i)), { fetch: google(table) });
  assert.deepEqual(out.map((b) => b.translated), ['ANH ĐÃ CHỜ ĐỢI 20 NĂM CHO KHOẢNH KHẮC NÀY', 'Không', 'Sai']);
});

test('dịch: quá tải thì thử lại 3 lần, lỗi khác báo ngay', async () => {
  let n = 0;
  const wait = async () => {};
  const busy = async () => { n++; return { ok: false, status: 429 }; };
  await assert.rejects(translate.translatePage([block('Good morning everyone')], { fetch: busy, wait }), /giới hạn/);
  assert.equal(n, 3);
  n = 0;
  await assert.rejects(translate.translatePage([block('Good morning everyone')], { fetch: async () => { n++; return { ok: false, status: 400 }; }, wait }), /HTTP 400/);
  assert.equal(n, 1);
  await assert.rejects(translate.translatePage([block('Good morning everyone')], { fetch: async () => { throw new TypeError('x'); }, wait, offline: () => true }), /Không có mạng/);
  await assert.rejects(translate.translatePage([block('Good morning everyone')], { fetch: async () => ({ ok: true, status: 200, json: async () => ({}) }), wait }), /không hợp lệ/);
});
