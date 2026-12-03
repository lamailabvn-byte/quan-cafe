import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../data/database.dart';
import '../ui/common.dart';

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
    if (enabled) await _say(lines);
    return lines;
  }

  Future<void> test() =>
      _say(['Thử loa cảnh báo. Cà phê sữa sắp hết hàng, còn 3 ly']);

  Future<void> _say(List<String> lines) async {
    try {
      await SystemSound.play(SystemSoundType.alert);
      final tts = _tts ??= FlutterTts();
      if (!_ttsReady) {
        await tts.setLanguage('vi-VN');
        await tts.setSpeechRate(0.5);
        await tts.awaitSpeakCompletion(true);
        _ttsReady = true;
      }
      for (final l in lines) {
        await tts.speak(l);
      }
    } catch (e) {
      debugPrint('Không phát được cảnh báo: $e');
    }
  }
}
