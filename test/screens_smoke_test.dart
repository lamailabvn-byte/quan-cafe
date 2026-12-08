import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/attendance_screen.dart';
import 'package:quan_cafe/ui/home_screen.dart';
import 'package:quan_cafe/ui/menu_screen.dart';
import 'package:quan_cafe/ui/report_screen.dart';
import 'package:quan_cafe/ui/sales_history_screen.dart';
import 'package:quan_cafe/ui/order_screen.dart';
import 'package:quan_cafe/ui/tables_screen.dart';
import 'package:quan_cafe/ui/today_screen.dart';
import 'package:quan_cafe/ui/schedule_screen.dart';
import 'package:quan_cafe/ui/staff_screen.dart';
import 'package:quan_cafe/ui/stock_screen.dart';

/// Mở từng màn hình với dữ liệu mẫu để chắc chắn không lỗi khi vẽ.
late String openOrderId;

void main() {
  final screens = <String, Widget Function()>{
    'Trang chính': () => const HomeScreen(),
    'Sơ đồ bàn': () => const TablesScreen(),
    'Gọi món': () => OrderScreen(orderId: openOrderId),
    'Nhập món': () => const MenuScreen(),
    'Nhập kho': () => const StockScreen(),
    'Nhân viên': () => const StaffScreen(),
    'Lịch làm việc': () => const ScheduleScreen(),
    'Chấm công': () => const AttendanceScreen(),
    'Báo cáo': () => const ReportScreen(),
    'Doanh thu hôm nay': () => const TodayScreen(),
    'Lịch sử bán': () => const SalesHistoryScreen(),
  };
  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    for (final e in screens.entries) {
      testWidgets('${e.key} ${size.width.toInt()}px', (tester) async {
        await tester.binding.setSurfaceSize(size);
        final db = AppDatabase(NativeDatabase.memory());
        final auth = AuthService(db);
        await tester.runAsync(() async {
          final owner = await auth.createStaff(
            name: 'Lâm',
            pin: '1234',
            role: Role.owner,
          );
          final drinks = (await db.rootCategories()).first;
          await db.addCategory('Cà phê', parentId: drinks.id);
          final p = await db.saveProduct(
            categoryId: drinks.id,
            name: 'Cà phê sữa đá',
            price: 25000,
            trackStock: true,
            stockQty: 3,
          );
          await db.checkout(
            staffId: owner.id,
            lines: [
              CheckoutLine(
                productId: p,
                name: 'Cà phê sữa đá',
                unitPrice: 25000,
                quantity: 1,
              ),
            ],
          );
          final shift = (await db.watchShifts().first).first;
          await db.registerShift(owner.id, shift.id, DateTime.now());
          await db.checkIn(
            owner.id,
            at: DateTime.now().subtract(const Duration(hours: 2)),
          );
          openOrderId = await db.openOrderFor('Bàn 7', owner.id);
          await db.addItem(
            openOrderId,
            await (db.select(
              db.products,
            )..where((t) => t.id.equals(p))).getSingle(),
          );
          await auth.login(owner.id, '1234');
        });
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<AppDatabase>.value(value: db),
              ChangeNotifierProvider.value(value: auth),
              ChangeNotifierProvider(create: (_) => SyncService(db)),
            ],
            child: MaterialApp(home: e.value()),
          ),
        );
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        // Không đóng DB trong test giao diện: drift bị treo khi đóng giữa lúc stream còn mở.
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
