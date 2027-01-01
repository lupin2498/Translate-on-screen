#!/usr/bin/env node
/* Tính trọng số nhận loại chữ cho pwa/lib/recognize.js và đo độ đúng.
 *   node train.js          học trên nửa số câu, đo trên nửa còn lại (câu và phông chữ chưa thấy)
 *   node train.js --write  học trên toàn bộ rồi ghi pwa/lib/script-weights.js
 * samples.tsv: loại chữ thật, ngôn ngữ, phông, nhóm, độ tin, chữ mà mô hình cơ bản đọc ra (ảnh vẽ từ câu mẫu).
 * han.tsv: tần suất (phần triệu) các chữ Hán thông dụng, tính từ từ điển jieba 0.42.1 (giấy phép MIT). */
'use strict';
const fs = require('fs');
const path = require('path');
const lib = path.join(__dirname, '../../pwa/lib');
const R = require(path.join(lib, 'recognize.js'));
const CLASSES = ['ok', ...R.SCRIPTS.map((s) => s.id)];
const HAN = /[\u3400-\u9fff]/;
const tsv = (f) => fs.readFileSync(path.join(__dirname, f), 'utf8').trim().split('\n').map((l) => l.split('\t'));
const rows = tsv('samples.tsv').map(([cls, lang, font, split, score, text]) => ({ cls, lang, font, split: +split, score: +score, text }));
const han = tsv('han.tsv').map(([c, n]) => [c, +n / 1e6]);
// Chữ số dính chữ cái hay gặp trên màn hình, không phải chữ lạ bị đọc nhầm
const USUAL = ['iPhone 15 Pro', '4K', '1080p60', 'MP3', '24h', '10km', '5G', '1.2M views', '350K', 'H2O', 'A4', 'B12', '2FA', 'Q3', '3D', 'v2.0.1', '12px', 'COVID19',
  '8GB', '256GB', '3rd', '21st', 'USB3', 'F1', 'PS5', '90s', '15m', '2d', '7w', 'x2', 'M3', 'GPT4', 'Web3', 'Mi11', 'S23', 'i7', '100g', '50cl', '20kg', '3x4'];

function train(data, alpha = 0.3, hanTotal = 20000) {
  const cnt = CLASSES.map(() => new Map());
  const add = (k, f, n) => cnt[k].set(f, (cnt[k].get(f) || 0) + n);
  for (const r of data) for (const f of R.features(r.text, r.score)) add(CLASSES.indexOf(r.cls), f, 1);
  for (const [c, share] of han) add(0, c, share * hanTotal);
  for (const t of USUAL) for (const f of R.features(t, 0.99)) add(0, f, 3);
  add(0, '~c9', (3 * hanTotal) / 12);
  const get = (k, f) => cnt[k].get(f) || 0;
  const vocab = [...new Set(cnt.flatMap((m) => [...m.keys()]))].filter((f) => {
    const other = CLASSES.reduce((n, _, k) => n + (k ? get(k, f) : 0), 0);
    return other + (HAN.test(f) ? 0 : get(0, f)) >= 2;
  });
  const total = cnt.map((m) => [...m.values()].reduce((a, b) => a + b, 0) + alpha * vocab.length);
  const out = {};
  for (const f of vocab) {
    const l = CLASSES.map((_, k) => Math.log((get(k, f) + alpha) / total[k]));
    const d = l.slice(1).map((x) => Math.round(10 * Math.max(HAN.test(f) ? -0.3 : -4, Math.min(5, x - l[0]))));
    if (d.some((x) => Math.abs(x) >= 5)) out[f] = d;
  }
  return out;
}

const wanted = process.argv.includes('--write');
const weights = train(wanted ? rows : rows.filter((r) => r.split === 0));
const M = R.make(weights);
const pages = new Map();
for (const r of wanted ? rows : rows.filter((x) => x.split === 1)) {
  const key = r.lang + ' ' + r.font;
  if (!pages.has(key)) pages.set(key, []);
  pages.get(key).push(r);
}
let wrong = 0;
const lines = new Map();
for (const [key, list] of pages) {
  const vote = new Map();
  for (const r of list) {
    const s = M.suspect({ chars: Array.from(r.text), score: r.score });
    const got = s ? M.SCRIPTS[s.index].id : 'ok';
    if (s) vote.set(got, (vote.get(got) || 0) + s.weight);
    const n = lines.get(r.cls) || [0, 0];
    lines.set(r.cls, [n[0] + (got === r.cls), n[1] + 1]);
  }
  const top = [...vote].sort((a, b) => b[1] - a[1])[0];
  const page = top && top[1] >= M.ENOUGH ? top[0] : 'ok';
  if (page !== list[0].cls) { wrong++; console.log(`trang ${key}: thật ${list[0].cls}, đoán ${page}`, [...vote].map(([k, v]) => `${k} ${v.toFixed(0)}`).join(', ')); }
}
console.log(`trang đúng ${pages.size - wrong}/${pages.size}; từng dòng:`, [...lines].map(([k, [a, b]]) => `${k} ${(100 * a / b).toFixed(1)}%`).join(', '));
if (wanted) {
  const keys = Object.keys(weights).sort((a, b) => a.length - b.length || (a < b ? -1 : 1));
  fs.writeFileSync(path.join(lib, 'script-weights.js'), `/* Tệp do máy tạo: node pwa-tests/scripts/train.js --write
 * Mô hình cơ bản chỉ biết chữ La-tinh và chữ Hán; gặp chữ khác nó đọc nhầm theo kiểu riêng (ví dụ "Привет" thành
 * "∏puBeT"). Mỗi đặc điểm của dòng đọc ra là một bằng chứng cho từng loại chữ: trọng số ×10, thứ tự ${CLASSES.slice(1).join(', ')};
 * khoá bắt đầu bằng "~" là đặc điểm của cả dòng. */
(function (root, data) {
  if (typeof module === 'object' && module.exports) module.exports = data;
  else (root.DMS = root.DMS || {}).scriptWeights = data;
})(typeof self === 'undefined' ? globalThis : self, {
${keys.map((k) => `  ${JSON.stringify(k)}: [${weights[k].join(', ')}],`).join('\n')}
});
`);
  console.log('đã ghi', keys.length, 'đặc điểm,', fs.statSync(path.join(lib, 'script-weights.js')).size, 'byte');
}
