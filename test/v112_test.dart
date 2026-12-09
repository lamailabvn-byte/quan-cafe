import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/alerts/stock_alert.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';

void main() {
  test(
    'báo mỗi lần bán món sắp hết, không báo món khác, không báo khi nhập thêm',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final alert = StockAlert(db)..enabled = false;
      final an = await AuthService(db)
          .createStaff(name: 'An', pin: '1111', role: Role.staff);
      final cat = (await db.rootCategories()).first;
      Future<String> mk(String n, double q) => db.saveProduct(
        categoryId: cat.id,
        name: n,
        price: 15000,
        trackStock: true,
        stockQty: q,
        lowStockThreshold: 5,
      );
      final coca = await mk('Coca', 7);
      await mk('Sting', 2); // đã sắp hết từ trước, không bán thì không báo
      Future<Product> p(String id) =>
          (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();
      expect(alert.onProducts(await db.watchProducts().first), isEmpty);

      Future<List<String>> sell(int n) async {
        final o = await db.openOrderFor('Bàn 1', an.id);
        await db.setItemQuantity(o, await p(coca), n);
        await db.payOrder(o);
        return alert
            .onProducts(await db.watchProducts().first)
            .map((e) => e.name)
            .toList();
      }

      expect(await sell(1), isEmpty); // còn 6
      expect(await sell(2), ['Coca']); // còn 4
      expect(await sell(1), ['Coca']); // còn 3: báo lại mỗi lần bán
      await db.addStock(productId: coca, quantity: 1);
      expect(alert.onProducts(await db.watchProducts().first), isEmpty);
      expect(await sell(4), ['Coca']); // hết
      expect((await p(coca)).stockQty, 0);
    },
  );

  test('ca theo thứ trong tuần và ca riêng 1 ngày', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final we = await db.saveShift(
      name: 'Cuối tuần',
      start: '07:00',
      end: '22:00',
      days: '6,7',
    );
    final mon = DateTime(2026, 12, 7); // thứ 2
    final sat = DateTime(2026, 12, 12);
    final s = (await db.watchShifts().first).firstWhere((x) => x.id == we);
    expect(AppDatabase.shiftOnDay(s, mon), false);
    expect(AppDatabase.shiftOnDay(s, sat), true);
    final one = await db.saveShift(
      name: 'Ca riêng',
      start: '14:00',
      end: '18:00',
      days: AppDatabase.oneOffDays(DateTime(2026, 12, 10)),
    );
    final o = (await db.watchShifts().first).firstWhere((x) => x.id == one);
    expect(AppDatabase.isOneOff(o), true);
    expect(AppDatabase.shiftOnDay(o, DateTime(2026, 12, 10)), true);
    expect(AppDatabase.shiftOnDay(o, DateTime(2026, 12, 17)), false);
    final an = await AuthService(db)
        .createStaff(name: 'An', pin: '1111', role: Role.staff);
    await db.registerShift(an.id, one, DateTime(2026, 12, 10));
    // Chép tuần: ca riêng không bị chép sang tuần sau.
    expect(await db.copyWeekSchedule(mon, mon.add(const Duration(days: 7))), 0);
  });

  test('sửa khoản thu chi', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.addExpense(kind: 'chi', category: 'Đá', amount: 30000);
    final now = DateTime.now();
    final from = DateTime(now.year, now.month);
    final to = DateTime(now.year, now.month + 1);
    final e = (await db.watchExpenses(from, to).first).single;
    await db.updateExpense(
      e.id,
      kind: 'chi',
      category: 'Sữa',
      amount: 45000,
      note: 'sửa',
      at: e.at,
    );
    final e2 = (await db.watchExpenses(from, to).first).single;
    expect(e2.category, 'Sữa');
    expect(e2.amount, 45000);
    expect(e2.synced, false);
  });
}
