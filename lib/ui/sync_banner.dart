import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../hub/hub_server.dart';
import '../sync/sync_service.dart';

/// Bản 1.24: thanh đỏ "MẤT KẾT NỐI" ở trên cùng mọi màn hình khi máy không đồng bộ
/// được với cloud (mất mạng, mạng chặn...). Lúc đó bàn mở ở máy này máy khác không thấy.
class SyncBanner extends StatefulWidget {
  const SyncBanner({super.key, required this.child, this.debugOffline = false});

  final Widget child;

  /// Chỉ dùng khi chạy thử (test): luôn hiện thanh báo.
  final bool debugOffline;

  /// Quá thời gian này không đồng bộ được (lỗi hoặc chưa xong lượt nào) thì báo.
  static const staleAfter = Duration(minutes: 2, seconds: 30);

  /// Máy có đang mất kết nối không. [startedAt]: lúc app mở (chưa đồng bộ lượt nào).
  static bool isOffline(SyncService sync, DateTime startedAt, DateTime now) =>
      offlineFor(
        connected: sync.configured && sync.connected,
        lastError: sync.lastError,
        lastSyncAt: sync.lastSyncAt,
        startedAt: startedAt,
        now: now,
      );

  static bool offlineFor({
    required bool connected,
    required String? lastError,
    required DateTime? lastSyncAt,
    required DateTime startedAt,
    required DateTime now,
  }) {
    if (!connected) return false; // máy không dùng tài khoản quán: không báo
    if (lastError != null) return true;
    return now.difference(lastSyncAt ?? startedAt) > staleAfter;
  }

  @override
  State<SyncBanner> createState() => _SyncBannerState();
}

class _SyncBannerState extends State<SyncBanner> {
  final _startedAt = DateTime.now();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Vẽ lại định kỳ để thấy "lâu rồi chưa đồng bộ được" dù không có sự kiện nào.
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService?>();
    final off =
        widget.debugOffline ||
        (sync != null &&
            SyncBanner.isOffline(sync, _startedAt, DateTime.now()));
    if (!off) return widget.child;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    // Bản 1.25: máy POS đang làm máy chủ -> mất internet thì các máy trong quán
    // vẫn bán chung được, chỉ chưa gửi lên cloud.
    final hubUp = context.watch<HubServer?>()?.running == true;
    final hubClient = sync?.hubMode == true;
    final (title, detail) = hubUp
        ? (
            'MẤT INTERNET  ',
            'Các máy trong quán vẫn bán chung qua máy POS. Đơn tự gửi lên cloud khi có mạng lại.',
          )
        : hubClient
        ? (
            'MẤT KẾT NỐI MÁY POS  ',
            'Máy này không gửi/nhận được đơn. Kiểm tra máy POS đã mở app và máy này đang dùng wifi quán.',
          )
        : (
            'MẤT KẾT NỐI  ',
            'Máy này không gửi/nhận được đơn với máy khác. '
                'Bàn mở ở máy này máy khác chưa thấy. Kiểm tra wifi / 4G.',
          );
    return Column(
      children: [
        Material(
          color: hubUp ? const Color(0xFFE65100) : const Color(0xFFC62828),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Row(
                children: [
                  Icon(
                    Icons.wifi_off,
                    color: Colors.white,
                    size: wide ? 34 : 26,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: title,
                            style: TextStyle(
                              fontSize: wide ? 24 : 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          TextSpan(
                            text: detail,
                            style: TextStyle(fontSize: wide ? 18 : 13),
                          ),
                        ],
                      ),
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                  TextButton(
                    onPressed: sync == null || sync.running
                        ? null
                        : sync.syncNow,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      disabledForegroundColor: Colors.white70,
                    ),
                    child: Text(
                      sync?.running == true ? 'Đang thử...' : 'Thử lại',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: wide ? 20 : 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

/// Bản 1.25: bàn có 2 đơn đang mở (gọi ở 2 nơi lúc mất kết nối, vd. người ở xa
/// sửa trên cloud trong lúc quán rớt mạng). Không tự gộp, chỉ báo để kiểm tra.
class DuplicateTablesBanner extends StatelessWidget {
  const DuplicateTablesBanner({super.key, required this.child});
  final Widget child;

  static List<String> duplicates(List<Order> open) {
    final count = <String, int>{};
    for (final o in open) {
      final l = o.tableLabel;
      if (l == null || l.isEmpty) continue;
      count[l] = (count[l] ?? 0) + 1;
    }
    return [
      for (final e in count.entries)
        if (e.value > 1) e.key,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase?>();
    if (db == null) return child;
    return StreamBuilder<List<Order>>(
      stream: db.watchOpenOrders(),
      builder: (context, snap) {
        final dup = duplicates(snap.data ?? const []);
        if (dup.isEmpty) return child;
        final wide = MediaQuery.sizeOf(context).width >= 900;
        return Column(
          children: [
            Material(
              color: const Color(0xFFF9A825),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber, size: wide ? 30 : 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${dup.join(', ')} đang có 2 đơn (gọi ở 2 nơi lúc mất kết nối). '
                          'Mở bàn kiểm tra món trước khi thu tiền.',
                          style: TextStyle(
                            fontSize: wide ? 18 : 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}
