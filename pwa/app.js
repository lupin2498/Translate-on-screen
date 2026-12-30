(() => {
  'use strict';

  const SHARE_CACHE = 'dms-share-v1';
  const TRANSLATE_URL = 'https://translate.googleapis.com/translate_a/t?client=gtx&sl=auto&tl=vi';
  const MIN_CONFIDENCE = 30;
  const BATCH_LINES = 100;
  const BATCH_CHARS = 4000;
  // Đường dẫn tuyệt đối: Tesseract tải core bên trong Web Worker nên đường dẫn tương đối sẽ sai.
  const VENDOR = new URL('vendor/tesseract/', location.href).href;

  const $ = (id) => document.getElementById(id);
  const ocrLang = $('ocrLang');
  const pickBtn = $('pick');
  const fileInput = $('file');
  const statusEl = $('status');
  const canvas = $('canvas');
  const results = $('results');
  const ctx = canvas.getContext('2d');

  let busy = false;

  function setStatus(message, isError = false) {
    statusEl.textContent = message;
    statusEl.classList.toggle('error', isError);
  }

  function linesOf(data) {
    if (Array.isArray(data.lines)) return data.lines;
    const out = [];
    (data.blocks || []).forEach((b) => (b.paragraphs || []).forEach((p) => (p.lines || []).forEach((l) => out.push(l))));
    return out;
  }

  async function recognize(image, lang) {
    const worker = await Tesseract.createWorker(lang, 1, {
      workerPath: VENDOR + 'worker.min.js',
      corePath: VENDOR,
      logger: (m) => {
        if (!m.status) return;
        const pct = typeof m.progress === 'number' ? ` ${Math.round(m.progress * 100)}%` : '';
        setStatus(`${m.status}${pct}`);
      },
    });
    try {
      const { data } = await worker.recognize(image, {}, { blocks: true });
      return linesOf(data).filter((l) =>
        l.text && l.text.trim() && l.confidence >= MIN_CONFIDENCE && l.bbox.x1 > l.bbox.x0 && l.bbox.y1 > l.bbox.y0
      );
    } finally {
      await worker.terminate();
    }
  }

  function makeBatches(texts) {
    const batches = [];
    let current = [];
    let chars = 0;
    texts.forEach((t) => {
      if (current.length && (current.length >= BATCH_LINES || chars + t.length > BATCH_CHARS)) {
        batches.push(current);
        current = [];
        chars = 0;
      }
      current.push(t);
      chars += t.length;
    });
    if (current.length) batches.push(current);
    return batches;
  }

  async function translateBatch(batch) {
    // POST dạng form là "simple request": trình duyệt không cần hỏi trước (preflight).
    const body = new URLSearchParams();
    batch.forEach((t) => body.append('q', t));
    for (let attempt = 0; ; attempt++) {
      let res;
      try {
        res = await fetch(TRANSLATE_URL, { method: 'POST', body });
      } catch (err) {
        // Khi tạm chặn, Google chuyển hướng sang trang xác minh không có CORS nên fetch cũng báo lỗi mạng.
        throw new Error(navigator.onLine === false
          ? 'không có mạng, chưa dịch được.'
          : 'không kết nối được Google Dịch. Kiểm tra mạng; nếu vừa dịch nhiều, đợi vài phút rồi thử lại.');
      }
      if (res.ok) {
        const json = await res.json().catch(() => null);
        // Mỗi phần tử là [bản dịch, ngôn ngữ nhận ra].
        const out = Array.isArray(json) ? json.map((item) => (Array.isArray(item) ? item[0] : item)) : [];
        if (out.length !== batch.length || out.some((t) => typeof t !== 'string')) {
          throw new Error('Google Dịch trả về dữ liệu không hợp lệ.');
        }
        return out;
      }
      if (attempt >= 2 || !(res.status === 429 || res.status >= 500)) {
        throw new Error(res.status === 429
          ? 'Google Dịch đang giới hạn lượt dịch. Đợi vài phút rồi thử lại.'
          : `Google Dịch báo lỗi HTTP ${res.status}.`);
      }
      await new Promise((resolve) => setTimeout(resolve, 700 * (attempt + 1)));
    }
  }

  async function translate(texts) {
    const out = [];
    for (const batch of makeBatches(texts)) out.push(...await translateBatch(batch));
    return out;
  }

  function drawOverlay(lines, translated) {
    ctx.textBaseline = 'middle';
    ctx.fillStyle = '#111';
    lines.forEach((line, i) => {
      const { x0, y0, x1, y1 } = line.bbox;
      const w = x1 - x0;
      const h = y1 - y0;
      const text = translated[i];
      ctx.fillStyle = '#ffffff';
      ctx.fillRect(x0, y0, w, h);
      let size = Math.max(8, Math.floor(h * 0.85));
      ctx.font = `${size}px sans-serif`;
      while (size > 8 && ctx.measureText(text).width > w) {
        size -= 1;
        ctx.font = `${size}px sans-serif`;
      }
      ctx.fillStyle = '#111';
      ctx.fillText(text, x0, y0 + h / 2, w);
    });
  }

  function showResults(lines, translated) {
    results.replaceChildren();
    lines.forEach((line, i) => {
      const li = document.createElement('li');
      const original = document.createElement('div');
      original.className = 'original';
      original.textContent = line.text.trim();
      const tr = document.createElement('div');
      tr.className = 'translated';
      tr.textContent = translated[i];
      li.append(original, tr);
      results.append(li);
    });
  }

  async function processImage(source) {
    if (busy) return;
    busy = true;
    pickBtn.disabled = true;
    results.replaceChildren();
    canvas.hidden = true;
    try {
      const bitmap = await createImageBitmap(source);
      canvas.width = bitmap.width;
      canvas.height = bitmap.height;
      ctx.drawImage(bitmap, 0, 0);
      bitmap.close();

      setStatus('Đang nhận dạng chữ…');
      const lines = await recognize(canvas, ocrLang.value);
      if (lines.length === 0) {
        setStatus('Không tìm thấy chữ trong ảnh.');
        return;
      }

      setStatus(`Đang dịch ${lines.length} dòng…`);
      const translated = await translate(lines.map((l) => l.text.trim()));

      drawOverlay(lines, translated);
      canvas.hidden = false;
      showResults(lines, translated);
      setStatus(`Hoàn tất: ${lines.length} dòng.`);
    } catch (err) {
      setStatus(`Lỗi: ${err.message}`, true);
    } finally {
      busy = false;
      pickBtn.disabled = false;
    }
  }

  async function takeSharedImage() {
    const key = new URL('share-image', location.href).href;
    const cache = await caches.open(SHARE_CACHE);
    const res = await cache.match(key);
    if (!res) return null;
    const blob = await res.blob();
    await cache.delete(key);
    return blob;
  }

  // Lỗi không bắt được trong chuỗi xử lý (ví dụ tải dữ liệu ngôn ngữ thất bại) không được để trạng thái kẹt.
  function onUnhandled(reason) {
    setStatus(`Lỗi: ${(reason && reason.message) || reason}`, true);
    busy = false;
    pickBtn.disabled = false;
  }
  window.addEventListener('unhandledrejection', (e) => onUnhandled(e.reason));
  window.addEventListener('error', (e) => onUnhandled(e.error || e.message));

  pickBtn.addEventListener('click', () => fileInput.click());

  fileInput.addEventListener('change', () => {
    const file = fileInput.files && fileInput.files[0];
    fileInput.value = '';
    if (file) processImage(file);
  });

  // Bản đầu tiên có lưu khóa API; nay không dùng nữa nên xóa khỏi thiết bị.
  localStorage.removeItem('dms.apiKey');

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('sw.js').catch(() => {});
  }

  if (new URL(location.href).searchParams.has('shared')) {
    history.replaceState(null, '', './');
    takeSharedImage()
      .then((blob) => {
        if (blob) processImage(blob);
        else setStatus('Không nhận được ảnh được chia sẻ.', true);
      })
      .catch((err) => setStatus(`Lỗi: ${err.message}`, true));
  }
})();
