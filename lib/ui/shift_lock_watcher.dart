import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import '../sync/sync_service.dart';

/// Số màn hình Chấm công / Lịch làm việc đang mở. Lúc đó không đóng màn hình,
/// để nhân viên chấm công được.
int shiftLockExemptScreens = 0;

/// Nhân viên (không phải chủ quán, admin, Máy bán hàng) chỉ thao tác được khi đang trong ca.
/// Quá giờ hết ca + số phút quy định mà chưa chấm công về thì app tự chấm về
/// (giờ về = giờ hết ca), nên coi như đã ra ca. Trả về true nếu đang trong ca.
Future<bool> isOnShift(AppDatabase db, StaffData me) async {
  if (me.role != 'staff') return true;
  var open = await db.openAttendance(me.id);
  if (open == null) return false;
  final at = await db.shiftLockAt(open);
  if (at != null && !DateTime.now().isBefore(at)) {
    await db.autoCheckOutOverdue();
    open = await db.openAttendance(me.id);
  }
  return open != null;
}

/// Theo dõi các màn hình đang mở để biết có màn nào (không tính hộp thoại) trên trang chính.
class ShiftRouteTracker extends NavigatorObserver {
  final List<Route<dynamic>> _routes = [];

  /// Có màn hình nào mở trên trang chính không (hộp thoại không tính).
  bool get hasPageAboveHome => _routes.skip(1).any((r) => r is PageRoute);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (i >= 0 && newRoute != null) {
      _routes[i] = newRoute;
    } else if (newRoute != null) {
      _routes.add(newRoute);
    }
  }
}

/// Gắn vào MaterialApp.navigatorObservers.
final shiftRouteTracker = ShiftRouteTracker();

/// Cứ 30 giây (và lúc mở app): tự chấm công về cho mọi nhân viên quá giờ hết ca (theo lịch)
/// + số phút quy định, máy nào đang mở app cũng làm, kể cả chưa ai đăng nhập.
/// Nhân viên đang dùng máy mà đã ra ca (tự động hoặc trên máy khác) vẫn đang mở màn hình
/// bán hàng / nhập kho... thì đóng hết về trang chính (phải vào ca lại mới dùng tiếp).
class ShiftLockWatcher extends StatefulWidget {
  const ShiftLockWatcher({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.interval = const Duration(seconds: 30),
  });
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final Duration interval;

  @override
  State<ShiftLockWatcher> createState() => _ShiftLockWatcherState();
}

class _ShiftLockWatcherState extends State<ShiftLockWatcher> {
  Timer? _timer;
  bool _busy = false;
  AuthService? _auth;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) => check());
    WidgetsBinding.instance.addPostFrameCallback((_) => check());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = context.read<AuthService>();
    if (a != _auth) {
      _auth?.removeListener(check);
      _auth = a..addListener(check);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _auth?.removeListener(check);
    super.dispose();
  }

  /// Tải dữ liệu mới trước khi tự chấm, để không đè lượt vừa ra ca ở máy khác.
  Future<int> _autoCheckOut(AppDatabase db) async {
    if ((await db.overdueSessions()).isEmpty) return 0;
    try {
      await context.read<SyncService>().syncNow();
    } catch (_) {
      // Mất mạng: vẫn chấm. Giờ về là giờ hết ca nên máy nào ghi cũng giống nhau.
    }
    return db.autoCheckOutOverdue();
  }

  Future<void> check() async {
    if (_busy || !mounted) return;
    _busy = true;
    try {
      final db = context.read<AppDatabase>();
      final closed = await _autoCheckOut(db);
      final me = _auth?.current;
      if (me == null || me.role != 'staff' || !mounted) return;
      if (shiftLockExemptScreens > 0) return;
      if (await isOnShift(db, me)) return;
      final nav = widget.navigatorKey.currentState;
      if (nav == null || _auth?.current?.id != me.id) return;
      // Đang ở trang chính (kể cả đang mở hộp "Chưa vào ca") thì không sao:
      // các ô đã tự chặn khi chưa vào ca.
      if (!shiftRouteTracker.hasPageAboveHome) return;
      nav.popUntil((r) => r.isFirst);
      final ctx = widget.navigatorKey.currentContext;
      if (closed > 0 && ctx != null && ctx.mounted) {
        ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(
              'Đã quá giờ hết ca nên app tự chấm công về cho ${me.name}.',
            ),
          ),
        );
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
