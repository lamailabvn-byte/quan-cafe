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
const appVersion = '1.13.1';
const appBuild = 27;

/// Nơi để file update/version.json và file APK mới (cùng chỗ với bản web).
const defaultUpdateBase = 'https://effervescent-capybara-f13e1b.netlify.app';

/// Tên app hiện trên màn hình, icon, bill.
const appName = 'Coffee Yến Lan';

/// Tên quán: bản cũ lưu sẵn 'Quán Cafe' thì coi như chưa đặt, dùng tên app.
String shopDisplayName(String? s) {
  final t = (s ?? '').trim();
  return t.isEmpty ||
          t.toLowerCase() == 'quán cafe' ||
          t.toLowerCase() == 'quan cafe'
      ? appName
      : t;
}
