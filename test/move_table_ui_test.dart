import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/order_screen.dart';

/// Chuyển bàn từ màn hình gọi món (máy tính tiền), kể cả Bàn 1.
void main() {
  for (final from in ['Bàn 1', 'Bàn 7']) {
    testWidgets('chuyển $from sang bàn 5', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      late String id;
      await tester.runAsync(() async {
        final owner = await auth.createStaff(
          name: 'Lâm',
          pin: '1234',
          role: Role.owner,
        );
        final drinks = (await db.rootCategories()).first;
        final p = await db.saveProduct(
          categoryId: drinks.id,
          name: 'Cà phê',
          price: 20000,
        );
        id = await db.openOrderFor(from, owner.id);
        await db.addItem(
          id,
          await (db.select(
            db.products,
          )..where((t) => t.id.equals(p))).getSingle(),
        );
        await auth.login(owner.id, '1234');
      });
      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<AppDatabase>.value(value: db),
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => SyncService(db)),
          ],
          child: MaterialApp(home: OrderScreen(orderId: id)),
        ),
      );
      await settle();
      await tester.tap(find.text('Chuyển bàn'));
      await settle();
      await tester.tap(find.text('5').last);
      await settle();
      final o = await tester.runAsync(() => db.watchOrder(id).first);
      expect(o!.tableLabel, 'Bàn 5');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
