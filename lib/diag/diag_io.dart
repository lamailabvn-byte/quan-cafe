import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

/// Nhật ký chẩn đoán cho app Windows trên máy POS (bản 1.28.7):
/// - Một luồng canh riêng: nếu màn hình không phản hồi quá 8 giây thì ghi lại
///   "app treo" kèm việc đang làm dở (in phiếu, đồng bộ...), và ghi khi hết treo.
/// - Ghi các lỗi bất ngờ của app.
/// - Ghi nhớ phím bấm gần nhất app nhận được (xem ở Cài đặt) để kiểm tra bàn phím.
/// File: %LOCALAPPDATA%\CoffeeYenLan\logs\nhat-ky.txt
class Diag {
  static const _stepChars = 120;
  static Pointer<Int64>? _beat;
  static Pointer<Int64>? _touch;
  static Pointer<Uint16>? _step;
  static String? _path;

  static String? get logPath => _path;
  static String lastKey = '';
  static DateTime? lastKeyAt;

  static void start() {
    if (!Platform.isWindows || _beat != null) return;
    try {
      final base =
          Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path;
      final dir = Directory('$base\\CoffeeYenLan\\logs');
      dir.createSync(recursive: true);
      _path = '${dir.path}\\nhat-ky.txt';
      _trim();
      final beat = _beat = calloc<Int64>();
      final touch = _touch = calloc<Int64>();
      final step = _step = calloc<Uint16>(_stepChars + 1);
      beat.value = DateTime.now().millisecondsSinceEpoch;
      Timer.periodic(const Duration(seconds: 1), (_) {
        beat.value = DateTime.now().millisecondsSinceEpoch;
      });
      write('Mở app');
      final args = (beat.address, step.address, touch.address, _path!);
      Isolate.spawn(_watch, args, debugName: 'canh-treo');

      final prevFlutter = FlutterError.onError;
      FlutterError.onError = (d) {
        write('Lỗi: ${d.exceptionAsString()}');
        prevFlutter?.call(d);
      };
      final prevPlatform = PlatformDispatcher.instance.onError;
      PlatformDispatcher.instance.onError = (e, s) {
        write('Lỗi: $e');
        return prevPlatform?.call(e, s) ?? false;
      };
      HardwareKeyboard.instance.addHandler(_onKey);
      GestureBinding.instance.pointerRouter.addGlobalRoute((e) {
        if (e is PointerDownEvent) {
          _touch?.value = DateTime.now().millisecondsSinceEpoch;
        }
      });
    } catch (e) {
      debugPrint('Không bật được nhật ký: $e');
    }
  }

  static bool _onKey(KeyEvent e) {
    if (e is KeyDownEvent) {
      final ch = e.character;
      lastKey =
          '${e.logicalKey.keyLabel}${ch != null && ch.trim().isNotEmpty ? ' ("$ch")' : ''}';
      lastKeyAt = DateTime.now();
    }
    return false; // không chặn phím
  }

  /// Ghi lại việc đang làm (để biết app treo lúc làm gì).
  static void step(String what) {
    final p = _step;
    if (p == null) return;
    final s = what.length > _stepChars ? what.substring(0, _stepChars) : what;
    for (var i = 0; i < s.length; i++) {
      p[i] = s.codeUnitAt(i);
    }
    p[s.length] = 0;
  }

  static void write(String line) {
    final p = _path;
    if (p == null) return;
    try {
      File(p).writeAsStringSync(
        '${_stamp(DateTime.now())}  $line\r\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  static List<String> tail([int n = 20]) {
    final p = _path;
    if (p == null || !File(p).existsSync()) return const [];
    final lines = File(p).readAsLinesSync();
    return lines.length <= n ? lines : lines.sublist(lines.length - n);
  }

  /// Giữ file nhỏ: quá 300 KB thì chỉ giữ nửa sau.
  static void _trim() {
    final f = File(_path!);
    if (!f.existsSync() || f.lengthSync() < 300 * 1024) return;
    final lines = f.readAsLinesSync();
    f.writeAsStringSync('${lines.sublist(lines.length ~/ 2).join('\r\n')}\r\n');
  }
}

String _stamp(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// Chạy ở isolate riêng: đọc nhịp tim màn hình trong bộ nhớ chung.
void _watch((int, int, int, String) a) {
  final beat = Pointer<Int64>.fromAddress(a.$1);
  final step = Pointer<Uint16>.fromAddress(a.$2);
  final touch = Pointer<Int64>.fromAddress(a.$3);
  final path = a.$4;
  DateTime? hungSince;
  void log(String s) {
    try {
      File(path).writeAsStringSync(
        '${_stamp(DateTime.now())}  $s\r\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {}
  }

  String stepNow() {
    final s = step.cast<Utf16>().toDartString();
    return s.isEmpty ? '(không rõ)' : s;
  }

  Timer.periodic(const Duration(seconds: 2), (_) {
    final last = DateTime.fromMillisecondsSinceEpoch(beat.value);
    final late = DateTime.now().difference(last);
    if (late > const Duration(seconds: 8)) {
      if (hungSince == null) {
        hungSince = last;
        log(
          'APP TREO: màn hình không phản hồi từ ${_stamp(last)}. '
          'Việc làm gần nhất: ${stepNow()}. Lần chạm/bấm cuối: '
          '${touch.value == 0 ? '(chưa có)' : _stamp(DateTime.fromMillisecondsSinceEpoch(touch.value))}',
        );
      }
    } else if (hungSince != null) {
      final secs = last.difference(hungSince!).inSeconds;
      log('Hết treo sau khoảng $secs giây');
      hungSince = null;
    }
  });
}
