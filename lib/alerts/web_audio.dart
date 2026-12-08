/// Phát âm thanh qua trình duyệt (chỉ bản web). Bản app dùng file web_audio_stub.dart.
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Phát một file âm thanh (đường dẫn hoặc link). Trả về false nếu lỗi / quá [timeout].
Future<bool> playAudioUrl(
  String url, {
  double rate = 1.0,
  Duration timeout = const Duration(seconds: 15),
  Duration startTimeout = const Duration(seconds: 4),
}) async {
  final a = web.HTMLAudioElement()..src = url;
  a.preload = 'auto';
  final done = Completer<bool>();
  final started = Completer<void>();
  a.onEnded.first.then((_) {
    if (!done.isCompleted) done.complete(true);
  });
  a.onError.first.then((_) {
    if (!done.isCompleted) done.complete(false);
  });
  a.onPlaying.first.then((_) {
    if (!started.isCompleted) started.complete();
  });
  try {
    a.playbackRate = rate;
    await a.play().toDart;
  } catch (_) {
    return false;
  }
  try {
    await started.future.timeout(startTimeout);
  } catch (_) {
    if (!done.isCompleted) {
      a.pause();
      return false;
    }
  }
  return done.future.timeout(
    timeout,
    onTimeout: () {
      a.pause();
      return false;
    },
  );
}
