/* Đọc ảnh nằm sau dấu # của link (Phím tắt trên iPhone ghép ảnh Base64 vào đó).
 * Phần sau dấu # không bao giờ được trình duyệt gửi lên máy chủ, nên ảnh chỉ ở trên máy. */
(function (root, make) {
  const api = make();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else (root.DMS = root.DMS || {}).link = api;
})(typeof self === 'undefined' ? globalThis : self, function () {
  'use strict';

  const PREFIX = /^(?:img|image|anh|i)=/i;
  const DATA_URL = /^data:([a-z]+\/[a-z0-9.+-]+)?(?:;[a-z0-9=._-]+)*;base64,/i;
  /** Dưới mức này không thể là ảnh chụp màn hình: coi như neo bình thường ("#huong-dan"). */
  const MIN_CHARS = 200;

  /** Loại ảnh theo byte đầu tệp; null nếu không phải ảnh trình duyệt mở được. */
  function sniff(b) {
    const ascii = (from, to) => String.fromCharCode(...b.subarray(from, to));
    if (b.length < 12) return null;
    if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return 'image/jpeg';
    if (b[0] === 0x89 && ascii(1, 4) === 'PNG') return 'image/png';
    if (ascii(0, 4) === 'RIFF' && ascii(8, 12) === 'WEBP') return 'image/webp';
    if (ascii(0, 4) === 'GIF8') return 'image/gif';
    if (ascii(4, 8) === 'ftyp') return /^(avif|avis)/.test(ascii(8, 12)) ? 'image/avif' : 'image/heic';
    return null;
  }

  /** Ảnh bị cắt cụt: JPEG/PNG phải có phần kết ở cuối tệp (cho phép thừa vài byte). */
  function isTruncated(bytes, type) {
    const tail = bytes.subarray(Math.max(0, bytes.length - 64));
    if (type === 'image/jpeg') {
      for (let i = tail.length - 2; i >= 0; i--) if (tail[i] === 0xff && tail[i + 1] === 0xd9) return false;
      return true;
    }
    if (type === 'image/png') return !String.fromCharCode(...tail).includes('IEND');
    return false;
  }

  /** Chuẩn hoá Base64: nhận cả bản mã hoá %, kiểu URL (-_), có xuống dòng, "+" bị đổi thành dấu cách. */
  function normalizeBase64(text) {
    let s = text;
    if (s.includes('%')) {
      try { s = decodeURIComponent(s); } catch (e) { s = s.replace(/%0[AD]/gi, '').replace(/%2B/gi, '+').replace(/%2F/gi, '/').replace(/%3D/gi, '='); }
    }
    if (/ /.test(s) && !/[\r\n\t]/.test(s) && !s.includes('+')) s = s.replace(/ /g, '+');
    s = s.replace(/\s+/g, '').replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '');
    return s;
  }

  /**
   * @param {string} hash location.hash (có hoặc không có dấu #)
   * @returns {null | {bytes: Uint8Array, type: string, truncated: boolean} | {error: string}}
   *   null = link không mang ảnh; error = có dữ liệu nhưng không đọc được.
   */
  function parse(hash) {
    let s = String(hash || '').replace(/^#/, '');
    if (!s) return null;
    const named = PREFIX.test(s);
    if (named) s = s.replace(PREFIX, '');
    if (/^data(?::|%3A)/i.test(s)) {
      if (!DATA_URL.test(s)) { try { s = decodeURIComponent(s); } catch (e) { /* giữ nguyên */ } }
      if (!DATA_URL.test(s)) return { error: 'format' };
      s = s.replace(DATA_URL, '');
    }
    const b64 = normalizeBase64(s);
    if (b64.length < MIN_CHARS) {
      // Link có chủ ý mang ảnh nhưng gần như rỗng: Base64 bị cắt ở dấu xuống dòng đầu tiên
      const looksCut = named || /^(?:\/9j\/|iVBOR|UklGR)/.test(b64);
      return looksCut ? { error: 'cut' } : null;
    }
    if (!/^[A-Za-z0-9+/]+$/.test(b64)) return { error: 'format' };
    let binary;
    try { binary = atob(b64.length % 4 === 1 ? b64.slice(0, -1) : b64); } catch (e) { return { error: 'format' }; }
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    const type = sniff(bytes);
    if (!type) return { error: 'format' };
    return { bytes, type, truncated: isTruncated(bytes, type) };
  }

  const MESSAGES = {
    empty: 'Link chưa kèm ảnh. Trong Phím tắt, mở tác vụ URL rồi chèn biến “Đã mã hóa Base64” ngay sau dấu #.',
    cut: 'Ảnh trong link bị cắt mất. Trong Phím tắt, mở tác vụ “Mã hóa Base64” rồi chọn Dấu xuống dòng: Không có.',
    format: 'Dữ liệu sau dấu # không phải là ảnh. Kiểm tra lại các bước trong Phím tắt.',
  };

  return { parse, sniff, isTruncated, normalizeBase64, MESSAGES };
});
