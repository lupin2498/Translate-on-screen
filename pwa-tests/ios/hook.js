/* Chèn ngay trước app.js khi chạy thử: đo từng khâu và ghi lại ảnh đưa vào bộ nhận chữ có gì trong đó. */
(() => {
  const mark = self.__mark;
  const wrap = (obj, key, name, note = () => ({})) => {
    const f = obj[key];
    obj[key] = async (...args) => {
      const from = performance.now();
      try {
        const r = await f.apply(obj, args);
        mark(name, { ms: Math.round(performance.now() - from), ...note(args, r) });
        return r;
      } catch (e) { mark(name + ' LỖI', e.message); throw e; }
    };
  };
  /** Khoảng sáng tối và số màu của vài nghìn điểm ảnh: ảnh trống thì chỉ có một màu. */
  const look = (img) => {
    let min = 255, max = 0;
    const seen = new Set();
    for (let i = 0; i < img.data.length; i += 4 * 997) { const g = img.data[i + 1]; min = Math.min(min, g); max = Math.max(max, g); seen.add(img.data[i] << 16 | g << 8 | img.data[i + 2]); }
    return `${img.width}x${img.height} sáng ${min}-${max}, ${seen.size} màu, alpha ${img.data[3]}`;
  };
  const create = DMS.ocr.create;
  DMS.ocr.create = (opt) => {
    mark('mở bộ nhận chữ');
    const e = create(opt);
    wrap(e, 'warmUp', 'nạp xong');
    wrap(e, 'detect', 'dò khung', (a, r) => ({ khung: r.length }));
    wrap(e, 'read', 'đọc', (a) => ({ mo_hinh: a[1], dong: a[2].length }));
    const close = e.close;
    e.close = () => { mark('tắt bộ nhận chữ'); close(); };
    return e;
  };
  wrap(DMS.recognize, 'readPage', 'nhận chữ', (a, r) => ({ anh: look(a[1]), dong: r.length, chu: r.slice(0, 4).map((l) => l.chars.join('')).join(' | ') }));
  wrap(DMS.translate, 'translatePage', 'dịch', (a, r) => ({ doan: r.length }));
  const draw = DMS.overlay.draw;
  DMS.overlay.draw = (...a) => { const from = performance.now(); const r = draw(...a); mark('vẽ', { ms: Math.round(performance.now() - from) }); return r; };
})();
