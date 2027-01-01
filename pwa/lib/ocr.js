/* Điều khiển bộ nhận chữ: tải và cất mô hình, chia dòng chữ cho vài Worker chạy song song. */
(function (root, make) {
  const api = make();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else (root.DMS = root.DMS || {}).ocr = api;
})(typeof self === 'undefined' ? globalThis : self, function () {
  'use strict';

  /** Mô hình và WebAssembly nằm ở kho riêng, không phải tải lại khi ứng dụng lên bản mới. */
  const CACHE = 'dms-models-v1';
  /** Kích thước từng tệp: tệp tải dở hoặc hỏng thì không dùng. */
  const FILES = {
    'vendor/ort/ort-1.18.0-simd.wasm': 10595041,
    'models/v6-tiny-det.onnx': 920614,
    'models/v6-tiny-rec.onnx': 2258320,
    'models/v6-tiny-rec.txt': 27156,
    'models/v6-small-rec.onnx': 10626992,
    'models/v6-small-rec.txt': 74947,
    'models/v5-cyrillic-rec.onnx': 4101457,
    'models/v5-cyrillic-rec.txt': 2781,
    'models/v5-korean-rec.onnx': 6784781,
    'models/v5-korean-rec.txt': 47451,
    'models/v5-thai-rec.onnx': 4021913,
    'models/v5-thai-rec.txt': 1767,
    'models/v5-arabic-rec.onnx': 4076325,
    'models/v5-arabic-rec.txt': 2369,
    'models/v5-devanagari-rec.onnx': 4032649,
    'models/v5-devanagari-rec.txt': 1943,
  };
  const WASM = 'vendor/ort/ort-1.18.0-simd.wasm';
  const DET = 'v6-tiny-det';
  const BASE = 'v6-tiny-rec';

  /** Máy có WebAssembly SIMD không (iPhone: từ iOS 16.4). */
  function supported() {
    try {
      return typeof Worker === 'function' && WebAssembly.validate(new Uint8Array(
        [0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 10, 1, 8, 0, 65, 0, 253, 15, 253, 98, 11]));
    } catch (e) { return false; }
  }

  /** Lấy một tệp lớn: trong kho trước, chưa có thì tải (báo tiến độ) rồi cất lại. */
  async function loadFile(base, path, onBytes) {
    const url = base + path;
    const bytes = FILES[path];
    let cache = null;
    try { cache = await caches.open(CACHE); } catch (e) { /* duyệt riêng tư: không có kho, vẫn tải được */ }
    const hit = cache && await cache.match(url).catch(() => null);
    if (hit) {
      const saved = await hit.arrayBuffer();
      if (saved.byteLength === bytes) return saved;
      await cache.delete(url);
    }
    onBytes(0, bytes);
    const out = new Uint8Array(bytes);
    try {
      const res = await fetch(url);
      if (!res.ok) throw new Error('HTTP ' + res.status);
      let at = 0;
      const reader = res.body.getReader();
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        if (at + value.length > bytes) throw new Error('size');
        out.set(value, at);
        at += value.length;
        onBytes(value.length, 0);
      }
      if (at !== bytes) throw new Error('size');
    } catch (e) {
      throw Object.assign(new Error(path + ': ' + e.message), { download: true });
    }
    if (cache) {
      const type = path.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream';
      await cache.put(url, new Response(out, { headers: { 'content-type': type } })).catch(() => {});
    }
    return out.buffer;
  }

  /** Gọi hàm trong một Worker và chờ trả lời. */
  function connect(url) {
    const worker = new Worker(url);
    const waiting = new Map();
    let last = 0;
    worker.onmessage = ({ data }) => {
      const w = waiting.get(data.id);
      waiting.delete(data.id);
      if (w) data.error ? w.reject(new Error(data.error)) : w.resolve(data.result);
    };
    worker.onerror = (e) => {
      e.preventDefault && e.preventDefault();
      for (const w of waiting.values()) w.reject(new Error(e.message || 'worker'));
      waiting.clear();
    };
    const call = (op, args, transfer) => new Promise((resolve, reject) => {
      const id = ++last;
      waiting.set(id, { resolve, reject });
      worker.postMessage({ ...args, id, op }, transfer || []);
    });
    return { call, stop: () => worker.terminate() };
  }

  /** Mã WebAssembly đã biên dịch, giữ lại khi tắt Worker: lần dịch sau trong cùng trang khỏi biên dịch lại. */
  let code = null;

  /**
   * @param {{base: string, version: string, workers?: number, onDownload?: (loaded: number, total: number) => void}} opt
   */
  function create(opt) {
    const cores = (typeof navigator !== 'undefined' && navigator.hardwareConcurrency) || 2;
    const size = opt.workers || Math.max(1, Math.min(3, cores - 1));
    const pool = [];
    const files = new Map();
    const need = { loaded: 0, total: 0 };
    let closed = false;

    const file = (path) => {
      if (!files.has(path)) {
        const job = loadFile(opt.base, path, (loaded, total) => {
          need.loaded += loaded;
          need.total += total;
          if (opt.onDownload && !closed) opt.onDownload(need.loaded, need.total);
        });
        files.set(path, job);
        job.catch(() => files.delete(path));
      }
      return files.get(path);
    };

    const compile = () => {
      if (!code) {
        code = file(WASM).then((wasm) => WebAssembly.compile(wasm));
        code.catch(() => { code = null; });
      }
      return code;
    };

    const worker = (i) => {
      if (!pool[i]) {
        const { call, stop } = connect(opt.base + 'lib/ocr-worker.js?v=' + opt.version);
        const ready = compile().then((module) => call('start', { module }));
        ready.catch(() => { stop(); pool[i] = null; });
        pool[i] = { call: (op, args, transfer) => ready.then(() => call(op, args, transfer)), stop, models: new Map(), image: null };
      }
      return pool[i];
    };

    const load = (i, name) => {
      const w = worker(i);
      if (!w.models.has(name)) {
        const job = Promise.all([file('models/' + name + '.onnx'), FILES['models/' + name + '.txt'] ? file('models/' + name + '.txt') : null])
          .then(([onnx, chars]) => w.call('load', { name, onnx, chars }));
        w.models.set(name, job);
        job.catch(() => w.models.delete(name));
      }
      return w.models.get(name);
    };

    /** Ảnh đang làm. Có ảnh mới thì lượt đọc của ảnh cũ dừng lại. */
    let current = null;

    /** Gửi ảnh cho Worker nếu nó đang giữ ảnh khác. Phải gọi ngay trước lệnh đọc, không chờ gì ở giữa. */
    const show = (i, img) => {
      if (img !== current) throw new Error('đã có ảnh khác');
      const w = worker(i);
      if (w.image !== img) {
        w.image = img;
        const copy = img.data.slice().buffer;
        w.call('image', { buffer: copy, width: img.width, height: img.height }, [copy]).catch(() => {});
      }
    };

    /** Nạp sẵn phần luôn cần, để lúc có ảnh là chạy ngay. */
    async function warmUp() {
      await Promise.all([load(0, DET), ...Array.from({ length: size }, (_, i) => load(i, BASE))]);
    }

    /** Khung của các dòng chữ trong ảnh. */
    async function detect(img, limit) {
      current = img;
      await load(0, DET);
      show(0, img);
      return worker(0).call('detect', { name: DET, limit });
    }

    /** Đọc chữ trong từng khung bằng mô hình đã chọn, chia việc cho các Worker. */
    async function read(img, name, boxes) {
      const out = new Array(boxes.length);
      // Dòng dài làm trước để các Worker xong gần cùng lúc
      const order = boxes.map((_, i) => i).sort((a, b) => width(boxes[b]) - width(boxes[a]));
      const lanes = Math.max(1, Math.min(size, Math.ceil(boxes.length / 3)));
      await Promise.all(Array.from({ length: lanes }, async (_, i) => {
        await load(i, name);
        while (order.length) {
          const k = order.shift();
          show(i, img);
          out[k] = (await worker(i).call('read', { name, boxes: [boxes[k]] }))[0];
        }
      }));
      return out;
    }

    /** Đọc sẵn từ kho tệp của một mô hình cho lần đọc sắp tới. Kho chưa có thì thôi, không tải. */
    async function prefetch(name) {
      try {
        const cache = await caches.open(CACHE);
        const paths = ['.onnx', '.txt'].map((x) => 'models/' + name + x);
        const saved = await Promise.all(paths.map((path) => cache.match(opt.base + path)));
        if (!closed && saved.every(Boolean)) await Promise.all(paths.map(file));
      } catch (e) { /* chỉ là làm sớm, lúc cần sẽ tải lại */ }
    }

    /** Tắt các Worker để trả bộ nhớ. Tệp đang tải dở vẫn tải nốt vào kho. */
    function close() {
      closed = true;
      pool.forEach((w) => w && w.stop());
    }

    const width = (b) => (b.right - b.left) / Math.max(1, b.bottom - b.top);
    return { warmUp, detect, read, prefetch, close, size };
  }

  return { create, supported, FILES, CACHE, BASE };
});
