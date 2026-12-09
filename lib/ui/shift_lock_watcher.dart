import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../data/database.dart';
import 'attendance_screen.dart';

/// Số màn hình Chấm công / Lịch làm việc đang mở. Lúc đó không khóa,
/// để nhân viên chấm công về được.
int shiftLockExemptScreens = 0;

/// Trạng thái ca của nhân viên đang dùng máy.
enum ShiftLockState { ok, notClockedIn, locked }

/// Nhân viên (không phải chủ quán, admin, Máy bán hàng) chỉ thao tác được khi đang trong ca,
/// và bị khóa nếu quá giờ hết ca theo lịch làm việc mà chưa chấm công về.
Future<(ShiftLockState, DateTime?)> shiftLockState(
  AppDatabase db,
  StaffData me, {
  DateTime? now,
}) async {
  if (me.role != 'staff') return (ShiftLockState.ok, null);
  final open = await db.openAttendance(me.id);
  if (open == null) return (ShiftLockState.notClockedIn, null);
  final at = await db.shiftLockAt(open);
  if (at != null && !(now ?? DateTime.now()).isBefore(at)) {
    return (ShiftLockState.locked, at);
  }
  return (ShiftLockState.ok, at);
}

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Hộp báo nhân viên đã quá giờ ca, chưa chấm công về. Trả về true nếu bấm "Đi chấm công".
Future<bool?> showShiftLockedDialog(
  BuildContext context,
  StaffData me,
  DateTime lockAt,
) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (ctx) => PopScope(
    canPop: false,
    child: AlertDialog(
      icon: const Icon(Icons.lock_clock, size: 40, color: Color(0xFFC62828)),
      title: const Text('Đã hết ca - máy bị khóa'),
      content: Text(
        '${me.name} đã quá giờ hết ca (khóa lúc ${_hm(lockAt)}) mà chưa chấm công về. '
        'Chấm công về rồi mới dùng tiếp được.\n'
        'Nếu đang làm thêm giờ, nhờ chủ quán xếp thêm ca trong Lịch làm việc.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Đăng xuất'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.fingerprint),
          onPressed: () => Navigator.pop(ctx, true),
          label: const Text('Đi chấm công về'),
        ),
      ],
    ),
  ),
);

/// Cứ 30 giây xem nhân viên đang dùng máy còn trong ca không. Quá giờ khóa (hoặc đã ra ca
/// trên máy khác) mà vẫn đang mở màn hình bán hàng / nhập kho... thì đóng hết về trang
/// chính và hiện hộp khóa, chỉ còn đi chấm công hoặc đăng xuất.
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

  Future<void> check() async {
    if (_busy || !mounted) return;
    final auth = _auth;
    final me = auth?.current;
    if (auth == null || me == null || me.role != 'staff') return;
    if (shiftLockExemptScreens > 0) return;
    _busy = true;
    var again = false;
    try {
      final db = context.read<AppDatabase>();
      final (state, lockAt) = await shiftLockState(db, me);
      if (state == ShiftLockState.ok) return;
      final nav = widget.navigatorKey.currentState;
      if (nav == null || auth.current?.id != me.id) return;
      // Chưa vào ca mà đang ở trang chính thì không sao: các ô đã tự chặn.
      if (state == ShiftLockState.notClockedIn && !nav.canPop()) return;
      nav.popUntil((r) => r.isFirst);
      if (state == ShiftLockState.notClockedIn) return;
      final ctx = widget.navigatorKey.currentContext;
      if (ctx == null || !ctx.mounted) return;
      final go = await showShiftLockedDialog(ctx, me, lockAt!);
      if (!mounted || auth.current?.id != me.id) return;
      if (go == true) {
        await nav.push(
          MaterialPageRoute(builder: (_) => const AttendanceScreen()),
        );
        again = true;
      } else if (go == false) {
        auth.logout();
      }
    } finally {
      _busy = false;
    }
    // Về từ Chấm công mà vẫn chưa ra ca thì khóa lại ngay.
    if (again && mounted) unawaited(_recheckSoon());
  }

  Future<void> _recheckSoon() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (mounted) await check();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
