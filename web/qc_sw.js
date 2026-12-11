// Bản 1.23: lưu sẵn trang app trên máy để mở nhanh và mở được khi mất mạng.
// tool/build_web.sh điền VERSION và danh sách FILES lúc build.
const VERSION = '__QC_VERSION__';
const FILES = __QC_FILES__;
const CACHE = 'qc-app-' + VERSION;
const FONT_CACHE = 'qc-fonts';
// Không lưu: file kiểm tra bản mới, APK, file này.
const SKIP = [/\/version\.json$/, /\/update\//, /\/qc_sw\.js$/];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE).then((c) => c.addAll(FILES.map((f) => new Request(f, { cache: 'reload' })))),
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
  const key = isPage ? new URL('index.html', self.registration.scope).href : url.origin + url.pathname;
  event.respondWith(
    caches.open(CACHE).then((c) =>
      c.match(key).then((hit) => hit || fetch(req).then((res) => {
        if (res.ok) c.put(key, res.clone());
        return res;
      })),
    ),
  );
});
