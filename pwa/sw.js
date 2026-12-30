'use strict';

// Tăng VERSION mỗi lần đổi tệp của ứng dụng; đổi app.js/styles.css thì tăng cả ?v= ở đây và trong index.html.
const VERSION = 'v2';
const SHELL_CACHE = `dms-shell-${VERSION}`;
// Hai cache này không theo VERSION: giữ dữ liệu OCR đã tải, và app.js đọc ảnh chia sẻ theo đúng tên này.
const LANG_CACHE = 'dms-lang-v1';
const SHARE_CACHE = 'dms-share-v1';
const KEEP = [SHELL_CACHE, LANG_CACHE, SHARE_CACHE];

const SHELL = [
  './',
  'index.html',
  'app.js?v=2',
  'styles.css?v=2',
  'manifest.webmanifest',
  'icons/icon-192.png',
  'icons/icon-512.png',
  'vendor/tesseract/tesseract.min.js',
  'vendor/tesseract/worker.min.js',
  'vendor/tesseract/tesseract-core-lstm.wasm.js',
  'vendor/tesseract/tesseract-core-lstm.wasm',
  'vendor/tesseract/tesseract-core-simd-lstm.wasm.js',
  'vendor/tesseract/tesseract-core-simd-lstm.wasm',
];

const LANG_HOST = 'https://cdn.jsdelivr.net';
const LANG_PATH = '/npm/@tesseract.js-data/';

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

async function networkFirst(request) {
  try {
    return await fetch(request);
  } catch (err) {
    const cached = await caches.match(new URL('index.html', self.registration.scope).href);
    if (cached) return cached;
    throw err;
  }
}

async function cacheFirst(cacheName, request) {
  const cache = await caches.open(cacheName);
  const hit = await cache.match(request);
  if (hit) return hit;
  const res = await fetch(request);
  if (res.ok && res.type !== 'opaque') {
    await cache.put(request, res.clone());
  }
  return res;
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

  if (request.method === 'POST' && url.origin === self.location.origin && url.pathname.endsWith('/share-target/')) {
    event.respondWith(handleShare(request));
    return;
  }

  if (request.method !== 'GET') return;

  if (url.origin === LANG_HOST && url.pathname.startsWith(LANG_PATH)) {
    event.respondWith(cacheFirst(LANG_CACHE, request));
    return;
  }

  if (url.origin !== self.location.origin) return;

  if (request.mode === 'navigate') {
    event.respondWith(networkFirst(request));
    return;
  }

  event.respondWith(cacheFirst(SHELL_CACHE, request));
});
