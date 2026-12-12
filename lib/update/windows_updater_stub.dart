import 'package:flutter/foundation.dart';

/// Bản web/khác: không có tự cập nhật kiểu Windows.
class WindowsUpdater extends ChangeNotifier {
  WindowsUpdater._();
  static final WindowsUpdater instance = WindowsUpdater._();
  static bool get supported => false;
  String? readyVersion;
  String? readyNotes;
  String status = '';
  static Future<bool> applyPendingOnStart() async => false;
  void start() {}
  Future<String> checkNow({bool manual = false}) async => '';
  Future<void> applyNow() async {}
}
