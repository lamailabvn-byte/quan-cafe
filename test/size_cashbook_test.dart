import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/printing/escpos.dart';

void main() {
  test('size M/L mang về + topping: giá, tên, gộp dòng, đổi topping', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final an = await AuthService(db)
        .createStaff(name: 'An', pin: '1111', role: Role.staff);
    final cat = (await db.rootCategories()).first;
    Future<Product> prod(String id) =>
        (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();
    final tra = await prod(
      await db.saveProduct(
        categoryId: cat.id,
        name: 'Trà sữa',
        price: 20000,
        priceM: 25000,
        priceL: 30000,
      ),
    );
    final tc = await prod(
      await db.saveProduct(
        categoryId: cat.id,
        name: 'Trân châu',
        price: 5000,
        isTopping: true,
      ),
    );
    final th = await prod(
      await db.saveProduct(
        categoryId: cat.id,
        name: 'Thạch',
        price: 4000,
        isTopping: true,
      ),
    );
    // Topping không hiện trong thực đơn bán.
    final forSale = await db.watchProducts(forSale: true).first;
    expect(forSale.map((p) => p.name), isNot(contains('Trân châu')));
    expect((await db.toppings()).length, 2);

    final o = await db.openOrderFor('Mang về 1', an.id);
    await db.addVariant(o, tra, size: 'L', toppings: [tc, th], quantity: 2);
    await db.addVariant(o, tra, size: 'L', toppings: [th, tc]); // cùng loại
    await db.addVariant(o, tra, size: 'M');
    await db.addItem(o, tra); // giá tại chỗ
    var (order, items) = await db.orderWithItems(o);
    expect(items.length, 3);
    final l = items.firstWhere((i) => i.productName.contains('(L)'));
    expect(l.productName, 'Trà sữa (L) + Thạch, Trân châu');
    expect(l.unitPrice, 39000);
    expect(l.quantity, 3);
    final m = items.firstWhere((i) => i.productName.contains('(M)'));
    expect(m.unitPrice, 25000);
    final plain = items.firstWhere((i) => i.variant == null);
    expect(plain.unitPrice, 20000);
    expect(order.total, 39000 * 3 + 25000 + 20000);

    // Thêm topping cho ly tại chỗ, bớt topping ly L.
    await db.setLineToppings(plain.id, [tc]);
    await db.setLineToppings(l.id, [th]);
    await db.setLineQuantity(m.id, 0);
    (order, items) = await db.orderWithItems(o);
    items = items.where((i) => !i.deleted).toList();
    expect(items.length, 2);
    expect(
      items.firstWhere((i) => i.id == plain.id).productName,
      'Trà sữa + Trân châu',
    );
    expect(items.firstWhere((i) => i.id == l.id).unitPrice, 34000);
    expect(order.total, 25000 + 34000 * 3);
    expect((await db.lineToppings(items.first)).isNotEmpty, true);

    // In bill có tên size + topping.
    final bill = String.fromCharCodes(
      buildReceipt(shop: const ShopInfo(), order: order, items: items),
    );
    expect(bill, contains('Tra sua (L) + Thach'));
  });

  test(
    'sổ thu chi: lời lỗ = doanh thu + thu khác - chi - giá vốn món đã bán',
    () async {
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
      final o = await db.openOrderFor('Bàn 1', an.id);
      await db.setItemQuantity(o, p, 10);
      await db.payOrder(o);
      await db.addExpense(kind: 'chi', category: 'Đá', amount: 30000);
      await db.addExpense(kind: 'chi', category: 'Điện', amount: 50000);
      await db.addExpense(kind: 'thu', category: 'Bán ve chai', amount: 10000);
      await db.addStock(productId: pid, quantity: 2, unitCost: 15000);
      final now = DateTime.now();
      final from = DateTime(now.year, now.month);
      final to = DateTime(now.year, now.month + 1);
      final rows = await db.profitByPeriod(from, to);
      expect(rows.length, 1);
      final r = rows.single;
      expect(r.revenue, 200000);
      expect(r.otherIncome, 10000);
      expect(r.expense, 80000);
      expect(r.stockCost, 150000); // 10 ly × 15.000 giá vốn
      expect(r.profit, -20000);
      final list = await db.watchExpenses(from, to).first;
      await db.deleteExpense(list.firstWhere((e) => e.category == 'Điện').id);
      expect(
        (await db.profitByPeriod(from, to, monthly: true)).single.profit,
        30000,
      );
      expect(Permission.cashBook.label, contains('thu chi'));
      expect(
        AuthService.defaultPermissions('owner'),
        contains(Permission.cashBook),
      );
      expect(
        AuthService.defaultPermissions('staff'),
        isNot(contains(Permission.cashBook)),
      );
    },
  );
}
