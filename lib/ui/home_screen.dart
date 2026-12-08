import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../printing/money.dart';
import '../update/update_service.dart';
import 'common.dart';
import '../sync/sync_service.dart';
import 'account_screen.dart';
import '../data/database.dart';
import 'attendance_screen.dart';
import 'menu_screen.dart';
import 'report_screen.dart';
import 'sales_history_screen.dart';
import 'schedule_screen.dart';
import 'staff_screen.dart';
import 'stock_screen.dart';
import 'tables_screen.dart';
import 'settings_screen.dart';

/// Trang chính: hiện các chức năng theo quyền.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final items = <(Permission, IconData, String, Widget Function())>[
      (
        Permission.sell,
        Icons.point_of_sale,
        'Bán hàng',
        () => const TablesScreen(),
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
        Icons.receipt_long,
        'Lịch sử bán',
        () => const SalesHistoryScreen(),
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
    ].where((i) => auth.can(i.$1)).toList();

    const accents = [
      Color(0xFF1565C0),
      Color(0xFF00897B),
      Color(0xFF8E24AA),
      Color(0xFFF4511E),
      Color(0xFF6D4C41),
      Color(0xFF3949AB),
      Color(0xFF00838F),
      Color(0xFF2E7D32),
      Color(0xFF546E7A),
    ];
    return Scaffold(
      backgroundColor: const Color(0xFFE8EEF6),
      body: Column(
        children: [
          _Header(
            name: auth.current!.name,
            onLogout: auth.logout,
            showStats: auth.can(Permission.viewReports),
          ),
          UpdateCheck(db: context.read<AppDatabase>()),
          if (auth.can(Permission.manageSettings)) const _AccountBanner(),
          if (auth.can(Permission.manageStock)) const _LowStockBanner(),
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
                    elevation: 1.5,
                    shadowColor: const Color(0x22000000),
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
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
                              color: i.$1 == Permission.sell
                                  ? accents[n % accents.length]
                                  : accents[n % accents.length].withValues(
                                      alpha: 0.12,
                                    ),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Icon(
                              i.$2,
                              size: 34,
                              color: i.$1 == Permission.sell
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
                              color: Color(0xFF1B2B41),
                            ),
                          ),
                        ],
                      ),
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
  const _Header({
    required this.name,
    required this.onLogout,
    required this.showStats,
  });
  final String name;
  final VoidCallback onLogout;
  final bool showStats;

  @override
  Widget build(BuildContext context) {
    final db = context.read<AppDatabase>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0F2744), Color(0xFF1565C0)],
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
                  const CircleAvatar(
                    radius: 22,
                    backgroundColor: Colors.white24,
                    child: Icon(Icons.local_cafe, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Xin chào, $name',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${weekdayNames[now.weekday - 1]}, ${fmtDate(now)}',
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đăng xuất',
                    icon: const Icon(Icons.logout, color: Colors.white),
                    onPressed: onLogout,
                  ),
                ],
              ),
              if (showStats) ...[
                const SizedBox(height: 14),
                StreamBuilder<List<Order>>(
                  stream: db.watchOpenOrders(),
                  builder: (context, open) => FutureBuilder<List<CashRow>>(
                    future: db.revenueByPeriod(
                      today,
                      today.add(const Duration(days: 1)),
                    ),
                    builder: (context, snap) {
                      final r = snap.data?.firstOrNull;
                      final busy = (open.data ?? [])
                          .where((o) => (o.tableLabel ?? '').startsWith('Bàn'))
                          .length;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _stat(
                            'Doanh thu hôm nay',
                            formatMoney(r?.total ?? 0),
                            Icons.trending_up,
                          ),
                          _stat(
                            'Tiền mặt',
                            formatMoney(r?.cash ?? 0),
                            Icons.payments_outlined,
                          ),
                          _stat(
                            'Chuyển khoản',
                            formatMoney((r?.transfer ?? 0) + (r?.other ?? 0)),
                            Icons.qr_code_2,
                          ),
                          _stat(
                            'Số đơn',
                            '${r?.count ?? 0}',
                            Icons.receipt_long,
                          ),
                          _stat(
                            'Bàn có khách',
                            '$busy',
                            Icons.table_restaurant,
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(String label, String value, IconData icon) => Container(
    width: 168,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white24),
    ),
    child: Row(
      children: [
        Icon(icon, color: Colors.white70),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Cảnh báo hết hàng ngay trên trang chính cho chủ quán.
class _LowStockBanner extends StatelessWidget {
  const _LowStockBanner();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Product>>(
      stream: context.read<AppDatabase>().watchLowStock(),
      builder: (context, snap) {
        final low = snap.data ?? [];
        if (low.isEmpty) return const SizedBox.shrink();
        return MaterialBanner(
          backgroundColor: const Color(0xFFFFEBEE),
          leading: const Icon(Icons.warning_amber, color: Color(0xFFC62828)),
          content: Text(
            'Sắp hết hàng: ${low.map((p) => '${p.name} (còn ${fmtQty(p.stockQty)})').join(', ')}',
            style: const TextStyle(
              color: Color(0xFFC62828),
              fontWeight: FontWeight.w600,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const StockScreen()),
              ),
              child: const Text('Nhập hàng'),
            ),
          ],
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
              label: const Text('Tạo / đăng nhập tài khoản'),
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
