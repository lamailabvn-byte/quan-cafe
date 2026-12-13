// Bản 1.23 (sửa 1.23.1): lưu sẵn trang app trên máy để mở nhanh và mở được khi mất mạng.
// tool/build_web.sh điền VERSION và danh sách FILES lúc build.
const VERSION = '__QC_VERSION__';
const FILES = __QC_FILES__;
const CACHE = 'qc-app-' + VERSION;
const FONT_CACHE = 'qc-fonts';
// Không lưu: file kiểm tra bản mới, APK, file này.
const SKIP = [/\/version\.json$/, /\/update\//, /\/qc_sw\.js$/];

// Bản 1.23.1: Cloudflare chuyển /index.html sang / (redirect). Trình duyệt (Safari, Chrome)
// từ chối mở trang nếu service worker trả về bản có redirect, nên luôn chép lại thành bản "sạch".
function clean(res) {
  if (!res || !res.redirected) return Promise.resolve(res);
  return res.blob().then((b) => new Response(b, { status: res.status, statusText: res.statusText, headers: res.headers }));
}
const PAGE = new URL('./', self.registration.scope).href;

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE).then((c) => Promise.all(
      [PAGE, ...FILES].map((f) => fetch(new Request(f, { cache: 'reload' })).then((res) => {
        if (!res.ok) return;
        return clean(res).then((r) => c.put(f === PAGE ? PAGE : new URL(f, self.registration.scope).href, r));
      }).catch(() => {})),
    )),
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys.filter((k) => k.startsWith('qc-app-') && k !== CACHE).map((k) => caches.delete(k)),
      ),
    ).then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  // Chữ dự phòng (tiếng Việt) Flutter tải từ Google Fonts: lưu lại để lần sau khỏi tải.
  if (url.hostname === 'fonts.gstatic.com') {
    event.respondWith(
      caches.open(FONT_CACHE).then((c) =>
        c.match(req).then((hit) => hit || fetch(req).then((res) => {
          if (res.ok || res.type === 'opaque') c.put(req, res.clone());
          return res;
        })),
      ),
    );
    return;
  }
  if (url.origin !== self.location.origin) return; // Supabase, giọng đọc... đi thẳng mạng.
  if (SKIP.some((r) => r.test(url.pathname))) return;
  const isPage = req.mode === 'navigate';
  if (isPage) {
    // Trang chính: lấy mạng trước (luôn bản mới), mất mạng mới dùng bản lưu sẵn.
    event.respondWith(
      fetch(req).then((res) => clean(res).then((r) => {
        if (r.ok) caches.open(CACHE).then((c) => c.put(PAGE, r.clone()));
        return r;
      })).catch(() => caches.open(CACHE).then((c) => c.match(PAGE)).then((hit) => clean(hit))
        .then((hit) => hit || Response.error())),
    );
    return;
  }
  const key = url.origin + url.pathname;
  event.respondWith(
    caches.open(CACHE).then((c) =>
      c.match(key).then((hit) => (hit ? clean(hit) : fetch(req).then((res) => clean(res).then((r) => {
        if (r.ok) c.put(key, r.clone());
        return r;
      })))),
    ),
  );
});
