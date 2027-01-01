/* Các tình huống không thuận lợi: link hỏng, ảnh không có gì để dịch, Google quá tải, máy quá cũ, không tải được mô hình. */
'use strict';
const path = require('path');
const t = require('./common');

(async () => {
  const site = await t.serve(path.join(__dirname, '../../pwa'));
  const { browser, context, page, google, errors } = await t.open();
  await page.goto(site.base);
  await t.home(page);
  const go = async (hash) => { await page.goto('about:blank'); await page.goto(site.base + '#' + hash); return t.done(page); };
  const status = () => page.textContent('#status');

  // Link hỏng
  await page.goto('about:blank');
  await page.goto(site.base + '#' + t.base64('en_video').slice(0, 76));
  await page.waitForTimeout(300);
  t.check('Base64 bị ngắt dòng: chỉ rõ chỗ sửa trong Phím tắt', /Dấu xuống dòng|ngắt dòng/.test(await status()) && await page.evaluate(() => document.body.dataset.view === 'home'), await status());
  await page.goto('about:blank');
  await page.goto(site.base + '#');
  await page.waitForTimeout(300);
  t.check('Phím tắt quên chèn ảnh: chỉ rõ chỗ sửa', /chèn biến/.test(await status()) && !page.url().endsWith('#'), await status());
  await page.goto('about:blank');
  await page.goto(site.base + '#' + 'abcd'.repeat(300));
  await page.waitForTimeout(300);
  t.check('dữ liệu không phải ảnh: báo lỗi', /không phải là ảnh/.test(await status()), await status());
  let v = await go(t.base64('en_article').slice(0, 90000));
  t.check('ảnh bị cắt phần cuối: vẫn dịch phần nhận được và báo rõ', v.rows.length >= 3 && /bị cắt/.test(v.status) && v.toggle, v);
  for (const chars of [2000, 12000]) {
    v = await go(t.base64('en_article').slice(0, chars));
    t.check(`link chỉ còn ${chars} ký tự: nói rõ ảnh bị cắt, không nói là ảnh không có chữ`, /bị cắt/.test(v.status) && v.kind === 'error', v);
  }
  v = await go(encodeURIComponent(t.base64('en_video')));
  t.check('link bị mã hóa %: vẫn đọc được ảnh', v.rows.length === 3, v);

  // Không có gì để dịch
  const before = google.calls;
  v = await go(t.base64('vi_app'));
  t.check('màn hình tiếng Việt: báo không cần dịch, không gửi gì cho Google', /đã là tiếng Việt/.test(v.status) && !v.rows.length && !v.toggle && google.calls === before, v);
  v = await go(t.base64('no_text'));
  t.check('ảnh không có chữ', /Không tìm thấy chữ/.test(v.status) && v.kind !== 'error', v);

  // Google
  google.mode = '429';
  v = await go(t.base64('en_video'));
  t.check('Google quá tải: thử 3 lần rồi báo, có nút Thử lại', /giới hạn/.test(v.status) && v.retry, v);
  google.mode = 'abort';
  await page.click('#retry');
  await page.waitForFunction(() => /Không kết nối/.test(document.getElementById('status').textContent), null, { timeout: 8000 }).catch(() => {});
  t.check('bị chặn mạng tới Google: báo lỗi kết nối', /Không kết nối được Google Dịch/.test(await status()), await status());
  google.mode = 'ok';
  await page.click('#retry');
  await page.waitForFunction(() => document.querySelectorAll('#results li').length, null, { timeout: 8000 }).catch(() => {});
  t.check('thử lại thành công', (await t.view(page)).rows.length === 3);

  // Tệp không mở được
  await page.setInputFiles('#file', { name: 'x.png', mimeType: 'image/png', buffer: Buffer.from('không phải ảnh') });
  await page.waitForFunction(() => /Không mở được/.test(document.getElementById('status').textContent), null, { timeout: 5000 }).catch(() => {});
  t.check('tệp hỏng: báo không mở được ảnh', /Không mở được ảnh/.test(await status()), await status());
  const known = errors.filter((e) => !/status of 429|ERR_FAILED/.test(e));
  t.check('không có lỗi JavaScript', known.length === 0, known.join(' | '));

  // Máy quá cũ
  const old = await t.open();
  await old.context.addInitScript(() => { WebAssembly.validate = () => false; });
  await old.page.goto(site.base + '#' + t.base64('en_video'));
  await old.page.waitForTimeout(300);
  t.check('iPhone dưới 16.4: báo cần cập nhật', /iOS 16\.4/.test(await old.page.textContent('#status')) && await old.page.isDisabled('#pick'));
  await old.browser.close();

  // Lần đầu mà không tải được mô hình
  const cut = await t.open();
  await cut.context.route('**/models/**', (r) => r.abort('failed'));
  await cut.page.goto(site.base + '#' + t.base64('en_video'));
  v = await t.done(cut.page);
  await cut.page.waitForTimeout(1500);
  v = await t.view(cut.page);
  t.check('không tải được bộ nhận chữ: báo lỗi, không treo, có nút Thử lại', v.kind === 'error' && /Chưa tải được bộ nhận chữ/.test(v.status) && v.retry, v);
  await cut.context.unroute('**/models/**');
  await cut.page.click('#retry');
  await cut.page.waitForFunction(() => document.getElementById('bar').dataset.kind === 'busy');
  v = await t.done(cut.page);
  t.check('có mạng lại: bấm Thử lại là đọc và dịch đúng ảnh đó', v.rows.length === 3 && v.toggle, v);
  const home = await cut.context.newPage();
  await cut.context.route('**/models/**', (r) => r.abort('failed'));
  await home.goto(site.base);
  await home.evaluate(() => caches.delete('dms-models-v1'));
  await home.reload();
  await home.waitForFunction(() => document.getElementById('bar').dataset.kind === 'error', null, { timeout: 15000 }).catch(() => {});
  t.check('trang chính không tải được bộ nhận chữ: báo lỗi', /Chưa tải được bộ nhận chữ/.test(await home.textContent('#status')), await home.textContent('#status'));
  await cut.context.unroute('**/models/**');
  await home.evaluate(() => { Object.defineProperty(document, 'hidden', { value: true, configurable: true }); document.dispatchEvent(new Event('visibilitychange')); delete document.hidden; document.dispatchEvent(new Event('visibilitychange')); });
  await t.home(home).catch(() => {});
  t.check('quay lại trang chính khi đã có mạng: tự tải tiếp', await home.textContent('#status') === 'Sẵn sàng.', await home.textContent('#status'));
  await cut.browser.close();

  // Duyệt riêng tư: không có kho lưu trữ
  const priv = await t.open({ serviceWorkers: 'block' });
  await priv.context.addInitScript(() => {
    Object.defineProperty(window, 'localStorage', { get() { throw new DOMException('x', 'SecurityError'); } });
    window.caches.open = () => Promise.reject(new DOMException('x', 'SecurityError'));
  });
  await priv.page.goto(site.base + '#' + t.base64('ru_chat'));
  v = await t.done(priv.page);
  t.check('không có kho lưu trữ: vẫn dịch được', v.rows.length === 10, v);
  await priv.browser.close();
  await t.finish(browser, site);
})().catch(t.crash);
