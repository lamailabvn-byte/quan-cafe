import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/printing/escpos.dart';
import 'package:quan_cafe/printing/money.dart';
import 'package:quan_cafe/sales/cart.dart';

void main() {
  late AppDatabase db;
  late String staffId;
  late String drinksId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    staffId = newId();
    await db
        .into(db.staff)
        .insert(
          StaffCompanion.insert(
            id: staffId,
            name: 'An',
            role: 'staff',
            pinHash: 'x',
          ),
        );
    drinksId = (await db.rootCategories()).first.id;
  });
  tearDown(() => db.close());

  test('định dạng tiền', () {
    expect(formatMoney(0), '0');
    expect(formatMoney(25000), '25.000');
    expect(formatMoney(1250000), '1.250.000');
  });

  test('bỏ dấu tiếng Việt', () {
    expect(
      removeDiacritics('Cà phê sữa đá ĐẶC BIỆT'),
      'Ca phe sua da DAC BIET',
    );
  });

  test('danh mục con cháu', () async {
    final coffee = await db.addCategory('Cà phê', parentId: drinksId);
    final hot = await db.addCategory('Nóng', parentId: coffee);
    final all = await db.watchCategories().first;
    expect(descendantIds(drinksId, all), {drinksId, coffee, hot});
  });

  test('không xóa được danh mục còn món', () async {
    final sub = await db.addCategory('Trà', parentId: drinksId);
    await db.saveProduct(categoryId: sub, name: 'Trà đào', price: 30000);
    expect(await db.deleteCategory(sub), isNotNull);
    expect(await db.deleteCategory(drinksId), isNotNull);
  });

  test(
    'thanh toán: ghi đơn, trừ kho món có theo dõi, mã đơn tăng dần',
    () async {
      final coffee = await db.saveProduct(
        categoryId: drinksId,
        name: 'Cà phê sữa',
        price: 25000,
      );
      final coke = await db.saveProduct(
        categoryId: drinksId,
        name: 'Coca',
        price: 15000,
        trackStock: true,
        stockQty: 10,
      );

      final id1 = await db.checkout(
        staffId: staffId,
        tableLabel: 'Bàn 3',
        discount: 5000,
        lines: [
          CheckoutLine(
            productId: coffee,
            name: 'Cà phê sữa',
            unitPrice: 25000,
            quantity: 2,
          ),
          CheckoutLine(
            productId: coke,
            name: 'Coca',
            unitPrice: 15000,
            quantity: 3,
          ),
        ],
      );
      final (o, items) = await db.orderWithItems(id1);
      expect(o.subtotal, 95000);
      expect(o.total, 90000);
      expect(o.status, 'paid');
      expect(o.tableLabel, 'Bàn 3');
      expect(items, hasLength(2));
      expect(o.code, endsWith('-0001'));

      final cokeRow = await (db.select(
        db.products,
      )..where((p) => p.id.equals(coke))).getSingle();
      expect(cokeRow.stockQty, 7);
      final coffeeRow = await (db.select(
        db.products,
      )..where((p) => p.id.equals(coffee))).getSingle();
      expect(coffeeRow.stockQty, 0);

      final id2 = await db.checkout(
        staffId: staffId,
        lines: [
          CheckoutLine(
            productId: coke,
            name: 'Coca',
            unitPrice: 15000,
            quantity: 5,
          ),
        ],
      );
      expect((await db.orderWithItems(id2)).$1.code, endsWith('-0002'));
      expect((await db.lowStockProducts()).single.id, coke); // còn 2 <= 5
    },
  );

  test('giảm giá không vượt quá tạm tính', () async {
    final p = await db.saveProduct(
      categoryId: drinksId,
      name: 'Bạc xỉu',
      price: 20000,
    );
    final id = await db.checkout(
      staffId: staffId,
      discount: 999999,
      lines: [
        CheckoutLine(
          productId: p,
          name: 'Bạc xỉu',
          unitPrice: 20000,
          quantity: 1,
        ),
      ],
    );
    expect((await db.orderWithItems(id)).$1.total, 0);
  });

  test('đơn rỗng bị từ chối', () {
    expect(() => db.checkout(staffId: staffId, lines: []), throwsArgumentError);
  });

  test('hóa đơn ESC/POS chứa đủ thông tin, không còn dấu', () async {
    final p = await db.saveProduct(
      categoryId: drinksId,
      name: 'Cà phê sữa đá',
      price: 25000,
    );
    final id = await db.checkout(
      staffId: staffId,
      tableLabel: 'Bàn 1',
      lines: [
        CheckoutLine(
          productId: p,
          name: 'Cà phê sữa đá',
          unitPrice: 25000,
          quantity: 2,
        ),
      ],
    );
    final (o, items) = await db.orderWithItems(id);
    final bytes = buildReceipt(
      shop: const ShopInfo(name: 'Quán Lâm', openDrawer: true),
      order: o,
      items: items,
      staffName: 'An',
    );
    expect(bytes.every((b) => b < 256), isTrue);
    final text = latin1.decode(bytes);
    expect(text, contains('Quan Lam'));
    expect(text, contains('PHIEU TINH TIEN'));
    expect(text, contains('Ca phe sua da'));
    expect(text, contains('50.000'));
    expect(text, contains('Ban: Ban 1'));
    expect(bytes.sublist(0, 2), [0x1B, 0x40]);
    expect(
      text,
      contains(String.fromCharCodes([0x1D, 0x56, 0x42])),
    ); // lệnh cắt
    expect(
      text,
      endsWith(String.fromCharCodes([0x1B, 0x70, 0x00, 0x19, 0xFA])),
    ); // mở két
  });

  test('dòng hóa đơn vừa khổ giấy', () {
    final p = EscPos(columns: 32);
    p.row('Cà phê', '25.000');
    final line = latin1.decode(p.bytes.sublist(2)).split('\n').first;
    expect(line.length, 32);
    expect(line, startsWith('Ca phe'));
    expect(line, endsWith('25.000'));
  });

  test('giỏ hàng cộng dồn, sửa số lượng, xóa', () async {
    final pid = await db.saveProduct(
      categoryId: drinksId,
      name: 'Trà sữa',
      price: 30000,
    );
    final prod = await (db.select(
      db.products,
    )..where((t) => t.id.equals(pid))).getSingle();
    final cart = Cart()
      ..add(prod)
      ..add(prod);
    expect(cart.itemCount, 2);
    expect(cart.subtotal, 60000);
    cart.setDiscount(10000);
    expect(cart.total, 50000);
    cart.setQuantity(pid, 0);
    expect(cart.isEmpty, isTrue);
  });
}
