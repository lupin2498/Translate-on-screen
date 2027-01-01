/* Vẽ bản dịch lên một canvas trong suốt đặt đè lên ảnh: mỗi khối có nền cùng màu nền cũ và chữ cùng màu chữ cũ. */
(function () {
  'use strict';
  const L = DMS.layout;
  const FONT = '-apple-system, system-ui, "Segoe UI", Roboto, "Noto Sans", sans-serif';
  const font = (size, bold) => `${bold ? 600 : 400} ${size}px ${FONT}`;
  const css = (c) => `rgb(${c[0] | 0}, ${c[1] | 0}, ${c[2] | 0})`;

  /** Xuống dòng theo từ; từ dài hơn cả dòng (link, tên tệp) thì cắt theo ký tự. */
  function wrapper(ctx) {
    return (text, size, width, bold) => {
      ctx.font = font(size, bold);
      const measure = (s) => ctx.measureText(s).width;
      const lines = [];
      let widest = 0;
      const push = (s) => { lines.push(s); widest = Math.max(widest, measure(s)); };
      for (const part of text.split('\n')) {
        let line = '';
        for (let word of part.split(/\s+/).filter(Boolean)) {
          const joined = line ? line + ' ' + word : word;
          if (measure(joined) <= width) { line = joined; continue; }
          if (line) push(line);
          while (measure(word) > width && word.length > 1) {
            let n = word.length - 1;
            while (n > 1 && measure(word.slice(0, n)) > width) n--;
            push(word.slice(0, n));
            word = word.slice(n);
          }
          line = word;
        }
        if (line) push(line);
      }
      return { lines, width: widest };
    };
  }

  /**
   * @param {HTMLCanvasElement} canvas  lớp đè lên ảnh, cùng tỉ lệ với ảnh
   * @param {ImageData} img  điểm ảnh của ảnh gốc
   * @param {Array} items  khối đã dịch
   * @param {Array} blockers  khung chữ không dịch
   * @param {number} scale  phóng to để chữ sắc nét trên màn hình điện thoại
   */
  function draw(canvas, img, items, blockers, scale) {
    canvas.width = Math.round(img.width * scale);
    canvas.height = Math.round(img.height * scale);
    const ctx = canvas.getContext('2d');
    ctx.setTransform(scale, 0, 0, scale, 0, 0);
    const boxes = L.place(items, img, wrapper(ctx), blockers);
    for (const b of boxes) {
      ctx.fillStyle = css(b.background);
      const r = b.flat ? 0 : Math.min(3 * b.pad, (b.bottom - b.top) / 4);
      ctx.beginPath();
      if (r && ctx.roundRect) ctx.roundRect(b.left, b.top, b.right - b.left, b.bottom - b.top, r);
      else ctx.rect(b.left, b.top, b.right - b.left, b.bottom - b.top);
      ctx.fill();
    }
    ctx.textBaseline = 'alphabetic';
    for (const b of boxes) {
      ctx.font = font(b.size, b.bold);
      ctx.fillStyle = css(b.color);
      ctx.textAlign = b.align;
      const x = b.align === 'center' ? (b.left + b.right) / 2 : b.align === 'right' ? b.right - b.pad : b.left + b.pad;
      const top = (b.top + b.bottom - b.pitch * b.lines.length) / 2;
      b.lines.forEach((line, i) => ctx.fillText(line, x, top + b.pitch * (i + 0.5) + 0.36 * b.size));
    }
    ctx.setTransform(1, 0, 0, 1, 0, 0);
    return boxes;
  }

  DMS.overlay = { draw, wrapper };
})();
