import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Bản 1.27.2 đổi tên app (ProductName "quan_cafe" → "Yen Lan Coffee") nên thư mục
/// %APPDATA%\vn.quancafe\<tên> đổi theo, app mất phiếu đăng nhập Supabase
/// (shared_preferences.json). Chép file cũ sang nếu thư mục mới chưa có.
/// Dữ liệu bán hàng (Documents\quan_cafe.sqlite) không bị ảnh hưởng.
Future<void> migrateOldSupportDir() async {
  if (!Platform.isWindows) return;
  try {
    final dir = await getApplicationSupportDirectory();
    final now = File('${dir.path}\\shared_preferences.json');
    if (now.existsSync()) return;
    final old = File(
      '${dir.parent.path}\\quan_cafe\\shared_preferences.json',
    );
    if (!old.existsSync()) return;
    dir.createSync(recursive: true);
    old.copySync(now.path);
  } catch (_) {}
}
