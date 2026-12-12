import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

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
    return Column(
      children: [
        Material(
          color: const Color(0xFFC62828),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Row(
                children: [
                  Icon(Icons.wifi_off, color: Colors.white, size: wide ? 34 : 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'MẤT KẾT NỐI  ',
                            style: TextStyle(
                              fontSize: wide ? 24 : 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          TextSpan(
                            text:
                                'Máy này không gửi/nhận được đơn với máy khác. '
                                'Bàn mở ở máy này máy khác chưa thấy. Kiểm tra wifi / 4G.',
                            style: TextStyle(fontSize: wide ? 18 : 13),
                          ),
                        ],
                      ),
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                  TextButton(
                    onPressed: sync == null || sync.running ? null : sync.syncNow,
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
