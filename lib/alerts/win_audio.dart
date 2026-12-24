import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:http/http.dart' as http;

/// Phát file mp3 trên Windows bằng winmm (MCI) của Windows, chạy ở luồng riêng
/// để màn hình không bao giờ bị đứng theo loa.
///
/// [src]: link https (giọng đọc online, tải về rồi lưu lại dùng lần sau)
/// hoặc đường dẫn tài sản dạng 'assets/assets/sounds/ting.mp3' (giống bản web).
/// Trả về true nếu phát xong.
Future<bool> playWinAudio(
  String src, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  if (!Platform.isWindows) return false;
  try {
    final path = await _localFile(src);
    if (path == null) return false;
    return await Isolate.run(() => _playBlocking(path)).timeout(timeout);
  } catch (_) {
    return false;
  }
}

Future<String?> _localFile(String src) async {
  if (src.startsWith('http')) {
    final dir = Directory('${Directory.systemTemp.path}\\YenLanVoice');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final f = File('${dir.path}\\${md5.convert(src.codeUnits).toString()}.mp3');
    if (f.existsSync() && f.lengthSync() > 0) return f.path;
    final r = await http
        .get(Uri.parse(src))
        .timeout(const Duration(seconds: 6));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) return null;
    await f.writeAsBytes(r.bodyBytes, flush: true);
    return f.path;
  }
  // 'assets/assets/sounds/x.mp3' (đường dẫn kiểu web) -> data\flutter_assets\assets\sounds\x.mp3
  final rel = src.startsWith('assets/') ? src.substring(7) : src;
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final f = File('$exeDir\\data\\flutter_assets\\${rel.replaceAll('/', '\\')}');
  return f.existsSync() ? f.path : null;
}

typedef _MciNative = Uint32 Function(
  Pointer<Utf16>,
  Pointer<Utf16>,
  Uint32,
  IntPtr,
);
typedef _MciDart = int Function(Pointer<Utf16>, Pointer<Utf16>, int, int);

/// Chạy trong isolate riêng: mở, phát (chờ hết), đóng. Cùng một luồng từ đầu đến cuối.
bool _playBlocking(String path) {
  final mci = DynamicLibrary.open('winmm.dll')
      .lookupFunction<_MciNative, _MciDart>('mciSendStringW');
  final alias = 'yl${DateTime.now().microsecondsSinceEpoch}';
  int send(String cmd) =>
      using((a) => mci(cmd.toNativeUtf16(allocator: a), nullptr, 0, 0));
  if (send('open "$path" type mpegvideo alias $alias') != 0) return false;
  try {
    return send('play $alias wait') == 0;
  } finally {
    send('close $alias');
  }
}
