/* Máy đã cài bản 2 (Tesseract) mở bản mới. Bản cũ lấy từ lịch sử git: OLD=<commit>. */
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execSync } = require('child_process');
const t = require('./common');
const repo = path.join(__dirname, '../..');

(async () => {
  const old = fs.mkdtempSync(path.join(os.tmpdir(), 'pwa-cu-'));
  execSync(`git -C "${repo}" archive ${process.env.OLD || '6a8bc22'} pwa | tar -x -C "${old}"`);
  const site = await t.serve(path.join(old, 'pwa'));
  const { browser, context, page, errors } = await t.open();
  await page.goto(site.base);
  await t.worker(page);
  await page.evaluate(() => caches.open('dms-lang-v1'));
  t.check('bản 2 đang chạy', await page.locator('#ocrLang').count() === 1 && (await page.evaluate(() => caches.keys())).includes('dms-shell-v2'));

  site.root = path.join(repo, 'pwa');
  const tab = await context.newPage();
  tab.on('pageerror', (e) => errors.push(e.message));
  await tab.goto(site.base + '#' + t.base64('en_article'));
  const v = await t.done(tab, 60000);
  t.check('lần mở đầu sau cập nhật: ảnh trong link dịch được ngay', v.rows.length === 9, v);
  let keys = [];
  for (let i = 0; i < 40; i++) {
    keys = await tab.evaluate(() => caches.keys());
    if (keys.includes('dms-shell-v3') && !keys.includes('dms-shell-v2')) break;
    await tab.waitForTimeout(250);
  }
  t.check('dữ liệu của bản cũ đã dọn, mô hình mới được giữ', !keys.includes('dms-shell-v2') && !keys.includes('dms-lang-v1') && keys.includes('dms-models-v1'), keys);
  t.check('ảnh đang xem không bị tải lại khi bản mới cài xong', (await t.view(tab)).rows.length === 9);
  await tab.goto('about:blank');
  await tab.goto(site.base);
  await t.home(tab);
  await t.share(tab, t.sample('en_video'));
  t.check('chia sẻ ảnh vẫn chạy sau nâng cấp', (await t.done(tab)).rows.length === 3);
  t.check('không có lỗi JavaScript', errors.length === 0, errors.join(' | '));
  fs.rmSync(old, { recursive: true });
  await t.finish(browser, site);
})().catch(t.crash);
