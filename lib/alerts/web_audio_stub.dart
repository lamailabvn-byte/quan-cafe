/// Bản app (Android / máy tính): không dùng, giọng đọc đi qua flutter_tts.
Future<bool> playAudioUrl(
  String url, {
  double rate = 1.0,
  Duration timeout = const Duration(seconds: 15),
  Duration startTimeout = const Duration(seconds: 4),
}) async => false;
