import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../data/database.dart';
import '../data/ingredient_store.dart';
import 'web_audio_stub.dart' if (dart.library.js_interop) 'web_audio.dart';
import 'win_audio_stub.dart' if (dart.library.ffi) 'win_audio.dart';

/// App Windows: không dùng flutter_tts (thư viện báo kết quả sai luồng, có thể làm
/// treo app; Windows tiếng Anh lại không có giọng Việt). Luôn đọc bằng giọng Việt
/// online, mất mạng thì phát câu ghi âm sẵn. Âm thanh phát ở luồng riêng.
bool get _isWindows =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

Future<bool> _play(String src, {double rate = 1.0}) =>
    kIsWeb ? playAudioUrl(src, rate: rate) : playWinAudio(src);

/// Cảnh báo hết nguyên liệu bằng âm thanh: tiếng bíp rồi đọc to bằng giọng tiếng Việt.
/// Thêm: đọc "Bàn 5 đã thanh toán 85 nghìn" khi có đơn vừa thu tiền (mọi máy).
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
    payVoice = (await db.getSetting('pay_voice')) != '0';
  }

  // ---------- Báo mỗi lần bán làm nguyên liệu sắp hết / đã hết ----------
  final _alerts = StreamController<List<Ingredient>>.broadcast();

  /// Nguyên liệu vừa bị trừ (bán trên máy này hoặc máy khác) mà còn ít / đã hết.
  Stream<List<Ingredient>> get alerts => _alerts.stream;
  StreamSubscription<List<Ingredient>>? _watch;
  StreamSubscription<List<Order>>? _payWatch;
  Map<String, double>? _last;

  /// Theo dõi tồn nguyên liệu (mỗi lần giảm xuống dưới mức cảnh báo thì báo)
  /// và các đơn vừa thanh toán (đọc "Bàn 5 đã thanh toán 85 nghìn").
  void startWatching() {
    _watch ??= db.watchIngredients().listen(onIngredients);
    _payWatch ??= db.watchRecentPaid(DateTime.now()).listen(onPaidOrders);
  }

  /// Xử lý danh sách nguyên liệu mới (tách riêng để kiểm thử). Trả về các nguyên liệu cần báo.
  List<Ingredient> onIngredients(List<Ingredient> list) {
    final prev = _last;
    _last = {for (final i in list) i.id: i.stockQty};
    if (prev == null) return const [];
    final hit = [
      for (final i in list)
        if (i.active &&
            prev[i.id] != null &&
            i.stockQty < prev[i.id]! - 1e-9 &&
            i.stockQty <= i.lowThreshold)
          i,
    ];
    if (hit.isNotEmpty) {
      _alerts.add(hit);
      if (enabled) {
        unawaited(
          _say([
            for (final i in hit) phrase(i),
          ], out: hit.any((i) => i.stockQty <= 0)),
        );
      }
    }
    return hit;
  }

  Future<void> setEnabled(bool v) async {
    enabled = v;
    await db.setSetting('stock_voice', v ? '1' : '0');
  }

  /// Câu sẽ được đọc cho một nguyên liệu.
  static String phrase(Ingredient i) {
    if (i.stockQty <= 0) return 'Đã hết ${i.name}';
    return 'Sắp hết ${i.name}, còn ${fmtAmount(i.stockQty)} ${i.unit}';
  }

  /// Kiểm tra ngay các nguyên liệu sắp hết. Trả về danh sách câu cần báo (để kiểm thử).
  Future<List<String>> checkNow() async {
    final low = await db.lowIngredients();
    final lowIds = {for (final i in low) i.id};
    _announced.removeWhere((id) => !lowIds.contains(id)); // đã nhập thêm hàng
    final fresh = low.where((i) => !_announced.contains(i.id)).toList();
    if (fresh.isEmpty) return const [];
    _announced.addAll(fresh.map((i) => i.id));
    final lines = [for (final i in fresh) phrase(i)];
    if (enabled) {
      // Không chờ đọc xong để màn hình không bị đứng.
      unawaited(_say(lines, out: fresh.any((i) => i.stockQty <= 0)));
    }
    return lines;
  }

  // ---------- Đọc khi thanh toán ----------
  /// Đọc "Bàn 5 đã thanh toán 85 nghìn" trên mọi máy (tắt được trong Cài đặt).
  bool payVoice = true;
  Set<String>? _paidSeen;

  Future<void> setPayVoice(bool v) async {
    payVoice = v;
    await db.setSetting('pay_voice', v ? '1' : '0');
  }

  /// Danh sách đơn đã thu gần đây. Lần đầu chỉ ghi nhớ, sau đó đơn mới thu
  /// (trong 5 phút) thì đọc. Trả về câu đã đọc (để kiểm thử).
  List<String> onPaidOrders(List<Order> list) {
    final seen = _paidSeen;
    _paidSeen = {...?seen, for (final o in list) o.id};
    if (seen == null) return const [];
    final now = DateTime.now();
    final fresh = [
      for (final o in list.reversed)
        if (!seen.contains(o.id) &&
            o.paidAt != null &&
            now.difference(o.paidAt!).inMinutes < 5)
          paidPhrase(o.tableLabel, o.total),
    ];
    if (fresh.isNotEmpty && payVoice) {
      unawaited(_say(fresh, attention: false));
    }
    return fresh;
  }

  static String paidPhrase(String? table, int total) {
    final who = (table == null || table.trim().isEmpty)
        ? 'Đơn mang về'
        : table.trim();
    return '$who đã thanh toán ${speakMoney(total)}';
  }

  /// Đọc số tiền: 85000 -> "85 nghìn", 1250000 -> "1 triệu 250 nghìn".
  static String speakMoney(int v) {
    if (v <= 0) return '0 đồng';
    final parts = <String>[];
    final ty = v ~/ 1000000000;
    final tr = (v ~/ 1000000) % 1000;
    final ng = (v ~/ 1000) % 1000;
    final d = v % 1000;
    if (ty > 0) parts.add('$ty tỷ');
    if (tr > 0) parts.add('$tr triệu');
    if (ng > 0) parts.add('$ng nghìn');
    if (d > 0) parts.add('$d đồng');
    return parts.join(' ');
  }

  Future<void> test() =>
      _say(['Thử loa cảnh báo. Sắp hết sữa đặc, còn 300 ml']);

  /// Link đọc giọng Việt của Google (bản web, máy không có giọng Việt).
  static String onlineVoiceUrl(String text) {
    final t = text.length > 190 ? text.substring(0, 190) : text;
    return 'https://translate.googleapis.com/translate_tts?client=gtx&ie=UTF-8'
        '&tl=vi&q=${Uri.encodeQueryComponent(t)}';
  }

  /// Bản web (máy không có giọng Việt) và app Windows: đọc qua mạng, lỗi thì
  /// phát file ghi âm sẵn. Trả về true nếu đã phát xong (không cần dùng giọng của máy).
  Future<bool> _sayOnline(
    List<String> lines,
    bool out, {
    bool attention = true,
  }) async {
    if (_isWindows) {
      hasVietnamese = false;
    } else {
      if (!kIsWeb) return false;
      if (hasVietnamese == null) await checkVietnamese();
      if (hasVietnamese == true) return false;
    }
    await _play('assets/assets/sounds/ting.mp3');
    var ok = true;
    for (final l in lines) {
      ok = await _play(
        onlineVoiceUrl(attention ? 'Chú ý. $l.' : '$l.'),
        rate: 0.9,
      );
      if (!ok) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    if (!ok && attention) {
      await _play(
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
    if (_isWindows) return hasVietnamese = false;
    try {
      await _prepare(_tts ??= FlutterTts());
    } catch (_) {}
    return hasVietnamese;
  }

  /// Đọc lần lượt, không chồng tiếng nhau (cảnh báo và báo thanh toán cùng lúc).
  Future<void> _queue = Future.value();

  Future<void> _say(
    List<String> lines, {
    bool out = false,
    bool attention = true,
  }) {
    final next = _queue.then(
      (_) => _sayNow(lines, out: out, attention: attention),
    );
    _queue = next.catchError((_) {});
    return next;
  }

  Future<void> _sayNow(
    List<String> lines, {
    bool out = false,
    bool attention = true,
  }) async {
    try {
      if (await _sayOnline(lines, out, attention: attention)) return;
      await SystemSound.play(SystemSoundType.alert);
      final tts = _tts ??= FlutterTts();
      await _prepare(tts);
      for (final l in lines) {
        await tts.speak(attention ? 'Chú ý. $l.' : '$l.');
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    } catch (e) {
      debugPrint('Không phát được cảnh báo: $e');
    }
  }
}
