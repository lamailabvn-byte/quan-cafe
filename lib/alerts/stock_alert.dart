import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../data/database.dart';
import '../ui/common.dart';
import 'web_audio_stub.dart' if (dart.library.js_interop) 'web_audio.dart';

/// Cảnh báo hết hàng bằng âm thanh: tiếng bíp rồi đọc to tên món bằng giọng tiếng Việt.
/// Mỗi món chỉ báo 1 lần, nhập thêm hàng rồi sắp hết lại thì báo lại.
class StockAlert {
  StockAlert(this.db, {FlutterTts? tts})
    : _tts = tts; // ignore: prefer_initializing_formals

  final AppDatabase db;
  FlutterTts? _tts;
  final Set<String> _announced = {};
  bool _ttsReady = false;
  bool enabled = true;

  Future<void> load() async {
    enabled = (await db.getSetting('stock_voice')) != '0';
  }

  // ---------- Báo mỗi lần bán món sắp hết / đã hết ----------
  final _alerts = StreamController<List<Product>>.broadcast();

  /// Món vừa bị trừ kho (bán trên máy này hoặc máy khác) mà còn ít / đã hết.
  Stream<List<Product>> get alerts => _alerts.stream;
  StreamSubscription<List<Product>>? _watch;
  Map<String, double>? _last;

  /// Theo dõi số tồn: mỗi lần một món giảm xuống dưới mức cảnh báo thì báo món đó.
  void startWatching() {
    _watch ??= db.watchProducts().listen(onProducts);
  }

  /// Xử lý danh sách món mới (tách riêng để kiểm thử). Trả về các món cần báo.
  List<Product> onProducts(List<Product> list) {
    final prev = _last;
    _last = {for (final p in list) p.id: p.stockQty};
    if (prev == null) return const [];
    final hit = [
      for (final p in list)
        if (p.trackStock &&
            p.active &&
            prev[p.id] != null &&
            p.stockQty < prev[p.id]! &&
            p.stockQty <= p.lowStockThreshold)
          p,
    ];
    if (hit.isNotEmpty) {
      _alerts.add(hit);
      if (enabled) {
        unawaited(
          _say([
            for (final p in hit) phrase(p),
          ], out: hit.any((p) => p.stockQty <= 0)),
        );
      }
    }
    return hit;
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    await db.setSetting('stock_voice', v ? '1' : '0');
  }

  /// Câu sẽ được đọc cho một món.
  static String phrase(Product p) {
    if (p.stockQty <= 0) return '${p.name} đã hết hàng';
    return '${p.name} sắp hết hàng, còn ${fmtQty(p.stockQty)} ${p.unit}';
  }

  /// Gọi sau mỗi lần tính tiền. Trả về danh sách câu cần báo (để kiểm thử).
  Future<List<String>> checkNow() async {
    final low = await db.lowStockProducts();
    final lowIds = {for (final p in low) p.id};
    _announced.removeWhere((id) => !lowIds.contains(id)); // đã nhập thêm hàng
    final fresh = low
        .where((p) => p.active && !_announced.contains(p.id))
        .toList();
    if (fresh.isEmpty) return const [];
    _announced.addAll(fresh.map((p) => p.id));
    final lines = [for (final p in fresh) phrase(p)];
    if (enabled) {
      // Không chờ đọc xong để màn hình không bị đứng.
      unawaited(_say(lines, out: fresh.any((p) => p.stockQty <= 0)));
    }
    return lines;
  }

  Future<void> test() =>
      _say(['Thử loa cảnh báo. Cà phê sữa sắp hết hàng, còn 3 ly']);

  /// Link đọc giọng Việt của Google (bản web, máy không có giọng Việt).
  static String onlineVoiceUrl(String text) {
    final t = text.length > 190 ? text.substring(0, 190) : text;
    return 'https://translate.googleapis.com/translate_tts?client=gtx&ie=UTF-8'
        '&tl=vi&q=${Uri.encodeQueryComponent(t)}';
  }

  /// Bản web: máy không có giọng Việt thì đọc qua mạng, lỗi thì phát file ghi âm sẵn.
  /// Trả về true nếu đã phát xong (không cần dùng giọng của máy).
  Future<bool> _sayWeb(List<String> lines, bool out) async {
    if (!kIsWeb) return false;
    if (hasVietnamese == null) await checkVietnamese();
    if (hasVietnamese == true) return false;
    await playAudioUrl('assets/assets/sounds/ting.mp3');
    var ok = true;
    for (final l in lines) {
      ok = await playAudioUrl(onlineVoiceUrl('Chú ý. $l.'), rate: 0.9);
      if (!ok) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (!ok) {
      await playAudioUrl(
        out
            ? 'assets/assets/sounds/het_hang.mp3'
            : 'assets/assets/sounds/sap_hang.mp3',
      );
    }
    return true;
  }

  /// Máy có giọng đọc tiếng Việt không (null = chưa kiểm tra được).
  bool? hasVietnamese;

  /// Tốc độ đọc chậm hơn bình thường cho dễ nghe trong quán ồn.
  /// Android: plugin nhân đôi số này (0.38 -> 0.76 lần tốc độ thường). Web: 1.0 là thường.
  static double get slowRate => kIsWeb ? 0.75 : 0.38;

  Future<void> _prepare(FlutterTts tts) async {
    if (_ttsReady) return;
    _ttsReady = true;
    try {
      // Nhiều máy (VD Samsung) dùng bộ đọc mặc định không có tiếng Việt:
      // nếu vậy chuyển sang bộ đọc Google (thường có sẵn tiếng Việt).
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        if (await tts.isLanguageAvailable('vi-VN') != true) {
          final engines = (await tts.getEngines as List?) ?? const [];
          if (engines.contains('com.google.android.tts')) {
            await tts.setEngine('com.google.android.tts');
          }
        }
      }
      // Trình duyệt tải danh sách giọng chậm: chờ tối đa ~3 giây.
      var voices = const <dynamic>[];
      for (var i = 0; i < 15; i++) {
        voices = (await tts.getVoices as List?) ?? const [];
        if (voices.isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      Map? vi;
      for (final v in voices) {
        if (v is Map &&
            '${v['locale']}'
                .toLowerCase()
                .replaceAll('_', '-')
                .startsWith('vi')) {
          vi = v;
          // Ưu tiên giọng máy có sẵn (không cần mạng).
          if (v['network_required'] != '1') break;
        }
      }
      await tts.setLanguage('vi-VN');
      if (vi != null) {
        await tts.setVoice({
          'name': '${vi['name']}',
          'locale': '${vi['locale']}',
        });
      }
      // Trình duyệt hay báo "có" tiếng Việt dù không có giọng Việt thật:
      // bản web chỉ tin khi thấy đúng một giọng vi-VN.
      hasVietnamese = kIsWeb
          ? vi != null
          : vi != null || await tts.isLanguageAvailable('vi-VN') == true;
      await tts.setSpeechRate(slowRate);
      await tts.setPitch(1.0);
      await tts.setVolume(1.0);
      await tts.awaitSpeakCompletion(true);
    } catch (e) {
      debugPrint('Không chuẩn bị được giọng đọc: $e');
    }
  }

  /// Kiểm tra máy có giọng tiếng Việt (cho màn Cài đặt).
  Future<bool?> checkVietnamese() async {
    try {
      await _prepare(_tts ??= FlutterTts());
    } catch (_) {}
    return hasVietnamese;
  }

  Future<void> _say(List<String> lines, {bool out = false}) async {
    try {
      if (await _sayWeb(lines, out)) return;
      await SystemSound.play(SystemSoundType.alert);
      final tts = _tts ??= FlutterTts();
      await _prepare(tts);
      for (final l in lines) {
        await tts.speak('Chú ý. $l.');
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    } catch (e) {
      debugPrint('Không phát được cảnh báo: $e');
    }
  }
}
