import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/payment/vietqr.dart';
import 'package:quan_cafe/printing/escpos.dart';

void main() {
  test('VietQR: CRC đúng chuẩn, có số tài khoản, số tiền, nội dung', () {
    expect(VietQr.crc16('123456789'), '29B1');
    final q = VietQr.build(
      bin: '970436',
      account: '0123 456 789',
      amount: 84600,
      info: 'Ban 7 20261208-0003',
    );
    expect(q, startsWith('000201010212'));
    expect(q, contains('A000000727'));
    expect(q, contains('0006970436'));
    expect(q, contains('01100123456789'));
    expect(q, contains('540584600'));
    expect(q, contains('5303704'));
    expect(q, contains('Ban 7 202612080003'));
    // CRC ở cuối khớp với phần trước nó.
    expect(
      q.substring(q.length - 4),
      VietQr.crc16(q.substring(0, q.length - 4)),
    );
  });

  test('ghi chú món + chốt ca: két phải có = đầu ca + tiền mặt', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final an = await AuthService(db)
        .createStaff(name: 'An', pin: '1111', role: Role.staff);
    final cat = (await db.rootCategories()).first;
    final pid = await db.saveProduct(
      categoryId: cat.id,
      name: 'Cà phê',
      price: 20000,
    );
    final p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    final o1 = await db.openOrderFor('Bàn 1', an.id);
    await db.setItemQuantity(o1, p, 2);
    final item = (await db.orderWithItems(o1)).$2.single;
    await db.setItemNote(item.id, 'Ít đường, Ít đá');
    expect((await db.orderWithItems(o1)).$2.single.note, 'Ít đường, Ít đá');
    await db.payOrder(o1);
    final o2 = await db.openOrderFor('Bàn 2', an.id);
    await db.setItemQuantity(o2, p, 1);
    await db.payOrder(o2, paymentMethod: 'transfer');

    final d = await db.currentShiftCash();
    expect(d.cash, 40000);
    expect(d.transfer, 20000);
    expect(d.count, 2);
    expect(d.openingCash, 0);
    final c = await db.closeShift(
      staffId: an.id,
      data: d,
      openingCash: 500000,
      counted: 530000,
      withdrawn: 30000,
      note: 'thiếu 10k',
    );
    final bytes = buildShiftClosing(const ShopInfo(), c, 'An');
    expect(String.fromCharCodes(bytes), contains('Thieu'));
    // Ca sau: tiền đầu ca = tiền để lại két, doanh thu tính lại từ 0.
    final next = await db.currentShiftCash(
      now: DateTime.now().add(const Duration(seconds: 2)),
    );
    expect(next.openingCash, 500000);
    expect(next.cash, 0);
    await db.close();
  });
}
