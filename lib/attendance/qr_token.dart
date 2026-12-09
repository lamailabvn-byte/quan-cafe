import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Mã QR chấm công: máy quán hiện mã đổi mỗi 30 giây, nhân viên quét bằng điện thoại.
/// Mã gồm số thứ tự khung 30 giây + chữ ký từ khóa riêng của quán, nên không tự
/// tạo được mã, và mã chụp lại chỉ dùng được trong khoảng 2 phút.
class AttendanceQr {
  static const period = 30; // giây
  static const tolerance =
      4; // số khung lệch cho phép (đồng hồ 2 máy lệch nhau)
  static const prefix = 'QCCC1';

  static int windowOf(DateTime t) => t.millisecondsSinceEpoch ~/ 1000 ~/ period;

  /// Số giây còn lại trước khi mã đổi.
  static int secondsLeft(DateTime t) =>
      period - (t.millisecondsSinceEpoch ~/ 1000) % period;

  static String _sign(String shopKey, int window) => sha256
      .convert(utf8.encode('quancafe-chamcong|$shopKey|$window'))
      .toString()
      .substring(0, 16);

  static String make(String shopKey, DateTime now) {
    final w = windowOf(now);
    return '$prefix|$w|${_sign(shopKey, w)}';
  }

  /// Kiểm tra mã vừa quét. Trả về số khung của mã nếu hợp lệ, null nếu sai / hết hạn.
  static int? verify(String shopKey, String code, DateTime now) {
    final p = code.trim().split('|');
    if (p.length != 3 || p[0] != prefix) return null;
    final w = int.tryParse(p[1]);
    if (w == null) return null;
    if ((w - windowOf(now)).abs() > tolerance) return null;
    if (_sign(shopKey, w) != p[2]) return null;
    return w;
  }
}
