import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/alerts/stock_alert.dart';
import 'package:quan_cafe/data/database.dart';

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
    );
    expect(await alert.checkNow(), ['Coca sắp hết hàng, còn 3 lon']);
    expect(await alert.checkNow(), isEmpty);
    await db.addStock(productId: pid, quantity: 20);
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
    expect(await alert.checkNow(), ['Coca đã hết hàng']);
    await db.close();
  });

  test('link đọc giọng Việt qua mạng', () {
    final u = StockAlert.onlineVoiceUrl('Chú ý. Coca đã hết hàng.');
    expect(u, startsWith('https://translate.googleapis.com/translate_tts'));
    expect(u, contains('tl=vi'));
    expect(Uri.parse(u).queryParameters['q'], 'Chú ý. Coca đã hết hàng.');
  });
}
