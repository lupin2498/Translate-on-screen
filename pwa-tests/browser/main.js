/* Luồng chính: mở trang, ảnh trong link, ảnh tiếp theo, chia sẻ, chọn tệp, mất mạng. */
'use strict';
const path = require('path');
const t = require('./common');

(async () => {
  const site = await t.serve(path.join(__dirname, '../../pwa'));
  const { browser, context, page, google, errors } = await t.open();

  // Lần đầu: mở trang chính
  await page.goto(site.base);
  await t.home(page);
  await t.worker(page);
  t.check('trang chính tải xong bộ nhận chữ', true);
  t.check('hướng dẫn iPhone mở sẵn trên iPhone, link đúng địa chỉ trang', await page.evaluate((b) => document.getElementById('iphone').open && document.getElementById('link').textContent === b + '#', site.base));
  const stores = await page.evaluate(async () => Object.fromEntries(await Promise.all((await caches.keys()).map(async (k) => [k, (await (await caches.open(k)).keys()).length]))));
  t.check('tệp ứng dụng và mô hình đã lưu trên máy', stores['dms-shell-v3'] === 18 && stores['dms-models-v1'] === 4, stores);

  // Phím tắt mở thẻ mới với ảnh sau dấu #
  site.hits.length = 0;
  const tab = await context.newPage();
  tab.on('pageerror', (e) => errors.push(e.message));
  let t0 = Date.now();
  await tab.goto(site.base + '#' + t.base64('en_article'));
  let v = await t.done(tab);
  console.log(`      link ${t.base64('en_article').length} ký tự, xong sau ${Date.now() - t0} ms`);
  t.check('ảnh trong link: dịch đủ 9 đoạn', v.rows.length === 9 && v.rows[2][1].startsWith('Các nhà khoa học'), v);
  t.check('bản dịch được vẽ đè, canvas đúng độ nét màn hình', v.painted > 50 && v.canvas[0] === 1170, v);
  t.check('ảnh đã xóa khỏi thanh địa chỉ', v.hash === 0 && v.path === '/Translate-on-screen/', v);
  t.check('lần sau không tải lại gì từ máy chủ', site.hits.filter((h) => !h.startsWith('sw.js')).length === 0, site.hits);
  await tab.click('#toggle');
  t.check('xem ảnh gốc', await tab.evaluate(() => document.getElementById('canvas').hidden && document.getElementById('toggle').textContent === 'Xem bản dịch'));
  await tab.click('#toggle');
  t.check('xem lại bản dịch', await tab.evaluate(() => !document.getElementById('canvas').hidden));
  t.check('ảnh vừa bề ngang màn hình, không phải cuộn ngang', await tab.evaluate(() => document.documentElement.scrollWidth <= innerWidth && Math.abs(document.getElementById('photo').getBoundingClientRect().width - innerWidth) < 1));

  // Cùng thẻ, link khác
  await tab.evaluate((b) => { location.hash = b; }, t.base64('ru_chat'));
  await tab.waitForFunction(() => document.body.dataset.view === 'image' && document.getElementById('bar').dataset.kind === 'busy');
  v = await t.done(tab);
  t.check('mở link mới trong cùng thẻ: thay bằng ảnh mới (tiếng Nga)', v.rows.length === 10 && v.rows[0][0] === 'Семья' && v.rows[0][1] === 'Gia đình' && v.hash === 0, v);

  // Hai link liên tiếp: chỉ giữ ảnh sau. Ảnh sau tới ở nhiều thời điểm khác nhau của ảnh trước (đang dò khung, đang đọc, đang đọc lại)
  await tab.evaluate((b) => { location.hash = b; }, t.base64('zh_chat'));
  await tab.waitForFunction(() => document.getElementById('bar').dataset.kind === 'busy');
  v = await t.done(tab);
  t.check('ảnh tiếng Trung: đủ 11 đoạn', v.rows.length === 11 && v.rows[0][1] === 'Nhóm làm việc', v.rows.slice(0, 2));
  const chat = JSON.stringify(v.rows.map((r) => r[0]));
  const mixed = [];
  for (const wait of [60, 250, 450, 700, 1000]) {
    await tab.evaluate(async ([a, b, w]) => { location.hash = a; await new Promise((r) => setTimeout(r, w)); location.hash = b; await new Promise((r) => setTimeout(r, 50)); }, [t.base64('ru_chat'), t.base64('zh_chat'), wait]);
    v = await t.done(tab);
    const seen = JSON.stringify(v.rows.map((r) => r[0]));
    if (seen !== chat) mixed.push([wait, seen]);
  }
  t.check('hai ảnh liên tiếp: chỉ hiện ảnh sau cùng, không lẫn dòng của ảnh trước', !mixed.length, mixed);
  await tab.waitForTimeout(1500);
  t.check('kết quả của ảnh trước không chen vào', JSON.stringify((await t.view(tab)).rows.map((r) => r[0])) === chat);

  // Rời trang rồi quay lại: bộ nhớ được trả, ảnh sau vẫn chạy
  await tab.evaluate(() => { Object.defineProperty(document, 'hidden', { value: true, configurable: true }); document.dispatchEvent(new Event('visibilitychange')); delete document.hidden; });
  await tab.evaluate((b) => { location.hash = b; }, t.base64('ja_app'));
  await tab.waitForFunction(() => document.getElementById('bar').dataset.kind === 'busy');
  v = await t.done(tab);
  t.check('quay lại sau khi trả bộ nhớ: vẫn dịch được (tiếng Nhật)', v.rows.length === 9 && v.rows[0][1] === 'Cài đặt', v.rows.slice(0, 2));

  // Chia sẻ và chọn tệp
  await page.bringToFront();
  await t.share(page, t.sample('en_video'));
  v = await t.done(page);
  t.check('chia sẻ ảnh từ ứng dụng khác', v.rows.length === 3 && v.path === '/Translate-on-screen/', v);
  await page.setInputFiles('#file', t.sample('ko_news'));
  await page.waitForFunction(() => document.getElementById('bar').dataset.kind === 'busy');
  v = await t.done(page);
  t.check('chọn ảnh từ máy (tiếng Hàn)', v.rows.length === 6, v.rows.slice(0, 2));

  // Mất mạng: trang vẫn mở, chữ vẫn đọc được, báo lỗi rõ và thử lại được
  await context.setOffline(true);
  google.mode = 'abort';
  const off = await context.newPage();
  await off.goto(site.base + '#' + t.base64('en_video'));
  v = await t.done(off);
  t.check('mất mạng: trang mở được, báo không có mạng, có nút Thử lại', v.status === 'Không có mạng, chưa dịch được.' && v.retry && !v.toggle, v);
  await context.setOffline(false);
  google.mode = 'ok';
  await off.click('#retry');
  await off.waitForFunction(() => document.querySelectorAll('#results li').length > 0, null, { timeout: 10000 }).catch(() => {});
  v = await t.view(off);
  t.check('có mạng lại: bấm Thử lại là dịch xong', v.rows.length === 3 && !v.retry && v.toggle, v);

  t.check('không có lỗi JavaScript', errors.length === 0, errors.join(' | '));
  await t.finish(browser, site);
})().catch(t.crash);
