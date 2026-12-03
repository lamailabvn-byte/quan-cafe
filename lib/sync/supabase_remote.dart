import 'package:supabase_flutter/supabase_flutter.dart';

import 'remote.dart';

class SupabaseRemote implements SyncRemote {
  SupabaseRemote(this.client);
  final SupabaseClient client;

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    await client.from(table).upsert(rows, onConflict: 'id');
  }

  @override
  Future<List<Map<String, dynamic>>> fetchChanges(
    String table,
    String shopId,
    String? since,
    int limit,
  ) async {
    var q = client.from(table).select().eq('shop_id', shopId);
    if (since != null) q = q.gte('server_updated_at', since);
    return List<Map<String, dynamic>>.from(
      await q.order('server_updated_at', ascending: true).limit(limit),
    );
  }

  /// Đăng nhập tài khoản quán rồi lấy (hoặc tạo) quán.
  Future<String> signInAndEnsureShop(
    String email,
    String password,
    String shopName,
  ) async {
    await client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    final id = await client.rpc('ensure_shop', params: {'p_name': shopName});
    return id as String;
  }
}
