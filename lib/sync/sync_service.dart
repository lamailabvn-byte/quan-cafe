import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../data/database.dart';
import 'supabase_remote.dart';
import 'sync_engine.dart';

/// Chạy đồng bộ định kỳ và cho giao diện biết trạng thái.
class SyncService extends ChangeNotifier {
  SyncService(this.db);

  final AppDatabase db;
  Timer? _timer;
  bool _running = false;
  DateTime? lastSyncAt;
  String? lastError;
  SyncResult? lastResult;
  String? shopId;

  static const interval = Duration(minutes: 1);

  bool get configured => supabaseConfigured;
  bool get running => _running;
  SupabaseClient? get _client {
    if (!configured) return null;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null; // chưa khởi tạo (chạy thử / test)
    }
  }

  String? get accountEmail {
    final e = _client?.auth.currentUser?.email;
    return e == null || e.isEmpty ? null : e;
  }

  /// Máy vào quán bằng tên đăng nhập của nhân viên / chủ quán (không phải email Admin).
  bool get isStaffDevice =>
      _client?.auth.currentUser != null && accountEmail == null;

  /// Dòng mô tả tài khoản đang dùng trên máy.
  String? get accountLabel =>
      accountEmail ?? (isStaffDevice ? 'máy nhân viên (tên đăng nhập)' : null);

  bool get connected => _client?.auth.currentUser != null && shopId != null;

  /// 'offline' khi người dùng chọn dùng không cần tài khoản.
  String? accountMode;
  bool get offlineMode => accountMode == 'offline';

  Future<void> setOfflineMode(bool offline) async {
    accountMode = offline ? 'offline' : null;
    await db.setSetting('account_mode', offline ? 'offline' : '');
    notifyListeners();
  }

  /// Đăng ký tài khoản quán mới. Trả về null nếu thành công và đã kết nối,
  /// hoặc câu thông báo (cần xác nhận email, lỗi...).
  Future<String?> signUp(String email, String password, String shopName) async {
    if (!configured) return 'App chưa được cấu hình Supabase';
    try {
      final res = await _client!.auth.signUp(
        email: email.trim(),
        password: password,
        data: {'shop_name': shopName.trim()},
      );
      if (res.session == null) {
        return 'CONFIRM:Đã gửi email xác nhận tới ${email.trim()}. '
            'Mở email, bấm vào link xác nhận rồi quay lại chọn Đăng nhập.';
      }
      return await _afterSignIn(shopName);
    } on AuthException catch (e) {
      final m = e.message.toLowerCase();
      if (m.contains('already registered') ||
          m.contains('already been registered')) {
        return 'Email này đã có tài khoản, hãy chọn Đăng nhập';
      }
      if (m.contains('password')) return 'Mật khẩu cần ít nhất 6 ký tự';
      return e.message;
    } catch (e) {
      return 'Không kết nối được, kiểm tra mạng: $e';
    }
  }

  Future<String?> _afterSignIn(String shopName) async {
    // Tên quán nhập lúc đăng ký được lưu kèm tài khoản (dùng khi phải xác nhận email rồi mới đăng nhập).
    if (shopName.trim().isEmpty) {
      shopName =
          (_client!.auth.currentUser?.userMetadata?['shop_name'] as String?) ??
          '';
    }
    if (shopName.trim().isNotEmpty &&
        (await db.getSetting('shop_name') ?? '').isEmpty) {
      await db.setSetting('shop_name', shopName.trim());
    }
    final id = await _client!.rpc(
      'ensure_shop',
      params: {'p_name': shopName},
    ) as String;
    await db.setSetting('remote_shop_id', id);
    shopId = id;
    accountMode = null;
    await db.setSetting('account_mode', '');
    notifyListeners();
    await syncNow();
    return lastError;
  }

  Future<String?> resetPassword(String email) async {
    try {
      await _client!.auth.resetPasswordForEmail(email.trim());
      return null;
    } catch (e) {
      return '$e';
    }
  }

  Future<void> start() async {
    accountMode = await db.getSetting('account_mode');
    if (!configured) return;
    shopId = await db.getSetting('remote_shop_id');
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => syncNow());
    notifyListeners();
    unawaited(syncNow());
  }

  Future<String?> connect(
    String email,
    String password,
    String shopName,
  ) async {
    if (!configured) return 'App chưa được cấu hình Supabase';
    try {
      await _client!.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      return await _afterSignIn(shopName);
    } on AuthException catch (e) {
      if (e.message.contains('Invalid login')) return 'Sai email hoặc mật khẩu';
      if (e.message.toLowerCase().contains('not confirmed')) {
        return 'Email chưa được xác nhận. Mở email và bấm link xác nhận trước.';
      }
      return e.message;
    } catch (e) {
      return 'Không kết nối được: $e';
    }
  }

  /// Nhân viên / chủ quán đăng nhập bằng tên đăng nhập + mật khẩu trên máy chưa vào quán
  /// (hoặc để gắn máy với người vừa đăng nhập). Server kiểm tra mật khẩu rồi cho máy
  /// vào quán. Trả về null nếu thành công, hoặc câu báo lỗi.
  Future<String?> staffLogin(String username, String password) async {
    final client = _client;
    if (!configured || client == null) {
      return 'App chưa được cấu hình Supabase';
    }
    try {
      if (client.auth.currentUser == null) {
        await client.auth.signInAnonymously();
      }
      final res = await client.rpc(
        'staff_login',
        params: {'p_username': username.trim(), 'p_password': password},
      );
      final row =
          (res is List ? (res.isEmpty ? null : res.first) : res) as Map?;
      if (row == null || row['shop_id'] == null) {
        return 'Sai tên đăng nhập hoặc mật khẩu';
      }
      final sid = row['shop_id'] as String;
      final old = await db.getSetting('remote_shop_id');
      if (old != null && old.isNotEmpty && old != sid) {
        // Máy đang chứa dữ liệu quán khác: đẩy nốt rồi xóa để không trộn dữ liệu.
        await syncNow();
        await db.resetLocalShopData();
      }
      await db.setSetting('remote_shop_id', sid);
      shopId = sid;
      accountMode = null;
      await db.setSetting('account_mode', '');
      notifyListeners();
      await syncNow();
      return lastError;
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('anonymous')) {
        return 'Server chưa bật đăng nhập cho nhân viên. Admin vào Supabase > '
            'Authentication > Sign In / Providers, bật "Allow anonymous sign-ins".';
      }
      return e.message;
    } on PostgrestException catch (e) {
      if (e.message.contains('staff_login') || e.code == 'PGRST202') {
        return 'Server chưa cập nhật. Admin cần chạy file nâng cấp SQL mới nhất.';
      }
      if (e.message.contains('SAI_DANG_NHAP')) {
        return 'Sai tên đăng nhập hoặc mật khẩu';
      }
      if (e.message.contains('DA_NGHI')) {
        return 'Tài khoản này đã bị khóa. Liên hệ Admin.';
      }
      return e.message;
    } catch (e) {
      return 'Không kết nối được, kiểm tra mạng: $e';
    }
  }

  /// Hỏi server xem tên đăng nhập đã có người dùng chưa (ở mọi quán). null = không hỏi được.
  Future<bool?> usernameTaken(String username, String staffId) async {
    if (!connected) return null;
    try {
      final r = await _client!.rpc(
        'username_taken',
        params: {'p_username': username.trim(), 'p_staff_id': staffId},
      );
      return r == true;
    } catch (_) {
      return null;
    }
  }

  Future<void> disconnect() async {
    await _client?.auth.signOut();
    notifyListeners();
  }

  /// Đổi tài khoản quán: đẩy nốt dữ liệu lên, thoát tài khoản, xóa dữ liệu quán cũ trên máy
  /// để không bị trộn sang quán mới. Sau đó app hiện màn Đăng nhập / Đăng ký tài khoản quán.
  Future<void> switchShopAccount() async {
    await syncNow();
    try {
      await _client?.auth.signOut();
    } catch (_) {}
    shopId = null;
    accountMode = null;
    lastSyncAt = null;
    lastError = null;
    await db.resetLocalShopData();
    notifyListeners();
  }

  Future<void> syncNow() async {
    if (_running || !connected) return;
    _running = true;
    notifyListeners();
    try {
      lastResult = await SyncEngine(
        db,
        SupabaseRemote(_client!),
        shopId!,
      ).run();
      lastSyncAt = DateTime.now();
      lastError = null;
    } catch (e) {
      lastError = '$e';
      debugPrint('Đồng bộ lỗi: $e');
    } finally {
      _running = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
