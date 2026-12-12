import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/alerts/stock_alert.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/data/ingredient_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('báo mỗi món 1 lần, nhập thêm rồi hết lại thì báo lại', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final alert = StockAlert(db)..enabled = false; // không phát loa trong test
    final cat = (await db.rootCategories()).first;
    final pid = await db.saveProduct(
      categoryId: cat.id,
      name: 'Coca',
      price: 15000,
      unit: 'lon',
      trackStock: true,
      stockQty: 3,
      lowStockThreshold: 5,
    );
    await db.migrateLegacyStock();
    final ing = (await db.allIngredients()).single;
    expect(await alert.checkNow(), ['Sắp hết Coca, còn 3 lon']);
    expect(await alert.checkNow(), isEmpty);
    await db.addIngredientStock(ingredientId: ing.id, quantity: 20);
    expect(await alert.checkNow(), isEmpty);
    final staff = newId();
    await db
        .into(db.staff)
        .insert(
          StaffCompanion.insert(
            id: staff,
            name: 'A',
            role: 'staff',
            pinHash: 'x',
          ),
        );
    final o = await db.openOrderFor('Bàn 1', staff);
    final p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    await db.setItemQuantity(o, p, 23);
    await db.payOrder(o);
    expect(await alert.checkNow(), ['Đã hết Coca']);
    await db.close();
  });

  test('đọc thanh toán: chỉ đơn mới, đọc số tiền gọn', () async {
    expect(StockAlert.speakMoney(85000), '85 nghìn');
    expect(StockAlert.speakMoney(1250000), '1 triệu 250 nghìn');
    expect(StockAlert.speakMoney(85500), '85 nghìn 500 đồng');
    expect(
      StockAlert.paidPhrase('Bàn 5', 85000),
      'Bàn 5 đã thanh toán 85 nghìn',
    );
    expect(
      StockAlert.paidPhrase(null, 30000),
      'Đơn mang về đã thanh toán 30 nghìn',
    );
    final db = AppDatabase(NativeDatabase.memory());
    final alert = StockAlert(db)..payVoice = false;
    final staff = newId();
    await db
        .into(db.staff)
        .insert(
          StaffCompanion.insert(
            id: staff,
            name: 'A',
            role: 'staff',
            pinHash: 'x',
          ),
        );
    final since = DateTime.now().subtract(const Duration(seconds: 2));
    expect(alert.onPaidOrders(await db.watchRecentPaid(since).first), isEmpty);
    final cat = (await db.rootCategories()).first;
    final pid = await db.saveProduct(
      categoryId: cat.id,
      name: 'Bạc xỉu',
      price: 25000,
    );
    final p = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    final o = await db.openOrderFor('Bàn 5', staff);
    await db.setItemQuantity(o, p, 2);
    await db.payOrder(o);
    expect(alert.onPaidOrders(await db.watchRecentPaid(since).first), [
      'Bàn 5 đã thanh toán 50 nghìn',
    ]);
    expect(alert.onPaidOrders(await db.watchRecentPaid(since).first), isEmpty);
    await db.close();
  });

  test('link đọc giọng Việt qua mạng', () {
    final u = StockAlert.onlineVoiceUrl('Chú ý. Coca đã hết hàng.');
    expect(u, startsWith('https://translate.googleapis.com/translate_tts'));
    expect(u, contains('tl=vi'));
    expect(Uri.parse(u).queryParameters['q'], 'Chú ý. Coca đã hết hàng.');
  });
}
