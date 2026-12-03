import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';

/// Trang chính: hiện các chức năng theo quyền. Các màn hình chi tiết làm ở bước 2 và 3.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final items = <(Permission, IconData, String)>[
      (Permission.sell, Icons.point_of_sale, 'Bán hàng'),
      (Permission.checkIn, Icons.fingerprint, 'Chấm công'),
      (Permission.pickShift, Icons.calendar_month, 'Lịch làm việc'),
      (Permission.manageMenu, Icons.restaurant_menu, 'Nhập món'),
      (Permission.manageStock, Icons.inventory_2, 'Nhập kho'),
      (Permission.manageStaff, Icons.badge, 'Nhân viên'),
      (Permission.viewReports, Icons.bar_chart, 'Báo cáo'),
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
      body: GridView.extent(
        maxCrossAxisExtent: 200,
        padding: const EdgeInsets.all(16),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        children: [
          for (final i in items)
            Card(
              child: InkWell(
                onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${i.$3}: đang làm ở bước tiếp theo')),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(i.$2, size: 48),
                    const SizedBox(height: 8),
                    Text(i.$3),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
