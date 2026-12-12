/// Thông tin kết nối Supabase. Khóa publishable được phép nằm trong app (dữ liệu được bảo vệ nhờ RLS).
/// Có thể ghi đè khi build: --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://nkneschushthcbgkkrbx.supabase.co',
);
const supabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: 'sb_publishable_ab7cb_EHWDHHtS4eNTU8Iw_hGPwnTKd',
);

bool get supabaseConfigured =>
    supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

/// Phiên bản app (khớp với "version:" trong pubspec.yaml). Dùng để kiểm tra bản mới.
const appVersion = '1.28.0';
const appBuild = 50;

/// Nơi để file update/version.json và file APK mới (cùng chỗ với bản web).
/// Bản 1.28: địa chỉ máy POS trong quán (https, chứng chỉ thật) để app mở từ link
/// chung tự dò. Bắt wifi quán thấy máy POS thì đồng bộ qua máy POS, không thì
/// đồng bộ thẳng Supabase. Để trống = không dò.
const defaultHubAutoUrl = String.fromEnvironment(
  'HUB_AUTO_URL',
  defaultValue: 'https://pos.lamphongtro.vn:8443',
);

const defaultUpdateBase = 'https://yenlancoffee.9-an-au.workers.dev';

/// Nơi để bản app Windows mới (Supabase Storage, thư mục công khai "app/windows"):
/// version.json + file .zip. Cloudflare không nhận file > 25MB nên không để ở đó.
const windowsUpdateBase = '$supabaseUrl/storage/v1/object/public/app/windows';

/// Tên app hiện trên màn hình, icon, bill.
const appName = 'Yến Lan Coffee';

/// Tên quán: bản cũ lưu sẵn 'Quán Cafe' (hoặc tên app cũ 'Coffee Yến Lan') thì coi như chưa đặt, dùng tên app.
String shopDisplayName(String? s) {
  final t = (s ?? '').trim();
  return t.isEmpty ||
          t.toLowerCase() == 'quán cafe' ||
          t.toLowerCase() == 'quan cafe' ||
          t.toLowerCase() == 'coffee yến lan'
      ? appName
      : t;
}
