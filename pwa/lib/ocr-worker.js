/* Bộ nhận chữ PP-OCR chạy trong Worker (ONNX Runtime, WebAssembly). Trang chính điều khiển qua lib/ocr.js
 * và gửi sẵn các tệp, Worker không tự tải gì ngoài mã của nó. */
'use strict';

importScripts('../vendor/ort/ort.wasm.min.js', 'ocr-core.js' + location.search);

const core = self.DMS.ocrCore;
const models = new Map();
let image = null;

async function run(session, data, dims) {
  const out = await session.run({ [session.inputNames[0]]: new ort.Tensor('float32', data, dims) });
  return out[session.outputNames[0]];
}

const OPS = {
  /** Mã WebAssembly đã biên dịch sẵn, dùng chung cho mọi Worker: mở nhanh hơn và đỡ tốn bộ nhớ hơn là mỗi Worker tự biên dịch. */
  start({ module }) {
    ort.env.logLevel = 'error';
    ort.env.wasm.numThreads = 1;
    ort.env.wasm.wasmPaths = { 'ort-wasm-simd.wasm': URL.createObjectURL(new Blob([])) };
    WebAssembly.instantiateStreaming = async (response, imports) => ({ module, instance: await WebAssembly.instantiate(module, imports) });
  },

  async load({ name, onnx, chars }) {
    if (models.has(name)) return;
    const session = await ort.InferenceSession.create(onnx, { executionProviders: ['wasm'], graphOptimizationLevel: 'all', logSeverityLevel: 3 });
    models.set(name, { session, chars: chars && core.charTable(new TextDecoder().decode(chars)) });
  },

  image({ buffer, width, height }) {
    image = { rgba: new Uint8ClampedArray(buffer), width, height };
  },

  async detect({ name, limit }) {
    const { width: W, height: H } = core.detSize(image.width, image.height, limit);
    const x = core.toTensor(image.rgba, image.width, 0, 0, image.width, image.height, W, H, core.DET.mean, core.DET.std);
    const map = await run(models.get(name).session, x, [1, 3, H, W]);
    return core.boxesFromMap(map.data, W, H, image.width, image.height);
  },

  async read({ name, boxes }) {
    const { session, chars } = models.get(name);
    const out = [];
    for (const b of boxes) {
      let w = b.right - b.left;
      let h = b.bottom - b.top;
      let src = image.rgba, srcW = image.width, x0 = b.left, y0 = b.top;
      if (h >= 1.5 * w) {
        const r = core.rotateCrop(src, srcW, x0, y0, w, h);
        src = r.data; srcW = w = r.width; h = r.height; x0 = y0 = 0;
      }
      const W = core.recWidth(w, h);
      const x = core.toTensor(src, srcW, x0, y0, w, h, W, core.REC.height, core.REC.mean, core.REC.std);
      const y = await run(session, x, [1, 3, core.REC.height, W]);
      out.push(core.decode(y.data, y.dims[1], y.dims[2], chars));
    }
    return out;
  },
};

// Lần lượt từng việc: một phiên ONNX không chạy chồng hai lượt được
let chain = Promise.resolve();
self.onmessage = ({ data: m }) => {
  chain = chain.then(async () => {
    try {
      postMessage({ id: m.id, result: await OPS[m.op](m) });
    } catch (e) {
      postMessage({ id: m.id, error: String((e && e.message) || e) });
    }
  });
};
