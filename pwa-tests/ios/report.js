/* Chèn vào đầu trang thật khi chạy thử: gửi về máy chủ thử những gì người dùng thấy (trạng thái, chữ gốc, bản dịch, thời gian). */
(() => {
  const doc = Math.random().toString(36).slice(2, 8);
  const link = location.hash.length;
  const query = location.search;
  const steps = [];
  const errors = [];
  // Mốc thời gian từng khâu (hook.js ghi thêm): [lúc nào, việc gì, chi tiết]
  const marks = self.__marks = [];
  const mark = self.__mark = (what, more) => marks.push([Math.round(performance.now()), what, more === undefined ? '' : more]);
  addEventListener('hashchange', () => mark('link mới', location.hash.length));
  document.addEventListener('visibilitychange', () => mark(document.hidden ? 'rời trang' : 'quay lại'));
  addEventListener('error', (e) => errors.push(String(e.message)));
  addEventListener('unhandledrejection', (e) => errors.push('promise: ' + (e.reason && e.reason.message)));
  const $ = (id) => document.getElementById(id);
  let last = '';
  const send = () => {
    const c = $('canvas');
    fetch('/__report', { method: 'POST', body: JSON.stringify({
      test: 'page', doc, link, query, view: document.body.dataset.view, kind: $('bar').dataset.kind, status: $('status').textContent, steps: steps.slice(-12), errors, marks: marks.slice(-60),
      photo: $('photo').naturalWidth + 'x' + $('photo').naturalHeight, canvas: c.width + 'x' + c.height, screen: innerWidth + 'x' + innerHeight + '@' + devicePixelRatio,
      tabs: history.length, retry: !$('retry').hidden, cores: navigator.hardwareConcurrency,
      rows: [...document.querySelectorAll('#results li')].map((l) => [l.querySelector('.original').textContent, l.querySelector('.translated').textContent]),
    }) });
  };
  addEventListener('DOMContentLoaded', () => {
    const look = () => {
      const now = $('bar').dataset.kind + ' ' + $('status').textContent;
      if (now === last) return;
      last = now;
      // Tiến độ tải: chỉ giữ dòng đầu và dòng cuối
      if (/Đang tải/.test(now) && steps.length > 1 && steps.slice(-2).every((s) => /Đang tải/.test(s))) steps.pop();
      steps.push(Math.round(performance.now()) + ' ' + now);
      if ($('bar').dataset.kind !== 'busy') setTimeout(send, 50);
    };
    new MutationObserver(look).observe($('bar'), { attributes: true, subtree: true, childList: true, characterData: true });
    look();
    // Không báo gì sau 40 giây: gửi trạng thái đang kẹt
    setTimeout(() => { if ($('bar').dataset.kind === 'busy') send(); }, 40000);
  });
})();
