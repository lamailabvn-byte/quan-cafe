import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../update/update_service.dart';
import 'blink.dart';
import 'logo.dart';
import 'common.dart';
import '../sync/sync_service.dart';
import 'account_screen.dart';
import '../data/database.dart';
import '../data/ingredient_store.dart';
import 'attendance_screen.dart';
import 'cash_book_screen.dart';
import 'change_password_screen.dart';
import 'close_shift_screen.dart';
import 'menu_screen.dart';
import 'report_screen.dart';
import 'sales_history_screen.dart';
import 'schedule_screen.dart';
import 'staff_screen.dart';
import 'stock_screen.dart';
import 'tables_screen.dart';
import 'today_screen.dart';
import 'activity_log_screen.dart';
import 'settings_screen.dart';
import 'shift_lock_watcher.dart';
import 'sync_banner.dart';

/// Trang chính: hiện các chức năng theo quyền.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final items =
        <(Permission, IconData, String, Widget Function())>[
              (
                Permission.sell,
                Icons.point_of_sale,
                'Bán hàng',
                () => const TablesScreen(),
              ),
              (
                Permission.sell,
                Icons.lock_clock,
                'Chốt ca',
                () => const CloseShiftScreen(),
              ),
              (
                Permission.checkIn,
                Icons.fingerprint,
                'Chấm công',
                () => const AttendanceScreen(),
              ),
              (
                Permission.pickShift,
                Icons.calendar_month,
                'Lịch làm việc',
                () => const ScheduleScreen(),
              ),
              (
                Permission.manageMenu,
                Icons.restaurant_menu,
                'Nhập món',
                () => const MenuScreen(),
              ),
              (
                Permission.manageStock,
                Icons.inventory_2,
                'Nhập kho',
                () => const StockScreen(),
              ),
              (
                Permission.manageStaff,
                Icons.badge,
                'Nhân viên',
                () => const StaffScreen(),
              ),
              (
                Permission.viewReports,
                Icons.insights,
                'Doanh thu hôm nay',
                () => const TodayScreen(),
              ),
              (
                Permission.viewReports,
                Icons.receipt_long,
                'Lịch sử bán',
                () => const SalesHistoryScreen(),
              ),
              (
                Permission.viewReports,
                Icons.manage_search,
                'Nhật ký thao tác',
                () => const ActivityLogScreen(),
              ),
              (
                Permission.cashBook,
                Icons.account_balance_wallet,
                'Sổ thu chi',
                () => const CashBookScreen(),
              ),
              (
                Permission.viewReports,
                Icons.bar_chart,
                'Báo cáo',
                () => const ReportScreen(),
              ),
              (
                Permission.manageSettings,
                Icons.settings,
                'Cài đặt',
                () => const SettingsScreen(),
              ),
            ]
            .where(
              (i) =>
                  // Nhập món: ai bán hàng cũng xem được thực đơn + công thức,
                  // sửa thì phải có quyền "Nhập món, sửa giá, sửa công thức".
                  (auth.can(i.$1) ||
                      (i.$3 == 'Nhập món' && auth.can(Permission.sell))) &&
                  (i.$3 != 'Nhật ký thao tác' || auth.isOwner),
            )
            .toList();

    const accents = [
      Color(0xFF163A96),
      Color(0xFF1E8A3A),
      Color(0xFF8E24AA),
      Color(0xFFF4511E),
      Color(0xFF2F4A8A),
      Color(0xFF3949AB),
      Color(0xFF2E8B57),
      Color(0xFF2E7D32),
      Color(0xFF546E7A),
    ];
    return Scaffold(
      backgroundColor: const Color(0xFFDFE5EF),
      body: Column(
        children: [
          _Header(name: auth.current!.name, onLogout: auth.logout),
          UpdateCheck(db: context.read<AppDatabase>()),
          if (auth.can(Permission.manageSettings)) const _AccountBanner(),
          Expanded(
            child: GridView.extent(
              maxCrossAxisExtent: 210,
              padding: const EdgeInsets.all(16),
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 1.15,
              children: [
                for (final (n, i) in items.indexed)
                  Material(
                    color: Colors.white,
                    elevation: 3,
                    shadowColor: const Color(0x44000000),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(
                        color: Color(0xFF0F2C78),
                        width: 2.5,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: InkWell(
                            onTap: () async {
                              // Nhân viên chưa vào ca chỉ mở được Chấm công, Lịch làm việc.
                              if (i.$1 != Permission.checkIn &&
                                  i.$1 != Permission.pickShift &&
                                  !await canSellNow(context, what: i.$3)) {
                                return;
                              }
                              if (!context.mounted) return;
                              final screen = i.$4();
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => screen),
                              );
                            },
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    color: i.$3 == 'Bán hàng'
                                        ? accents[n % accents.length]
                                        : accents[n % accents.length]
                                              .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Icon(
                                    i.$2,
                                    size: 34,
                                    color: i.$3 == 'Bán hàng'
                                        ? Colors.white
                                        : accents[n % accents.length],
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  i.$3,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                    color: Color(0xFF1E2A44),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (i.$1 == Permission.manageStock)
                          const Positioned(
                            top: 8,
                            right: 8,
                            child: IgnorePointer(child: _StockBadge()),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Đầu trang: lời chào, ngày, và số liệu hôm nay (doanh thu, tiền mặt, chuyển khoản, bàn có khách).
class _Header extends StatelessWidget {
  const _Header({required this.name, required this.onLogout});
  final String name;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0F2C78), Color(0xFF163A96)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const AppLogo(size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'Xin chào, $name',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            const SyncStatusIcon(size: 20),
                          ],
                        ),
                        Text(
                          '${weekdayNames[now.weekday - 1]}, ${fmtDate(now)}',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  if (context.watch<AuthService>().hasPassword)
                    IconButton(
                      tooltip: 'Đổi mật khẩu',
                      icon: const Icon(Icons.key, color: Colors.white),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ChangePasswordScreen(),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Đăng xuất',
                    icon: const Icon(Icons.logout, color: Colors.white),
                    onPressed: onLogout,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nhân viên chỉ thao tác (bán hàng, nhập kho, thu chi...) khi đang trong ca.
/// Quá giờ hết ca theo lịch mà chưa chấm công về thì app tự chấm về (xem shift_lock_watcher.dart).
/// Admin, chủ quán và Máy bán hàng vào lúc nào cũng được.
Future<bool> canSellNow(
  BuildContext context, {
  String what = 'Bán hàng',
}) async {
  final auth = context.read<AuthService>();
  final me = auth.current;
  if (me == null) return false;
  if (me.role != 'staff') return true; // Admin, chủ quán, Máy bán hàng
  final db = context.read<AppDatabase>();
  final sync = context.read<SyncService>();
  if (await isOnShift(db, me)) return true;
  // Có thể vừa vào ca trên máy khác: tải dữ liệu mới rồi xem lại.
  await sync.syncNow();
  if (await isOnShift(db, me)) return true;
  if (!context.mounted) return false;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: const Icon(Icons.lock_clock, size: 40, color: Color(0xFFC62828)),
      title: const Text('Chưa vào ca'),
      content: Text(
        '${me.name} đang ngoài ca nên chưa vào $what được. '
        'Quét mã Vào ca trong mục Chấm công trước nha.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Đóng'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.fingerprint),
          onPressed: () => Navigator.pop(ctx, true),
          label: const Text('Đi chấm công'),
        ),
      ],
    ),
  );
  if (go == true && context.mounted) {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AttendanceScreen()),
    );
  }
  return false;
}

/// Số nguyên liệu hết/sắp hết hiện trên ô Nhập kho, nhấp nháy đỏ khi có món đã hết.
class _StockBadge extends StatelessWidget {
  const _StockBadge();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Ingredient>>(
      stream: context.read<AppDatabase>().watchLowIngredients(),
      builder: (context, snap) {
        final low = snap.data ?? [];
        if (low.isEmpty) return const SizedBox.shrink();
        final out = low.where((p) => p.stockQty <= 0).length;
        return BlinkRed(
          enabled: out > 0,
          borderRadius: 20,
          from: const Color(0xFFB71C1C),
          to: const Color(0xFFFF5252),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: out > 0 ? null : const Color(0xFFFFE0B2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              out > 0 ? 'Hết $out NL' : '${low.length} NL sắp hết',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: out > 0 ? Colors.white : const Color(0xFFE65100),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Nhắc chủ quán tạo/đăng nhập tài khoản để dữ liệu không mất khi đổi máy, cài lại app.
class _AccountBanner extends StatelessWidget {
  const _AccountBanner();

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<SyncService>();
    if (!sync.configured || sync.connected) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: const Color(0xFFFFF3E0),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cloud_off, color: Colors.deepOrange),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Chưa có tài khoản quán: dữ liệu chỉ nằm trên máy này, '
                  'gỡ app hoặc mất máy là mất dữ liệu.',
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(Icons.cloud_upload_outlined),
              label: const Text('Đăng nhập tài khoản quán'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AccountScreen(allowSkip: false),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
