import 'dart:convert';

import 'package:http/http.dart' as http;

/// In từ bản web qua app "QuanCafe-In" chạy trên máy tính tiền Windows (kể cả Win 7).
/// App đó mở cổng http://127.0.0.1:17777 và đẩy lệnh in thẳng ra máy in USB.
class BridgePrinter {
  static const base = 'http://127.0.0.1:17777';

  /// App in có đang chạy trên máy này không.
  static Future<bool> available() async {
    try {
      final r = await http
          .get(Uri.parse('$base/'))
          .timeout(const Duration(seconds: 2));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<List<String>> list() async {
    final r = await http
        .get(Uri.parse('$base/printers'))
        .timeout(const Duration(seconds: 4));
    final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (r.statusCode != 200) throw StateError('${j['error']}');
    return [for (final p in (j['printers'] as List? ?? [])) '$p'];
  }

  static Future<void> printRaw(String printer, List<int> bytes) async {
    final http.Response r;
    try {
      r = await http
          .post(
            Uri.parse('$base/print')
                .replace(queryParameters: {'printer': printer}),
            headers: {'Content-Type': 'application/octet-stream'},
            body: bytes,
          )
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw StateError(
        'Chưa bật app in QuanCafe-In trên máy tính tiền. Mở QuanCafe-In.exe rồi in lại.',
      );
    }
    if (r.statusCode != 200) {
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      throw StateError('${j['error']}');
    }
  }
}
