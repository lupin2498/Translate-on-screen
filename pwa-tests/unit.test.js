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
  for (const k of ['empty', 'cut', 'format']) assert.ok(link.MESSAGES[k].length > 20);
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

test('tiếng Ả Rập: đọc đúng chiều và không mất chữ số', () => {
  // "قبل 3 ساعات" theo thứ tự nhìn từ trái sang phải; mô hình Ả Rập bỏ trống chỗ số 3, lần đọc đầu thấy số 3 nhưng đọc sai chữ
  const seen = [...'تاعاس'];
  const own = { text: [...seen, ' ', ...'لبق'], pos: [0.05, 0.1, 0.15, 0.2, 0.25, 0.5, 0.75, 0.8, 0.85] };
  const line = { left: 0, top: 0, right: 200, bottom: 40, chars: [...'w 3 5'], pos: [0.1, 0.3, 0.5, 0.7, 0.8] };
  const full = recognize.fillDigits(own, line);
  assert.equal(recognize.fromVisualOrder(full.text, full.pos).chars.join('').replace(/ +/g, ' '), 'قبل 3 ساعات');
  const none = recognize.fillDigits(own, { ...line, chars: [...'4581'], pos: [0.1, 0.2, 0.78, 0.85] });
  assert.deepEqual(none.text, own.text);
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

test('màu chữ: phụ đề trắng viền đen ra màu trắng, chữ màu trên nền trắng giữ nguyên màu', () => {
  const box = { left: 0, top: 0, right: 200, bottom: 30 };
  const strokes = (outer, inner) => Array.from({ length: 12 }, (_, i) => [[8 + 16 * i, 4, 16 + 16 * i, 26, outer], [11 + 16 * i, 7, 14 + 16 * i, 23, inner]]).flat();
  const video = picture(30, [[0, 0, W, 30, [70, 100, 120, 255]], ...strokes([0, 0, 0, 255], [255, 255, 255, 255])]);
  assert.deepEqual(layout.inkColor(video, box, [70, 100, 120]), [255, 255, 255]);
  const note = picture(30, strokes([170, 140, 180, 255], [105, 26, 134, 255]).concat(strokes([105, 26, 134, 255], [105, 26, 134, 255])));
  assert.deepEqual(layout.inkColor(note, box, [255, 255, 255]), [105, 26, 134]);
});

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

const hit = (a, b) => Math.min(a.right, b.right) - Math.max(a.left, b.left) > 1 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 1;
const item = (left, top, width, height, translated, more = {}) => ({ left, top, right: left + width, bottom: top + height, lines: 1, lineHeight: height, text: '字', script: 'base', translated, ...more });

test('hai bản dịch cạnh nhau cùng cần chỗ thì chia nhau khoảng trống, không đè lên nhau', () => {
  // Hàng thẻ lọc của trang bán hàng: 综合 销量 价格 筛选
  const items = [item(26, 231, 72, 45, 'Toàn diện'), item(261, 233, 72, 43, 'Doanh số bán hàng'), item(495, 231, 71, 45, 'Giá'), item(729, 232, 73, 42, 'Lọc')];
  const out = layout.place(items, picture(900), wrap);
  out.forEach((f, i) => out.forEach((g, j) => assert.ok(i === j || !hit(f, g), `${items[i].translated} đè ${items[j].translated}`)));
  out.forEach((f, i) => assert.ok(f.lines.length * f.size <= f.bottom - f.top + 1 && f.size >= 14, `${items[i].translated}: cỡ ${f.size}`));
});

test('chữ ở mép phải nới sang trái, chữ trong thẻ không tràn ra ngoài thẻ', () => {
  const value = layout.place([item(700, 40, 80, 42, 'Nhà của một người')], picture(900, [[790, 0, 828, 120, [0, 0, 0, 255]]]), wrap)[0];
  assert.equal(value.lines.length, 1);
  assert.equal(value.align, 'right');
  assert.ok(value.right <= 790);
  // Thẻ trắng trên nền xám rất nhạt (#f4f4f4): mép thẻ vẫn là ranh giới
  const grey = [244, 244, 244, 255];
  const card = layout.place([item(30, 40, 180, 30, 'Giảm 30 khi mua trên 200 và miễn phí vận chuyển')], picture(900, [[385, 0, 828, 200, grey]]), wrap)[0];
  assert.ok(card.right > 300 && card.right <= 385, `mép phải ${card.right}`);
});

test('chữ gốc căn giữa thì bản dịch căn giữa, chữ gốc thẳng lề trái thì bản dịch thẳng lề trái', () => {
  const align = (...lines) => layout.blocks(lines, picture(600)).map((b) => b.align);
  // Bóng thoại lệch sang trái màn hình, hộp thoại thẳng lề, hai dòng dài bằng nhau
  assert.deepEqual(align(line(170, 40, 210, 38, 'Do you really not'), line(120, 88, 310, 38, 'remember who I am after all')), ['center']);
  assert.deepEqual(align(line(76, 40, 640, 38, 'The old wizard needs three red mushrooms from'), line(76, 88, 420, 38, 'the forest before sunset')), ['left']);
  assert.deepEqual(align(line(90, 40, 640, 38, 'The old wizard needs three red mushrooms from'), line(92, 88, 638, 38, 'the forest before sunset and a broken old sword')), [null]);
  // Chữ Ả Rập thẳng lề phải, dù cả đoạn nằm gần giữa màn hình
  const arabic = (...at) => ({ ...line(...at), script: 'arabic' });
  const news = [arabic(76, 40, 710, 38, 'قال الباحثون إن المادة الجديدة تعكس ضوء الشمس'), arabic(262, 88, 524, 38, 'وتقلل من استهلاك الكهرباء في الصيف')];
  assert.deepEqual(align(...news), ['right']);
  assert.deepEqual(align(arabic(170, 40, 460, 38, 'قال الباحثون إن المادة'), arabic(250, 88, 300, 38, 'تعكس ضوء الشمس')), ['center']);
  const [said, when] = layout.place([item(76, 40, 710, 86, 'Các nhà nghiên cứu cho biết', { lines: 2, script: 'arabic', align: 'right' }), item(90, 140, 696, 38, 'Ba giờ trước', { script: 'arabic' })], picture(900), wrap);
  assert.deepEqual([said.align, when.align], ['right', 'right']);
  // Bình luận tình cờ nằm gần giữa màn hình nhưng thẳng lề với dòng trên; nút bấm nằm đúng giữa màn hình
  const comment = layout.place([item(154, 637, 389, 33, 'Đây là đâu?'), item(151, 678, 480, 37, 'Công viên Tương Sơn, vé vào cửa chỉ có mười tệ thôi')], picture(900), wrap)[1];
  assert.equal(comment.align, 'left');
  assert.equal(comment.lines.length, 1);
  const button = layout.place([item(300, 400, 228, 40, 'TIẾP TỤC'), item(292, 500, 246, 40, 'XEM QUẢNG CÁO')], picture(900), wrap)[1];
  assert.equal(button.align, 'center');
});

test('giá in to và số lượt mua in nhỏ sát nhau được tách ra, số không dính vào nhau', () => {
  // "¥59.90" cao 29, "1万+人付款" cao 20, cùng chân chữ
  const glyphs = [...'59.90'].map((c, i) => [60 + 20 * i, c === '.' ? 33 : 9, 74 + 20 * i, 38, [255, 80, 0, 255]])
    .concat([...'1万人付款'].map((c, i) => [172 + 24 * i, 18, 190 + 24 * i, 38, [150, 150, 150, 255]]));
  const row = { ...line(50, 0, 250, 48, '59.901万人付款') };
  const centres = [67, 87, 107, 127, 147, 181, 205, 229, 253, 277];
  row.pos = centres.map((x) => (x - 50) / 250);
  const img = picture(60, glyphs);
  const parts = layout.split([row], img);
  assert.deepEqual(parts.map((p) => p.chars.join('')), ['59.90', '1万人付款']);
  assert.ok(parts[1].bottom - parts[1].top < 32 && parts[0].right < 172 && parts[1].left > 154);
  assert.deepEqual(layout.blocks(parts, img).map((b) => b.text), ['1万人付款']);
  // Cùng cỡ chữ thì giữ nguyên
  const even = glyphs.map(([l, , r, b, c]) => [l, 9, r, b, c]);
  assert.equal(layout.split([row], picture(60, even)).length, 1);
});

test('tên hàng hai dòng trong lưới và chữ căn giữa hai dòng được ghép thành một câu', () => {
  const text = (l) => layout.blocks(l, picture(700)).map((b) => b.text);
  assert.deepEqual(text([
    line(30, 551, 335, 34, '夏季新款纯棉短袖男士宽松'), line(436, 551, 336, 34, '无线蓝牙耳机降噪超长续航'),
    line(29, 586, 120, 41, '圆领上衣'), line(434, 586, 121, 41, '运动防水'),
  ]), ['夏季新款纯棉短袖男士宽松圆领上衣', '无线蓝牙耳机降噪超长续航运动防水']);
  assert.deepEqual(text([line(162, 270, 217, 52, '너 정말 나를'), line(114, 324, 315, 53, '기억 못 하는 거야?'), line(146, 500, 380, 50, '십 년 전에 같은 반이었')]).slice(0, 1), ['너 정말 나를 기억 못 하는 거야?']);
  // Hai ô ngắn xếp chồng trong lưới vẫn là hai ô
  assert.equal(text([line(30, 40, 90, 40, '设置'), line(436, 40, 90, 40, '消息'), line(30, 84, 90, 40, '钱包'), line(436, 84, 90, 40, '收藏')]).length, 4);
});

test('dòng bị biểu tượng cảm xúc cắt đôi được nối lại, hình đọc nhầm thành chữ trong đoạn bị bỏ', () => {
  const halves = [line(60, 132, 290, 40, 'поставьте лайк,'), line(420, 132, 340, 40, 'если вы считаете, что')];
  const body = [line(60, 40, 700, 40, 'где он потерял мать и стал последним'), line(60, 86, 690, 40, 'министром культуры большой страны и'), ...halves, line(60, 178, 640, 40, 'настоящую любовь стоит отстаивать.')];
  const heart = picture(700, [[362, 136, 404, 168, [230, 40, 60, 255]]]);
  const all = 'где он потерял мать и стал последним министром культуры большой страны и поставьте лайк, если вы считаете, что настоящую любовь стоит отстаивать.';
  const text = (l, img) => layout.blocks(l, img).map((b) => b.text);
  assert.deepEqual(text(body, heart), [all]);
  assert.deepEqual(text([...body, { ...line(706, 62, 50, 36, 'Lru'), score: 0.79 }], heart), [all]);
  // Giữa hai ô không có hình, hoặc không có dòng nào vắt ngang: vẫn là hai ô
  assert.equal(text(halves, heart).length, 2);
  assert.ok(text(body, picture(700)).length > 1);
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

test('dịch: nhãn lẫn chữ La-tinh và chữ Nhật vẫn được dịch', async () => {
  const table = { '今日は本当に疲れた。': ['Hôm nay tôi thực sự mệt mỏi.', 'ja'], 'YouTube で見る': ['Xem trên YouTube', 'ja'] };
  const out = await translate.translatePage(['今日は本当に疲れた。', 'YouTube で見る'].map((t, i) => block(t, i)), { fetch: google(table) });
  assert.deepEqual(out.map((b) => b.translated), ['Hôm nay tôi thực sự mệt mỏi.', 'Xem trên YouTube']);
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
