import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/printing/printer_service.dart';
import 'package:quan_cafe/printing/windows_printer.dart';
import 'package:quan_cafe/ui/order_screen.dart';

/// v1.28.8: chọn in / không in bill khi thanh toán; không dồn lệnh khi máy in kẹt.
void main() {
  test('máy in kẹt thì ngưng gửi thêm lệnh', () {
    expect(WindowsPrinter.stuckReason(0, 0), isNull);
    expect(WindowsPrinter.stuckReason(4, 0), isNull);
    expect(WindowsPrinter.stuckReason(5, 0), contains('5 lệnh'));
    // Báo hết giấy: hàng chờ trống vẫn gửi thử, còn lệnh thì chặn ngay.
    expect(WindowsPrinter.stuckReason(0, 0x10), isNull);
    expect(WindowsPrinter.stuckReason(1, 0x10), contains('hết giấy'));
  });

  for (final (button, prints) in [('IN BILL', 1), ('KHÔNG IN', 0)]) {
    testWidgets('thanh toán bấm $button', (tester) async {
      final sent = <String>[];
      PrinterService.remote = (kind, data) async {
        sent.add('$kind ${data['order_id']}');
        return 'Đã in';
      };
      PrinterService.remoteReady = () => true;
      addTearDown(() {
        PrinterService.remote = null;
        PrinterService.remoteReady = null;
      });
      late AppDatabase db;
      late Order order;
      await tester.runAsync(() async {
        db = AppDatabase(NativeDatabase.memory());
        final nv = await AuthService(db)
            .createStaff(name: 'Hoa', pin: '5678', role: Role.owner);
        final cat = (await db.rootCategories()).first;
        final pid = await db.saveProduct(
          categoryId: cat.id,
          name: 'Cà phê',
          price: 20000,
        );
        final p = await (db.select(
          db.products,
        )..where((t) => t.id.equals(pid))).getSingle();
        final id = await db.openOrderFor('Bàn 1', nv.id);
        await db.addVariant(id, p, quantity: 1);
        order = await (db.select(
          db.orders,
        )..where((t) => t.id.equals(id))).getSingle();
      });
      // Màn hình điện thoại nhỏ: hai nút phải vừa, không tràn.
      await tester.binding.setSurfaceSize(const Size(360, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        Provider<AppDatabase>.value(
          value: db,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (c) => TextButton(
                  onPressed: () => showPayment(c, order),
                  child: const Text('mở'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.tap(find.text('mở'));
      await settle();
      expect(find.text('IN BILL'), findsOneWidget);
      expect(find.text('KHÔNG IN'), findsOneWidget);
      await tester.tap(find.text(button));
      await settle();
      expect(sent, hasLength(prints));
      final paid = await tester.runAsync(
        () => (db.select(
          db.orders,
        )..where((t) => t.id.equals(order.id))).getSingle(),
      );
      expect(paid!.status, 'paid');
      expect(find.textContaining('Đã thu'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 15));
      await tester.runAsync(db.close);
    });
  }
}
