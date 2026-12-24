import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/database.dart';
import '../hub/hub_server.dart';
import '../sync/sync_service.dart';

/// Trạng thái đồng bộ của máy, để vẽ icon nhỏ cạnh "Xin chào".
enum SyncState {
  /// Máy không dùng tài khoản quán (chạy riêng): không hiện gì.
  none,

  /// Mới mở app, chưa đồng bộ xong lượt nào: icon xoay.
  connecting,

  /// Đồng bộ qua máy POS trong quán (bắt wifi quán): icon wifi xanh.
  hub,

  /// Đồng bộ thẳng lên Server (4G/5G hoặc mạng ngoài): icon đám mây xanh.
  cloud,

  /// Không gửi/nhận được: icon đám mây gạch chéo màu cam.
  offline,
}

/// Bản 1.28.6: bỏ khung đỏ to "MẤT KẾT NỐI" (1.24). Thay bằng:
/// - icon trạng thái nhỏ cạnh "Xin chào" ([SyncStatusIcon]);
/// - chỉ khi mất mạng quá [barAfter] mới hiện một dòng mỏng màu cam ở trên cùng
///   mọi màn hình: "Đang mất mạng, đơn sẽ gửi khi có mạng lại · Thử lại".
class SyncBanner extends StatefulWidget {
  const SyncBanner({super.key, required this.child, this.debugOffline = false});

  final Widget child;

  /// Chỉ dùng khi chạy thử (test): luôn hiện dòng báo mất mạng.
  final bool debugOffline;

  /// Quá thời gian này không đồng bộ được (lỗi hoặc chưa xong lượt nào) thì coi là mất mạng.
  static const staleAfter = Duration(minutes: 2, seconds: 30);

  /// Mất mạng liên tục quá lâu này mới hiện dòng cam.
  static const barAfter = Duration(minutes: 2);

  /// Lúc app mở (chưa đồng bộ lượt nào thì tính từ đây).
  static final DateTime appStart = DateTime.now();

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

  static SyncState stateFor({
    required bool connected,
    required String? lastError,
    required DateTime? lastSyncAt,
    required bool viaHub,
    required DateTime startedAt,
    required DateTime now,
  }) {
    if (!connected) return SyncState.none;
    if (offlineFor(
      connected: connected,
      lastError: lastError,
      lastSyncAt: lastSyncAt,
      startedAt: startedAt,
      now: now,
    )) {
      return SyncState.offline;
    }
    if (lastSyncAt == null) return SyncState.connecting;
    return viaHub ? SyncState.hub : SyncState.cloud;
  }

  /// Chỉ dùng khi chạy thử (ảnh chụp): ép trạng thái cho icon.
  static SyncState? debugState;

  static SyncState stateOf(SyncService? sync, DateTime now) {
    if (debugState != null) return debugState!;
    if (sync == null) return SyncState.none;
    return stateFor(
      connected: sync.configured && sync.connected,
      lastError: sync.lastError,
      lastSyncAt: sync.lastSyncAt,
      viaHub: sync.hubMode || sync.viaHub,
      startedAt: appStart,
      now: now,
    );
  }

  @override
  State<SyncBanner> createState() => _SyncBannerState();
}

class _SyncBannerState extends State<SyncBanner> {
  Timer? _tick;
  DateTime? _offlineSince;

  @override
  void initState() {
    super.initState();
    SyncBanner.appStart; // ghi mốc lúc mở app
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
    final now = DateTime.now();
    final off =
        SyncBanner.debugState == null &&
        SyncBanner.stateOf(sync, now) == SyncState.offline;
    if (!off) {
      _offlineSince = null;
    } else {
      _offlineSince ??= now;
    }
    final show =
        widget.debugOffline ||
        (off && now.difference(_offlineSince!) >= SyncBanner.barAfter);
    if (!show) return widget.child;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final hubUp = context.watch<HubServer?>()?.running == true;
    final text = hubUp
        ? 'Mất internet, các máy trong quán vẫn bán chung qua máy này'
        : sync?.hubMode == true
        ? 'Mất kết nối máy POS, đơn sẽ gửi khi nối lại'
        : 'Đang mất mạng, đơn sẽ gửi khi có mạng lại';
    final fs = wide ? 15.0 : 13.0;
    return Column(
      children: [
        Material(
          color: const Color(0xFFFFF3E0),
          child: SafeArea(
            bottom: false,
            child: Container(
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFFFB74D))),
              ),
              padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_off,
                    size: fs + 3,
                    color: const Color(0xFFE65100),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFF8A3A00),
                        fontSize: fs,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: sync == null || sync.running
                        ? null
                        : sync.syncNow,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFE65100),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                    ),
                    child: Text(
                      sync?.running == true ? 'Đang thử...' : 'Thử lại',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: fs,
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

/// Icon nhỏ báo trạng thái đồng bộ, đặt cạnh "Xin chào" (trang chính, màn bán hàng).
/// Bấm vào thì hiện giải thích ngắn + nút "Đồng bộ ngay".
class SyncStatusIcon extends StatefulWidget {
  const SyncStatusIcon({super.key, this.size = 20});

  final double size;

  @override
  State<SyncStatusIcon> createState() => _SyncStatusIconState();
}

class _SyncStatusIconState extends State<SyncStatusIcon> {
  Timer? _tick;

  static const green = Color(0xFF69F0AE);
  static const orange = Color(0xFFFFA726);

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static (String, String) _texts(SyncState s, bool hubUp) => switch (s) {
    SyncState.connecting => (
      'Đang kết nối...',
      'Máy đang nối để lấy đơn mới nhất. Vẫn bán bình thường được.',
    ),
    SyncState.hub => (
      'Đang đồng bộ qua máy chủ trong quán',
      'Máy này đang bắt wifi quán và nối vào máy POS.',
    ),
    SyncState.cloud => (
      'Đồng bộ qua Server',
      hubUp
          ? 'Máy này đang gửi đơn lên Server. Các máy bắt wifi quán nối vào máy này.'
          : 'Máy này đang dùng mạng ngoài (4G/5G) và gửi đơn thẳng lên Server.',
    ),
    SyncState.offline => (
      'Không có mạng',
      hubUp
          ? 'Mất internet. Các máy trong quán vẫn bán chung qua máy này, đơn tự gửi lên Server khi có mạng lại.'
          : 'Vẫn bán được. Đơn lưu trên máy này và tự gửi khi có mạng lại. '
                'Trong lúc này máy khác chưa thấy bàn mở ở máy này.',
    ),
    SyncState.none => ('', ''),
  };

  Widget _glyph(SyncState s) {
    final sz = widget.size;
    return switch (s) {
      SyncState.connecting => SizedBox(
        width: sz,
        height: sz,
        child: Padding(
          padding: EdgeInsets.all(sz * 0.12),
          child: const CircularProgressIndicator(
            strokeWidth: 2.2,
            color: Colors.white,
          ),
        ),
      ),
      SyncState.hub => Icon(Icons.wifi, size: sz, color: green),
      SyncState.cloud => Icon(Icons.cloud_done, size: sz, color: green),
      SyncState.offline => Icon(Icons.cloud_off, size: sz, color: orange),
      SyncState.none => const SizedBox.shrink(),
    };
  }

  void _explain(SyncState s, bool hubUp, SyncService? sync) {
    final (title, detail) = _texts(s, hubUp);
    final last = sync?.lastSyncAt;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          switch (s) {
            SyncState.hub => Icons.wifi,
            SyncState.offline => Icons.cloud_off,
            SyncState.connecting => Icons.sync,
            _ => Icons.cloud_done,
          },
          size: 36,
          color: switch (s) {
            SyncState.offline => const Color(0xFFE65100),
            SyncState.connecting => Colors.blueGrey,
            _ => const Color(0xFF2E7D32),
          },
        ),
        title: Text(title, textAlign: TextAlign.center),
        content: Text(
          last == null ? detail : '$detail\n\nĐồng bộ lần cuối: ${_hms(last)}',
          textAlign: TextAlign.center,
        ),
        actions: [
          if (sync != null)
            TextButton(
              onPressed: () {
                if (!sync.running) sync.syncNow();
                Navigator.pop(ctx);
              },
              child: const Text('Đồng bộ ngay'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  static String _hms(DateTime t) {
    final l = t.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.hour)}:${two(l.minute)}:${two(l.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService?>();
    final s = SyncBanner.stateOf(sync, DateTime.now());
    if (s == SyncState.none) return const SizedBox.shrink();
    final hubUp = context.watch<HubServer?>()?.running == true;
    return Tooltip(
      message: _texts(s, hubUp).$1,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => _explain(s, hubUp, sync),
        child: Padding(padding: const EdgeInsets.all(6), child: _glyph(s)),
      ),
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
