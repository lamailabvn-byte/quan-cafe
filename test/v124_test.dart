import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/ui/sync_banner.dart';

void main() {
  final t0 = DateTime(2026, 12, 12, 8);
  bool off({
    bool connected = true,
    String? err,
    DateTime? last,
    Duration after = Duration.zero,
  }) => SyncBanner.offlineFor(
    connected: connected,
    lastError: err,
    lastSyncAt: last,
    startedAt: t0,
    now: t0.add(after),
  );

  test('đồng bộ lỗi -> báo mất kết nối ngay', () {
    expect(off(err: 'Failed to fetch', last: t0), isTrue);
  });
  test('đồng bộ bình thường -> không báo', () {
    expect(off(last: t0, after: const Duration(minutes: 1)), isFalse);
  });
  test('quá 2 phút rưỡi không đồng bộ được -> báo', () {
    expect(off(last: t0, after: const Duration(minutes: 3)), isTrue);
    expect(off(after: const Duration(minutes: 3)), isTrue);
    expect(off(after: const Duration(minutes: 1)), isFalse);
  });
  test('máy không dùng tài khoản quán -> không báo', () {
    expect(off(connected: false, err: 'x'), isFalse);
  });
}
