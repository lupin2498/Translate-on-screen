'use strict';

// Đổi bất kỳ tệp nào của ứng dụng thì tăng số này, và tăng ?v= trong index.html cho khớp.
const VERSION = '4';
const SHELL_CACHE = `dms-shell-v${VERSION}`;
// Không theo VERSION: app.js đọc ảnh chia sẻ theo đúng tên này, còn lib/ocr.js tự cất mô hình nhận chữ.
const SHARE_CACHE = 'dms-share-v1';
const MODEL_CACHE = 'dms-models-v1';
const KEEP = [SHELL_CACHE, SHARE_CACHE, MODEL_CACHE];

const SHELL = [
  'index.html',
  'manifest.webmanifest',
  'icons/icon-192.png',
  'icons/icon-512.png',
  'phim-tat.webp',
  'vendor/ort/ort.wasm.min.js',
  ...['app.js', 'styles.css', 'lib/link.js', 'lib/text.js', 'lib/layout.js', 'lib/script-weights.js', 'lib/recognize.js', 'lib/ocr.js',
    'lib/ocr-core.js', 'lib/ocr-worker.js', 'lib/translate.js', 'lib/overlay.js'].map((path) => `${path}?v=${VERSION}`),
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(SHELL_CACHE)
      .then((cache) => cache.addAll(SHELL.map((path) => new Request(path, { cache: 'reload' }))))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(keys.filter((k) => !KEEP.includes(k)).map((k) => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

/** Lấy từ bản đã cài để mở ngay, kể cả khi mạng chậm; bản mới do trình duyệt kiểm tra sw.js rồi cài ở nền. */
async function fromShell(request, key) {
  const cache = await caches.open(SHELL_CACHE);
  return (await cache.match(key)) || fetch(request);
}

// Chia sẻ ảnh từ Android: trình duyệt gửi POST multipart tới share-target, lưu ảnh rồi chuyển về trang chính.
async function handleShare(request) {
  try {
    const form = await request.formData();
    const file = form.get('image');
    if (file instanceof File && file.size > 0) {
      const cache = await caches.open(SHARE_CACHE);
      const key = new URL('share-image', self.registration.scope).href;
      await cache.put(key, new Response(file, { headers: { 'Content-Type': file.type || 'image/png' } }));
    }
  } catch (err) {
    // Không có ảnh hợp lệ: vẫn chuyển về trang chính, trang sẽ báo lỗi.
  }
  return Response.redirect(new URL('./?shared=1', self.registration.scope).href, 303);
}

self.addEventListener('fetch', (event) => {
  const request = event.request;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;

  if (request.method === 'POST' && url.pathname.endsWith('/share-target/')) {
    event.respondWith(handleShare(request));
    return;
  }
  // Mô hình và tệp .wasm lớn: lib/ocr.js tự tải, tự cất
  if (request.method !== 'GET' || url.pathname.includes('/models/') || url.pathname.endsWith('.wasm')) return;

  const home = new URL('./', self.registration.scope);
  if (request.mode === 'navigate' && url.pathname !== home.pathname && url.pathname !== home.pathname + 'index.html') return;
  event.respondWith(fromShell(request, request.mode === 'navigate' ? home.href + 'index.html' : request.url));
});
