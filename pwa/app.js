/* Dịch Màn Hình: nhận ảnh (sau dấu # của link, chia sẻ từ Android, hoặc chọn tệp) → nhận chữ → dịch → vẽ đè lên ảnh. */
(() => {
  'use strict';

  const VERSION = new URL(document.currentScript.src).searchParams.get('v') || '0';
  const BASE = new URL('./', location.origin + location.pathname).href;
  const SHARE_CACHE = 'dms-share-v1';
  const LAST_SCRIPT = 'dms.lastScript';
  const { link, ocr, recognize, layout, translate, overlay } = DMS;

  const $ = (id) => document.getElementById(id);
  const ui = {
    status: $('status'), bar: $('bar'), toggle: $('toggle'), retry: $('retry'), stage: $('stage'), photo: $('photo'), canvas: $('canvas'),
    results: $('results'), text: $('text'), pick: $('pick'), file: $('file'),
  };

  const say = (message, kind = '') => {
    ui.status.textContent = message;
    ui.bar.dataset.kind = message ? kind : 'empty';
  };
  const remember = (key, value) => { try { localStorage.setItem(key, value); } catch (e) { /* duyệt riêng tư */ } };
  const recall = (key) => { try { return localStorage.getItem(key); } catch (e) { return null; } };
  const ios = /iP(hone|ad|od)/.test(navigator.userAgent) || (/Mac/.test(navigator.userAgent) && navigator.maxTouchPoints > 1);

  // ---- Bộ nhận chữ --------------------------------------------------------------------------------
  let engine = null;
  let busy = false;
  let picking = false;

  function start() {
    if (engine) return engine;
    const eng = engine = ocr.create({
      base: BASE,
      version: VERSION,
      // Chỉ lần đầu: sau đó các tệp này nằm sẵn trên máy
      onDownload: (loaded, total) => {
        if (loaded < total) say(`Đang tải bộ nhận chữ (chỉ lần đầu): ${Math.floor(100 * loaded / total)}%`, 'busy');
        else if (busy) say('Đang nhận chữ…', 'busy');
      },
    });
    const last = recall(LAST_SCRIPT);
    const model = last && recognize.SCRIPTS.find((s) => s.id === last);
    eng.ready = eng.warmUp();
    eng.ready.then(() => {
      eng.warm = true;
      if (model) eng.prefetch(model.model);
      if (document.hidden) rest();
    }, () => {});
    return eng;
  }

  /** Rời trang khi không có việc: trả bộ nhớ, lần sau nạp lại từ kho trên máy. Đang tải lần đầu thì để tải nốt. */
  function rest() {
    if (engine && engine.warm && !busy && !picking) { engine.close(); engine = null; }
  }

  function engineError(e) {
    if (!e.download) return 'Không chạy được bộ nhận chữ trên máy này.';
    return navigator.onLine === false ? 'Chưa có mạng để tải bộ nhận chữ lần đầu.' : 'Chưa tải được bộ nhận chữ. Kiểm tra mạng rồi thử lại.';
  }

  /** Trang chính: nạp sẵn để khi có ảnh là chạy ngay. */
  function home() {
    const eng = start();
    eng.ready.then(
      () => { if (!job) say('Sẵn sàng.'); },
      (e) => { if (engine === eng && !job) { engine = null; eng.close(); say(engineError(e), 'error'); } },
    );
  }

  // ---- Xử lý một ảnh ------------------------------------------------------------------------------
  /** Cỡ ảnh để đọc chữ: ảnh điện thoại rộng 828 là đủ nét; máy tính bảng, máy tính chữ nhỏ hơn nên giữ lớn hơn. */
  function workSize(w, h) {
    const long = Math.max(w, h);
    const short = Math.min(w, h);
    const phone = short / long < 0.62;
    const k = phone ? Math.min(1, 828 / short) : Math.min(1, 2000 / long);
    return { width: Math.max(1, Math.round(w * k)), height: Math.max(1, Math.round(h * k)), limit: phone ? Math.min(4096, Math.max(1280, 0.715 * long * k)) : 2000 };
  }

  function pixels(photo) {
    const size = workSize(photo.naturalWidth, photo.naturalHeight);
    const c = document.createElement('canvas');
    c.width = size.width;
    c.height = size.height;
    const ctx = c.getContext('2d', { willReadFrequently: true });
    ctx.imageSmoothingQuality = 'high';
    ctx.fillStyle = '#fff';
    ctx.fillRect(0, 0, c.width, c.height);
    ctx.drawImage(photo, 0, 0, c.width, c.height);
    const img = ctx.getImageData(0, 0, c.width, c.height);
    c.width = c.height = 0;
    return { img, limit: Math.round(size.limit) };
  }

  /** Không có gì để dịch. Ảnh bị cắt thì đó mới là lý do, phải nói ra. */
  function nothing(message, note, kind) {
    if (note) say('Ảnh trong link bị cắt mất phần lớn nên không đọc được chữ. Kiểm tra lại các bước trong Phím tắt.', 'error');
    else say(message, kind);
  }

  let job = 0;
  let page = null;
  let photoUrl = '';

  /** Ảnh mới luôn được ưu tiên: ảnh đang làm dở thì bỏ. */
  async function open(blob, note = '') {
    const id = ++job;
    busy = true;
    page = null;
    document.body.dataset.view = 'image';
    ui.canvas.width = ui.canvas.height = 0;
    ui.toggle.hidden = ui.retry.hidden = ui.text.hidden = true;
    ui.results.replaceChildren();
    showOriginal(false);
    say('Đang mở ảnh…', 'busy');
    start();
    if (photoUrl) URL.revokeObjectURL(photoUrl);
    photoUrl = URL.createObjectURL(blob);
    ui.photo.src = photoUrl;
    try {
      await ui.photo.decode();
    } catch (e) {
      if (id === job) { busy = false; nothing('Không mở được ảnh này.', note, 'error'); }
      return;
    }
    if (id !== job) return;
    ui.stage.style.setProperty('--ratio', ui.photo.naturalWidth / ui.photo.naturalHeight);
    window.scrollTo(0, 0);
    page = { ...pixels(ui.photo), note };
    await work(id);
  }

  /** Nhận chữ rồi dịch. Lỗi thì giữ phần đã xong, nút Thử lại làm tiếp từ đó. */
  async function work(id) {
    busy = true;
    ui.retry.hidden = true;
    try {
      if (!page.blocks) {
        say('Đang nhận chữ…', 'busy');
        await read(id, page);
        if (id !== job) return;
      }
      if (!page.blocks.length) { nothing('Không tìm thấy chữ cần dịch trong ảnh.', page.note); return; }
      say('Đang dịch…', 'busy');
      const items = await translate.translatePage(page.blocks);
      if (id !== job) return;
      if (!items.length) { nothing('Chữ trong ảnh đã là tiếng Việt, không có gì để dịch.', page.note); return; }
      page.items = items;
      paint();
      list(items);
      ui.toggle.hidden = false;
      say(page.note, page.note && 'error');
    } catch (e) {
      if (id !== job) return;
      ui.retry.hidden = false;
      say(e.message, 'error');
    } finally {
      if (id === job) { busy = false; if (document.hidden) rest(); }
    }
  }

  async function read(id, target) {
    const eng = start();
    try {
      const found = await recognize.readPage(eng, target.img, {
        baseModel: ocr.BASE,
        limit: target.limit,
        onScript: (script) => remember(LAST_SCRIPT, script),
      });
      target.lines = layout.split(found, target.img);
      target.blocks = layout.blocks(target.lines, target.img);
    } catch (e) {
      if (id === job && engine === eng) { engine = null; eng.close(); }
      throw new Error(engineError(e));
    }
  }

  function paint() {
    const { img, lines, items } = page;
    const css = ui.stage.clientWidth || img.width;
    // Vẽ theo độ nét của màn hình; iPhone không cho canvas quá 16,7 triệu điểm ảnh
    const scale = Math.min(3, Math.max(1, css * (window.devicePixelRatio || 1) / img.width), Math.sqrt(16e6 / (img.width * img.height)));
    if (page.scale && Math.abs(scale / page.scale - 1) < 0.1) return;
    page.scale = scale;
    overlay.draw(ui.canvas, img, items, lines, scale);
  }

  function list(items) {
    ui.results.replaceChildren(...items.map((b) => {
      const li = document.createElement('li');
      const original = document.createElement('div');
      original.className = 'original';
      original.textContent = b.text;
      original.lang = b.lang;
      const translated = document.createElement('div');
      translated.className = 'translated';
      translated.textContent = b.translated;
      li.append(translated, original);
      return li;
    }));
    ui.text.hidden = false;
  }

  function showOriginal(on) {
    ui.canvas.hidden = on;
    ui.toggle.textContent = on ? 'Xem bản dịch' : 'Xem ảnh gốc';
    ui.toggle.setAttribute('aria-pressed', on);
  }

  // ---- Ảnh vào từ đâu -----------------------------------------------------------------------------
  /** Ảnh nằm sau dấu # của link (Phím tắt trên iPhone). Xóa khỏi thanh địa chỉ ngay để tải lại trang không dịch lại. */
  function fromLink() {
    const empty = location.href.endsWith('#');
    const found = link.parse(location.hash);
    if (!found && !empty) return false;
    history.replaceState(null, '', location.pathname);
    if (empty || found.error) say(link.MESSAGES[empty ? 'empty' : found.error], 'error');
    else open(new Blob([found.bytes], { type: found.type }), found.truncated ? 'Ảnh trong link bị cắt mất phần cuối, chỉ dịch được phần nhận được.' : '');
    return true;
  }

  async function fromShare() {
    history.replaceState(null, '', location.pathname);
    const key = BASE + 'share-image';
    const cache = await caches.open(SHARE_CACHE);
    const res = await cache.match(key);
    if (!res) { say('Không nhận được ảnh được chia sẻ.', 'error'); return; }
    const blob = await res.blob();
    await cache.delete(key);
    open(blob);
  }

  ui.pick.addEventListener('click', () => { picking = true; ui.file.click(); });
  ui.file.addEventListener('change', () => {
    picking = false;
    const file = ui.file.files && ui.file.files[0];
    ui.file.value = '';
    if (file) open(file);
  });
  ui.file.addEventListener('cancel', () => { picking = false; });
  ui.toggle.addEventListener('click', () => showOriginal(!ui.canvas.hidden));
  ui.retry.addEventListener('click', () => { if (page && !busy) work(job); });
  window.addEventListener('hashchange', fromLink);
  // Xoay ngang điện thoại: ảnh to ra thì vẽ lại cho nét
  window.addEventListener('resize', () => { if (page && page.items) paint(); });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) rest();
    else if (!job && !engine && ocr.supported()) home();
  });

  // ---- Hướng dẫn cho iPhone -----------------------------------------------------------------------
  const guide = $('iphone');
  if (ios) guide.open = true;
  $('link').textContent = BASE + '#';
  $('copy').addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(BASE + '#'); $('copy').textContent = 'Đã chép'; } catch (e) { getSelection().selectAllChildren($('link')); }
  });

  // Dấu vết của các bản trước
  try { localStorage.removeItem('dms.apiKey'); } catch (e) { /* duyệt riêng tư */ }
  if ('serviceWorker' in navigator) {
    const updating = !!navigator.serviceWorker.controller;
    navigator.serviceWorker.register('sw.js').catch(() => {});
    // Có bản mới: đang ở trang chính thì mở lại luôn, đang xem ảnh thì để lần mở sau
    navigator.serviceWorker.addEventListener('controllerchange', () => { if (updating && !job) location.reload(); });
  }

  if (!ocr.supported()) {
    ui.pick.disabled = true;
    say(ios ? 'Cần iOS 16.4 trở lên để nhận chữ. Vào Cài đặt > Cài đặt chung > Cập nhật phần mềm.' : 'Trình duyệt này quá cũ để nhận chữ. Hãy cập nhật trình duyệt.', 'error');
  } else if (fromLink()) {
    // đang xử lý ảnh trong link
  } else if (new URLSearchParams(location.search).has('shared')) {
    fromShare().catch((e) => say(e.message, 'error'));
  } else {
    home();
  }
})();
