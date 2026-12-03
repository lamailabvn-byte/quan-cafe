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
  SupabaseClient? get _client => configured ? Supabase.instance.client : null;
  String? get accountEmail => _client?.auth.currentUser?.email;
  bool get connected => accountEmail != null && shopId != null;

  Future<void> start() async {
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
      final id = await SupabaseRemote(_client!)
          .signInAndEnsureShop(email, password, shopName);
      await db.setSetting('remote_shop_id', id);
      shopId = id;
      notifyListeners();
      await syncNow();
      return lastError;
    } on AuthException catch (e) {
      return e.message.contains('Invalid login')
          ? 'Sai email hoặc mật khẩu'
          : e.message;
    } catch (e) {
      return 'Không kết nối được: $e';
    }
  }

  Future<void> disconnect() async {
    await _client?.auth.signOut();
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
