import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:quan_cafe/sync/sync_service.dart';
import 'package:quan_cafe/ui/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/payment/vietqr.dart';

/// v1.20: thanh toán chuyển khoản tách Ngân hàng / MoMo, mã QR MoMo (BVBank).
void main() {
  test('mã QR MoMo đúng chuẩn VietQR qua BVBank', () {
    final qr = VietQr.build(bin: VietQr.momoBin, account: '99MM24011M34875080');
    expect(
      qr,
      startsWith(
        '00020101021138620010A00000072701320006970454011899MM24011M348750800208QRIBFTTA53037045802VN6304',
      ),
    );
    final withAmount = VietQr.build(
      bin: VietQr.momoBin,
      account: '99MM25291M22007658',
      amount: 45000,
      info: 'Ban 5 20261209-0012',
    );
    expect(withAmount, contains('540545000'));
    expect(withAmount, contains('0818Ban 5 202612090012'));
    expect(
      withAmount.substring(withAmount.length - 4),
      VietQr.crc16(withAmount.substring(0, withAmount.length - 4)),
    );
  });

  test(
    'tài khoản MoMo lưu chung cả quán; doanh thu tách ngân hàng / MoMo',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      final nv = await auth.createStaff(
        name: 'Hoa',
        pin: '5678',
        role: Role.owner,
      );
      await auth.login(nv.id, '5678');
      await db.setPaymentSetting('momo_account', '99MM25291M22007658');
      // Máy khác chỉ thấy qua shop_config (đồng bộ): xóa bản riêng trên máy vẫn còn.
      await db.delete(db.appSettings).go();
      expect((await db.allSettings())['momo_account'], '99MM25291M22007658');

      final cat = (await db.rootCategories()).first;
      final pid = await db.saveProduct(
        categoryId: cat.id,
        name: 'Cà phê',
        price: 20000,
      );
      final p = await (db.select(
        db.products,
      )..where((t) => t.id.equals(pid))).getSingle();
      Future<void> sell(String table, int qty, String method) async {
        final o = await db.openOrderFor(table, nv.id);
        await db.addVariant(o, p, quantity: qty);
        await db.payOrder(o, paymentMethod: method);
      }

      await sell('Bàn 1', 1, 'cash');
      await sell('Bàn 2', 2, 'transfer');
      await sell('Bàn 3', 3, 'momo');
      final now = DateTime.now();
      final rows = await db.revenueByPeriod(
        dayOnly(now),
        dayOnly(now).add(const Duration(days: 1)),
      );
      expect(rows.single.cash, 20000);
      expect(rows.single.transfer, 40000);
      expect(rows.single.momo, 60000);
      expect(rows.single.total, 120000);
      final sc = await db.currentShiftCash();
      expect(sc.transfer, 100000);
      expect(sc.momo, 60000);
    },
  );

  for (final (role, sees) in [
    (Role.owner, true),
    (Role.staff, false),
    (Role.pos, false),
  ]) {
    testWidgets(
      'tài khoản nhận tiền: ${role.name} ${sees ? 'thấy' : 'không thấy'}',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1400, 4000));
        tester.view.physicalSize = const Size(1400, 4000);
        tester.view.devicePixelRatio = 1;
        final db = AppDatabase(NativeDatabase.memory());
        final auth = AuthService(db);
        await tester.runAsync(() async {
          await auth.createStaff(name: 'Admin', pin: '9999', role: Role.admin);
          final u = await auth.createStaff(name: 'U', pin: '1111', role: role);
          await auth.login(u.id, '1111');
        });
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              Provider<AppDatabase>.value(value: db),
              ChangeNotifierProvider.value(value: auth),
              ChangeNotifierProvider(create: (_) => SyncService(db)),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          // Phông chữ giả của test to hơn thật: bỏ qua lỗi tràn chữ.
          tester.takeException();
        }
        expect(
          find.text('Tài khoản MoMo (mã QR MoMo)'),
          sees ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Tài khoản ngân hàng (mã QR chuyển khoản)'),
          sees ? findsOneWidget : findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        tester.takeException();
      },
    );
  }
}
