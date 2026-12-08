import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';

void main() {
  test('xóa dữ liệu bán thử: doanh thu về 0, trả lại kho, giữ món', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final an = await AuthService(db)
        .createStaff(name: 'An', pin: '1111', role: Role.staff);
    final cat = (await db.rootCategories()).first;
    final pid = await db.saveProduct(
      categoryId: cat.id,
      name: 'Coca',
      price: 15000,
      trackStock: true,
      stockQty: 20,
    );
    Future<Product> p() =>
        (db.select(db.products)..where((t) => t.id.equals(pid))).getSingle();
    final o1 = await db.openOrderFor('Bàn 1', an.id);
    await db.setItemQuantity(o1, await p(), 3);
    await db.payOrder(o1);
    final o2 = await db.openOrderFor('Bàn 2', an.id);
    await db.setItemQuantity(o2, await p(), 2);
    await db.payOrder(o2);
    final o3 = await db.openOrderFor('Bàn 3', an.id);
    await db.setItemQuantity(o3, await p(), 1);
    await db.addExpense(kind: 'chi', category: 'Đá', amount: 10000);
    expect((await p()).stockQty, 15);

    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day);
    final to = from.add(const Duration(days: 1));

    // Xóa lẻ 1 đơn.
    await db.deleteOrder(o1);
    expect((await p()).stockQty, 18);
    expect((await db.paidOrders(from, to)).length, 1);

    // Xóa hết.
    final n = await db.wipeTestData();
    expect(n, 2);
    expect((await p()).stockQty, 20);
    expect(await db.paidOrders(from, to), isEmpty);
    expect(await db.watchOpenOrders().first, isEmpty);
    expect((await db.watchExpenses(from, to).first).length, 1);
    expect((await db.profitByPeriod(from, to)).single.revenue, 0);
    // Đã đánh dấu chờ đẩy lên cloud.
    expect(await db.unsyncedCount(), greaterThan(0));
    expect((await db.watchProducts().first).length, 1);

    await db.wipeTestData(expensesToo: true);
    expect(await db.watchExpenses(from, to).first, isEmpty);
  });
}
