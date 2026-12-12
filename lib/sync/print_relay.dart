import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/database.dart';
import '../printing/printer_service.dart';
import 'sync_service.dart';

/// In từ điện thoại qua máy tính tiền:
/// - Máy chưa chọn máy in: đẩy đơn lên cloud rồi ghi một lệnh in vào bảng print_jobs.
/// - Máy tính tiền (bật "Máy này in giúp các máy khác"): nghe bảng print_jobs, thấy lệnh mới
///   thì nhận lệnh (chỉ một máy nhận được), kéo dữ liệu mới về và in bằng máy in của nó.
/// Máy tính tiền đang tắt: lệnh nằm chờ, mở app trong vòng 2 giờ sẽ tự in.
class PrintRelay extends ChangeNotifier {
  PrintRelay(this.db, this.sync) {
    sync.addListener(_onSync);
    PrinterService.remote = send;
    PrinterService.remoteReady = () => sync.connected;
    unawaited(refresh());
  }

  final AppDatabase db;
  final SyncService sync;

  static const table = 'print_jobs';
  static const keepFor = Duration(hours: 2);

  bool _isHost = false;
  bool get isHost => _isHost;
  RealtimeChannel? _channel;
  String? _channelShop;
  Timer? _poll;
  bool _draining = false;
  bool _again = false;

  /// Số lệnh đã in giúp (hiện trong Cài đặt).
  int printed = 0;
  String? lastError;

  void _onSync() => unawaited(refresh());

  /// Bật / tắt chế độ in giúp theo cài đặt của máy.
  Future<void> refresh() async {
    final host = await db.getSetting('print_host') == '1';
    final c = sync.client;
    final sid = sync.shopId;
    if (!host || c == null || sid == null || !sync.connected) {
      _stopHost();
      _isHost = host;
      return;
    }
    _isHost = true;
    if (_channel != null && _channelShop == sid) return;
    _stopHost();
    try {
      _channel = c
          .channel('print-$sid')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'shop_id',
              value: sid,
            ),
            callback: (_) => unawaited(drain()),
          )
          .subscribe();
      _channelShop = sid;
    } catch (e) {
      debugPrint('Không mở được kênh lệnh in: $e');
    }
    // Dự phòng khi mất kênh thời gian thực: 20 giây xem lại một lần.
    _poll = Timer.periodic(const Duration(seconds: 20), (_) => drain());
    unawaited(drain());
  }

  void _stopHost() {
    _poll?.cancel();
    _poll = null;
    final ch = _channel;
    _channel = null;
    _channelShop = null;
    if (ch != null) {
      try {
        sync.client?.removeChannel(ch);
      } catch (_) {}
    }
  }

  /// Máy tính tiền: lấy các lệnh in đang chờ và in lần lượt.
  Future<void> drain() async {
    if (_draining) {
      _again = true;
      return;
    }
    final c = sync.client;
    final sid = sync.shopId;
    if (!_isHost || c == null || sid == null) return;
    _draining = true;
    try {
      do {
        _again = false;
        final since = DateTime.now().toUtc().subtract(keepFor);
        final rows = await c
            .from(table)
            .select()
            .eq('shop_id', sid)
            .isFilter('done_at', null)
            .gte('created_at', since.toIso8601String())
            .order('created_at')
            .limit(20);
        var synced = false;
        for (final r in rows) {
          final claimed = await c
              .from(table)
              .update({
                'done_at': DateTime.now().toUtc().toIso8601String(),
                'done_by': 'Máy tính tiền',
              })
              .eq('id', r['id'] as String)
              .isFilter('done_at', null)
              .select('id');
          if ((claimed as List).isEmpty) continue; // máy khác đã nhận
          if (!synced) {
            await sync.syncAndWait(); // kéo đơn / món mới nhất về trước khi in
            synced = true;
          }
          try {
            await PrinterService(db).runJob(
              r['kind'] as String,
              Map<String, dynamic>.from(r['data'] as Map? ?? const {}),
            );
            printed++;
            lastError = null;
          } catch (e) {
            lastError = '$e';
            await c
                .from(table)
                .update({'error': '$e'})
                .eq('id', r['id'] as String);
          }
          notifyListeners();
        }
      } while (_again);
    } catch (e) {
      debugPrint('Lệnh in lỗi: $e');
    } finally {
      _draining = false;
    }
  }

  /// Máy không có máy in: gửi lệnh in sang máy tính tiền, chờ tối đa ~8 giây xem đã in chưa.
  Future<String> send(String kind, Map<String, dynamic> data) async {
    if (sync.hubMode && sync.connected) return sync.hubPrint(kind, data);
    final c = sync.client;
    final sid = sync.shopId;
    if (c == null || sid == null || !sync.connected) {
      throw StateError(
        'Máy này chưa chọn máy in và chưa nối mạng với quán, '
        'không gửi lệnh in sang máy tính tiền được',
      );
    }
    await sync
        .syncAndWait(); // đẩy đơn mới nhất lên trước để máy tính tiền thấy
    final id = newId();
    await c.from(table).insert({
      'id': id,
      'shop_id': sid,
      'kind': kind,
      'data': data,
    });
    for (var i = 0; i < 16; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final row = await c
          .from(table)
          .select('done_at, error')
          .eq('id', id)
          .maybeSingle();
      if (row == null || row['done_at'] == null) continue;
      final err = row['error'] as String?;
      if (err == null || err.isEmpty) {
        // Máy tính tiền đã nhận, có thể vẫn đang in: chờ thêm chút xem có báo lỗi.
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        final again = await c
            .from(table)
            .select('error')
            .eq('id', id)
            .maybeSingle();
        final e2 = again?['error'] as String?;
        if (e2 != null && e2.isNotEmpty) {
          throw StateError('Máy tính tiền báo lỗi: $e2');
        }
        return 'Đã in ở máy tính tiền';
      }
      throw StateError('Máy tính tiền báo lỗi: $err');
    }
    return 'Đã gửi lệnh in. Máy tính tiền chưa nhận (có thể đang tắt app), '
        'mở app trong 2 giờ sẽ tự in';
  }

  @override
  void dispose() {
    sync.removeListener(_onSync);
    _stopHost();
    if (PrinterService.remote == send) PrinterService.remote = null;
    super.dispose();
  }
}
