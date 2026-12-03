import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import 'theme.dart';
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

    return Scaffold(
      appBar: AppBar(
        title: Text('Xin chào, ${auth.current!.name}'),
        actions: [
          IconButton(
            tooltip: 'Đăng xuất',
            icon: const Icon(Icons.logout),
            onPressed: auth.logout,
          ),
        ],
      ),
      body: Column(
        children: [
          if (auth.can(Permission.manageSettings)) const _AccountBanner(),
          if (auth.can(Permission.manageStock)) const _LowStockBanner(),
          Expanded(
            child: GridView.extent(
              maxCrossAxisExtent: 200,
              padding: const EdgeInsets.all(16),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              children: [
                for (final i in items)
                  Card(
                    child: InkWell(
                      onTap: () {
                        final screen = i.$4();
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => screen),
                        );
                      },
                      borderRadius: BorderRadius.circular(14),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              gradient: i.$1 == Permission.sell
                                  ? AppColors.headerGradient
                                  : null,
                              color: i.$1 == Permission.sell
                                  ? null
                                  : AppColors.tableFree,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              i.$2,
                              size: 36,
                              color: i.$1 == Permission.sell
                                  ? Colors.white
                                  : AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            i.$3,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                              color: Color(0xFF0D2B52),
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
          backgroundColor: Colors.orange.shade100,
          leading: const Icon(Icons.warning_amber, color: Colors.orange),
          content: Text('Sắp hết hàng: ${low.map((p) => p.name).join(', ')}'),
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
