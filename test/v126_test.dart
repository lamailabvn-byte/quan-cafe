import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/data/ingredient_store.dart';

void main() {
  test(
    'trừ nguyên liệu theo công thức, size, topping; hủy đơn cộng lại',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      final auth = AuthService(db);
      final s = await auth.createStaff(
        name: 'Hoa',
        pin: '5678',
        role: Role.staff,
      );
      final cat = (await db.rootCategories()).first.id;
      final cfs = await db.saveProduct(
        categoryId: cat,
        name: 'Cà phê sữa',
        price: 20000,
        priceM: 22000,
        priceL: 27000,
      );
      final tc = await db.saveProduct(
        categoryId: cat,
        name: 'Trân châu',
        price: 5000,
        isTopping: true,
      );
      final cf = await db.saveIngredient(
        name: 'Cà phê',
        unit: 'ml',
        lowThreshold: 100,
      );
      final milk = await db.saveIngredient(
        name: 'Sữa đặc',
        unit: 'ml',
        lowThreshold: 50,
      );
      final pearl = await db.saveIngredient(name: 'Trân châu', unit: 'gam');
      await db.saveRecipe(cfs, {
        '': [(cf, 40), (milk, 20)],
        'L': [(cf, 60), (milk, 30)],
      });
      await db.saveRecipe(tc, {
        '': [(pearl, 30)],
      });
      await db.addIngredientStock(
        ingredientId: cf,
        quantity: 1000,
        totalCost: 200000,
      );
      await db.addIngredientStock(
        ingredientId: milk,
        quantity: 380,
        totalCost: 38000,
      );
      await db.addIngredientStock(ingredientId: pearl, quantity: 1000);
      // Bàn 5: 2 ly tại chỗ + 1 ly L có trân châu.
      final p = (await db.watchProducts().first).firstWhere((x) => x.id == cfs);
      final top = (await db.watchProducts().first).firstWhere(
        (x) => x.id == tc,
      );
      final o = await db.openOrderFor('Bàn 5', s.id);
      await db.addVariant(o, p, quantity: 2);
      await db.addVariant(o, p, size: 'L', toppings: [top]);
      // M không có công thức riêng -> dùng công thức tại chỗ.
      await db.addVariant(o, p, size: 'M');
      Future<double> stock(String id) async =>
          (await db.allIngredients()).firstWhere((i) => i.id == id).stockQty;
      expect(await stock(cf), 1000); // chưa thu tiền thì chưa trừ
      await db.payOrder(o);
      expect(await stock(cf), 1000 - 40 * 3 - 60);
      expect(await stock(milk), 380 - 20 * 3 - 30);
      expect(await stock(pearl), 1000 - 30);
      // Lời lỗ: giá vốn = cà phê 200đ/ml, sữa 100đ/ml.
      final t = DateTime.now();
      final rows = await db.profitByPeriod(
        DateTime(t.year, t.month, t.day),
        DateTime(t.year, t.month, t.day + 1),
      );
      expect(
        rows.first.stockCost,
        (40 * 200 + 20 * 100) * 3 + 60 * 200 + 30 * 100,
      );
      // Kiểm kho: sữa thực tế còn 250.
      await db.countIngredients({milk: 250});
      expect(await stock(milk), 250);
      // Hủy hóa đơn: trả lại cà phê.
      await db.cancelOrder(o, reason: 'test');
      expect(await stock(cf), 1000);
      // Đơn đã hủy trước lúc kiểm kho không làm đổi số kiểm kho.
      expect(await stock(milk), 250);
      final low = await db.lowIngredients();
      expect(low, isEmpty);
    },
  );

  test('chuyển kho cũ sang nguyên liệu giữ tồn', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final cat = (await db.rootCategories()).first.id;
    final id = await db.saveProduct(
      categoryId: cat,
      name: 'Sting',
      price: 15000,
      unit: 'lon',
      trackStock: true,
      stockQty: 24,
    );
    expect((await db.legacyStockProducts()).length, 1);
    expect(await db.migrateLegacyStock(), 1);
    expect(await db.legacyStockProducts(), isEmpty);
    final ing = (await db.allIngredients()).single;
    expect(ing.name, 'Sting');
    expect(ing.unit, 'lon');
    expect(ing.stockQty, 24);
    expect((await db.recipeOf(id)).single.amount, 1);
    // Nguyên liệu thật thì giữ, nguyên liệu tạo từ món thì xóa 1 lần được.
    final real = await db.saveIngredient(name: 'Sữa đặc', unit: 'hũ');
    expect((await db.ingredientsMadeFromProducts()).single.name, 'Sting');
    expect(await db.deleteIngredientsMadeFromProducts(), 1);
    expect((await db.allIngredients()).single.id, real);
    expect(await db.recipeOf(id), isEmpty);
  });

  test('chủ quán thêm / bỏ đơn vị riêng', () async {
    final db = AppDatabase(NativeDatabase.memory());
    expect(await db.ingredientUnitChoices(), presetIngredientUnits);
    await db.addIngredientUnit('gam');
    await db.addIngredientUnit('ml'); // có sẵn rồi thì bỏ qua
    await db.addIngredientUnit('gói');
    expect(await db.ingredientUnitChoices(), [
      ...presetIngredientUnits,
      'gam',
      'gói',
    ]);
    await db.removeIngredientUnit('gam');
    expect(await db.customIngredientUnits(), ['gói']);
  });
}
