import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../sync/remote.dart';

/// Máy chủ trong quán (máy POS chạy app Windows) — phía điện thoại / web gọi vào.
///
/// Điện thoại mở app bằng địa chỉ của máy POS (vd. http://192.168.1.50:8080) nên
/// gọi được thẳng vào máy POS qua wifi quán, không cần internet. Máy POS lo đẩy
/// mọi thứ lên Supabase khi có mạng.
class HubRemote implements SyncRemote {
  HubRemote(this.base, this.token, {http.Client? client})
    : _http = client ?? http.Client();

  /// vd. http://192.168.1.50:8080 (không có dấu / ở cuối).
  final String base;
  final String token;
  final http.Client _http;

  static const timeout = Duration(seconds: 15);

  Map<String, String> get _headers => {
    'content-type': 'application/json',
    'x-hub-token': token,
  };

  Uri _u(String path, [Map<String, String>? q]) =>
      Uri.parse('$base$path').replace(queryParameters: q);

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return;
    final r = await _http
        .post(
          _u('/api/hub/upsert/$table'),
          headers: _headers,
          body: jsonEncode(rows),
        )
        .timeout(timeout);
    _check(r);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchChanges(
    String table,
    String shopId,
    String? since,
    int limit,
  ) async {
    final r = await _http
        .get(
          _u('/api/hub/changes/$table', {'since': ?since, 'limit': '$limit'}),
          headers: _headers,
        )
        .timeout(timeout);
    _check(r);
    return [
      for (final x in jsonDecode(utf8.decode(r.bodyBytes)) as List)
        Map<String, dynamic>.from(x as Map),
    ];
  }

  /// Chờ máy chủ báo có thay đổi mới (tối đa ~25 giây). Trả về mốc mới và các bảng đã đổi.
  Future<({int seq, List<String> tables})> waitChanges(int since) async {
    final r = await _http
        .get(_u('/api/hub/wait', {'since': '$since'}), headers: _headers)
        .timeout(const Duration(seconds: 40));
    _check(r);
    final m = jsonDecode(r.body) as Map;
    return (
      seq: (m['seq'] as num).toInt(),
      tables: [for (final t in m['tables'] as List) '$t'],
    );
  }

  /// Gửi lệnh in sang máy POS, máy POS in bằng máy in của nó.
  Future<String> print(String kind, Map<String, dynamic> data) async {
    final r = await _http
        .post(
          _u('/api/hub/print'),
          headers: _headers,
          body: jsonEncode({'kind': kind, 'data': data}),
        )
        .timeout(const Duration(seconds: 30));
    _check(r);
    return 'Đã in ở máy tính tiền';
  }

  static void _check(http.Response r) {
    if (r.statusCode >= 200 && r.statusCode < 300) return;
    var msg = r.body;
    try {
      msg = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['error'] as String;
    } catch (_) {}
    throw HubException(r.statusCode, msg);
  }

  /// Đăng nhập bằng tên đăng nhập + mật khẩu nhân viên. Máy POS kiểm tra mật khẩu
  /// trên dữ liệu của nó (không cần internet).
  static Future<HubLogin> login(
    String base,
    String username,
    String password, {
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    final r = await c
        .post(
          Uri.parse('$base/api/hub/login'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'username': username, 'password': password}),
        )
        .timeout(timeout);
    _check(r);
    final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
    return HubLogin(
      shopId: m['shop_id'] as String,
      token: m['token'] as String,
      shopName: m['shop_name'] as String? ?? '',
    );
  }

  /// Hỏi nhanh máy POS còn sống không (dùng để tự dò, chờ tối đa vài giây).
  static Future<Map<String, dynamic>> info(
    String base, {
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    try {
      final r = await c
          .get(Uri.parse('$base/api/hub/info'))
          .timeout(const Duration(seconds: 4));
      _check(r);
      return Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    } finally {
      if (client == null) c.close();
    }
  }

  /// Xin vé bằng mã băm mật khẩu đã có trong máy (máy đã vào quán qua Supabase).
  static Future<HubLogin> loginWithHash(
    String base,
    String staffId,
    String passwordHash, {
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    try {
      final r = await c
          .post(
            Uri.parse('$base/api/hub/login'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({
              'staff_id': staffId,
              'password_hash': passwordHash,
            }),
          )
          .timeout(timeout);
      _check(r);
      final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
      return HubLogin(
        shopId: m['shop_id'] as String,
        token: m['token'] as String,
        shopName: m['shop_name'] as String? ?? '',
      );
    } finally {
      if (client == null) c.close();
    }
  }

  /// Địa chỉ máy chủ POS khi app web được mở từ chính máy POS (http://IP:cổng).
  /// Mở bằng link Cloudflare / localhost thì không phải chế độ máy chủ.
  static String? detectFromPage() {
    if (!kIsWeb) return null;
    final u = Uri.base;
    if (!isHubHost(u.host)) return null;
    return u.origin;
  }

  static bool isHubHost(String host) {
    final h = host.toLowerCase();
    if (h.isEmpty || h == 'localhost' || h == '127.0.0.1') return false;
    final cloud = Uri.tryParse(defaultUpdateBase)?.host;
    if (h == cloud ||
        h.endsWith('.workers.dev') ||
        h.endsWith('.pages.dev') ||
        h.endsWith('.netlify.app') ||
        h.endsWith('lamphongtro.vn')) {
      return false;
    }
    // Địa chỉ trong mạng nội bộ: 192.168.x.x, 10.x.x.x, 172.16-31.x.x, hoặc tên máy .local
    final ip = RegExp(r'^(\d+)\.(\d+)\.\d+\.\d+$').firstMatch(h);
    if (ip != null) {
      final a = int.parse(ip.group(1)!), b = int.parse(ip.group(2)!);
      return a == 10 ||
          (a == 192 && b == 168) ||
          (a == 172 && b >= 16 && b <= 31);
    }
    return h.endsWith('.local') || !h.contains('.');
  }
}

class HubLogin {
  const HubLogin({
    required this.shopId,
    required this.token,
    required this.shopName,
  });
  final String shopId;
  final String token;
  final String shopName;
}

class HubException implements Exception {
  HubException(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => 'Máy chủ POS: $message';
}
