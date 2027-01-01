/* Đồ nghề chung cho kiểm thử trang trên Chromium. Google Dịch được thay bằng bảng câu thật trong samples/translations.json,
 * trừ khi đặt LIVE=1. */
'use strict';
const fs = require('fs');
const http = require('http');
const path = require('path');
const { chromium } = require('playwright');

const SAMPLES = path.join(__dirname, '../samples');
const TABLE = JSON.parse(fs.readFileSync(path.join(SAMPLES, 'translations.json')));
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css', '.wasm': 'application/wasm', '.png': 'image/png', '.webmanifest': 'application/manifest+json' };
/** Tên kho tệp của bản hiện tại, lấy theo VERSION trong sw.js. */
exports.SHELL = 'dms-shell-v' + fs.readFileSync(path.join(__dirname, '../../pwa/sw.js'), 'utf8').match(/VERSION = '(\d+)'/)[1];
exports.sample = (name) => path.join(SAMPLES, name + '.jpg');
exports.base64 = (name) => fs.readFileSync(exports.sample(name)).toString('base64');

/** Máy chủ tĩnh giống GitHub Pages: trang nằm trong thư mục con. Trả về {base, hits, root, close}.
 * SITE=<địa chỉ> để thử trang đã đưa lên mạng thay cho mã trong kho. */
exports.serve = (root) => new Promise((resolve) => {
  if (process.env.SITE) { resolve({ base: process.env.SITE, hits: [], close() {} }); return; }
  const site = { root, hits: [] };
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://x');
    site.hits.push(url.pathname.replace('/Translate-on-screen/', '') + url.search);
    let file = path.join(site.root, decodeURIComponent(url.pathname).replace(/^\/Translate-on-screen/, ''));
    if (file.endsWith('/')) file += 'index.html';
    if (!url.pathname.startsWith('/Translate-on-screen/') || !fs.existsSync(file)) { res.writeHead(404); res.end(); return; }
    res.writeHead(200, { 'content-type': TYPES[path.extname(file)] || 'application/octet-stream', 'cache-control': 'max-age=600' });
    fs.createReadStream(file).pipe(res);
  }).listen(0, '127.0.0.1', () => {
    site.base = `http://127.0.0.1:${server.address().port}/Translate-on-screen/`;
    site.close = () => server.close();
    resolve(site);
  });
});

const IPHONE = { viewport: { width: 390, height: 664 }, deviceScaleFactor: 3, hasTouch: true, isMobile: true,
  userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1' };

/** Mở trình duyệt; `google.mode` điều khiển Google giả: ok | 429 | abort. */
exports.open = async (options = {}) => {
  const browser = await chromium.launch();
  const context = await browser.newContext({ ...IPHONE, ...options });
  const google = { mode: 'ok', calls: 0 };
  if (!process.env.LIVE) {
    await context.route('https://translate.googleapis.com/**', (route) => {
      google.calls++;
      if (google.mode === 'abort') return route.abort('failed');
      const headers = { 'access-control-allow-origin': '*' };
      if (google.mode === '429') return route.fulfill({ status: 429, headers, body: '' });
      const sl = new URL(route.request().url()).searchParams.get('sl');
      const q = new URLSearchParams(route.request().postData()).getAll('q');
      const rows = q.map((t) => TABLE[`${sl}:${t}`] || (sl === 'auto' ? ['[thử] ' + t, 'en'] : '[thử] ' + t));
      return route.fulfill({ status: 200, headers, contentType: 'application/json', body: JSON.stringify(rows) });
    });
  }
  const errors = [];
  const page = await context.newPage();
  page.on('pageerror', (e) => errors.push(e.message));
  page.on('console', (m) => { if (m.type() === 'error') errors.push(m.text().slice(0, 300)); });
  return { browser, context, page, google, errors };
};

let count = 0;
let failed = 0;
exports.check = (name, ok, detail = '') => {
  count++;
  if (!ok) failed++;
  console.log(`${ok ? 'ĐẠT ' : 'HỎNG'}  ${name}${!ok && detail !== '' ? '  — ' + (typeof detail === 'string' ? detail : JSON.stringify(detail)) : ''}`);
};
exports.finish = async (...closers) => {
  for (const c of closers) await c.close();
  console.log(`${count - failed}/${count} đạt`);
  process.exit(failed ? 1 : 0);
};
exports.crash = (e) => { console.log('HỎNG  kịch bản dừng giữa chừng — ' + e.message); process.exit(2); };

/** Đợi xử lý xong một ảnh; trả về những gì người dùng thấy. */
exports.done = async (page, timeout = 45000) => {
  await page.waitForFunction(() => document.body.dataset.view === 'image' && document.getElementById('bar').dataset.kind !== 'busy', null, { timeout }).catch(() => {});
  return exports.view(page);
};
exports.view = (page) => page.evaluate(() => {
  const c = document.getElementById('canvas');
  let painted = 0;
  if (c && c.width) { const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data; for (let i = 3; i < d.length; i += 4000) if (d[i]) painted++; }
  return {
    status: document.getElementById('status').textContent, kind: document.getElementById('bar').dataset.kind, hash: location.hash.length, path: location.pathname + location.search,
    toggle: !document.getElementById('toggle').hidden, retry: !document.getElementById('retry').hidden, painted, canvas: [c.width, c.height],
    rows: [...document.querySelectorAll('#results li')].map((l) => [l.querySelector('.original').textContent, l.querySelector('.translated').textContent]),
  };
});
exports.home = (page, timeout = 45000) => page.waitForFunction(() => document.getElementById('status').textContent === 'Sẵn sàng.', null, { timeout });
exports.worker = async (page) => {
  await page.evaluate(() => navigator.serviceWorker.ready);
  await page.waitForFunction(() => navigator.serviceWorker.controller, null, { timeout: 20000 });
};
exports.share = async (page, file) => {
  await page.evaluate(() => {
    const f = document.createElement('form');
    f.id = 'sf'; f.method = 'POST'; f.enctype = 'multipart/form-data'; f.action = './share-target/';
    f.innerHTML = '<input type=file name=image>';
    document.body.append(f);
  });
  await page.setInputFiles('#sf input', file);
  await Promise.all([page.waitForURL(/\/Translate-on-screen\/(\?shared=1)?$/), page.evaluate(() => document.getElementById('sf').submit())]);
};
