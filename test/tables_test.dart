import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/data/database.dart';

void main() {
  late AppDatabase db;
  late String staffId;
  late Product coffee;
  late Product coke;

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
    final drinks = (await db.rootCategories()).first;
    final c = await db.saveProduct(
      categoryId: drinks.id,
      name: 'Cà phê',
      price: 20000,
    );
    final k = await db.saveProduct(
      categoryId: drinks.id,
      name: 'Coca',
      price: 15000,
      trackStock: true,
      stockQty: 10,
    );
    coffee = await (db.select(
      db.products,
    )..where((p) => p.id.equals(c))).getSingle();
    coke = await (db.select(
      db.products,
    )..where((p) => p.id.equals(k))).getSingle();
  });
  tearDown(() => db.close());

  Future<Order> order(String id) =>
      (db.select(db.orders)..where((o) => o.id.equals(id))).getSingle();

  test('mở bàn, gọi món, sửa số lượng, tổng bill cập nhật', () async {
    final id = await db.openOrderFor('Bàn 5', staffId);
    expect(await db.openOrderFor('Bàn 5', staffId), id); // mở lại dùng đơn cũ
    await db.addItem(id, coffee);
    await db.addItem(id, coffee);
    await db.addItem(id, coke);
    expect((await order(id)).total, 55000);
    await db.setItemQuantity(id, coffee, 5);
    expect((await order(id)).total, 115000);
    await db.setItemQuantity(id, coke, 0);
    expect((await order(id)).total, 100000);
    expect(await db.watchOrderItems(id).first, hasLength(1));
    expect((await db.watchOpenOrders().first).single.tableLabel, 'Bàn 5');
  });

  test('tính tiền: đơn đóng, trừ kho, bàn trống lại', () async {
    final id = await db.openOrderFor('Bàn 1', staffId);
    await db.setItemQuantity(id, coke, 3);
    await db.payOrder(id, discount: 5000, paymentMethod: 'transfer');
    final o = await order(id);
    expect(o.status, 'paid');
    expect(o.total, 40000);
    expect(o.paidAt, isNotNull);
    final k = await (db.select(
      db.products,
    )..where((p) => p.id.equals(coke.id))).getSingle();
    expect(k.stockQty, 7);
    expect(await db.openOrderAt('Bàn 1'), isNull);
    expect(() => db.payOrder(id), throwsA(anything));
    await db.recomputeStock();
    final k2 = await (db.select(
      db.products,
    )..where((p) => p.id.equals(coke.id))).getSingle();
    expect(k2.stockQty, 7);
  });

  test('đơn trống không tính tiền được', () async {
    final id = await db.openOrderFor('Bàn 2', staffId);
    expect(() => db.payOrder(id), throwsArgumentError);
  });

  test('chuyển bàn trống', () async {
    final id = await db.openOrderFor('Bàn 3', staffId);
    await db.addItem(id, coffee);
    expect(await db.moveOrder(id, 'Bàn 9'), id);
    expect(await db.openOrderAt('Bàn 3'), isNull);
    expect((await db.openOrderAt('Bàn 9'))!.id, id);
  });

  test('gộp bàn: món trùng cộng dồn, đơn cũ hủy', () async {
    final a = await db.openOrderFor('Bàn 1', staffId);
    final b = await db.openOrderFor('Bàn 2', staffId);
    await db.setItemQuantity(a, coffee, 2);
    await db.setItemQuantity(a, coke, 1);
    await db.setItemQuantity(b, coffee, 1);
    final merged = await db.moveOrder(a, 'Bàn 2');
    expect(merged, b);
    expect((await order(a)).status, 'cancelled');
    final items = await db.watchOrderItems(b).first;
    expect(items.firstWhere((i) => i.productId == coffee.id).quantity, 3);
    expect(items.firstWhere((i) => i.productId == coke.id).quantity, 1);
    expect((await order(b)).total, 75000);
    expect(await db.watchOpenOrders().first, hasLength(1));
  });

  test(
    'giảm giá %: tự tính lại khi thêm món; giảm tiền cố định; bỏ giảm',
    () async {
      final id = await db.openOrderFor('Bàn 4', staffId);
      await db.setItemQuantity(id, coffee, 2); // 40.000
      await db.setOrderDiscount(id, percent: 10);
      var o = await db.watchOrder(id).first;
      expect((o!.discount, o.total), (4000, 36000));
      await db.addItem(id, coke); // 55.000
      o = await db.watchOrder(id).first;
      expect((o!.discount, o.total), (5500, 49500));
      await db.setOrderDiscount(id, amount: 5000);
      o = await db.watchOrder(id).first;
      expect((o!.discount, o.total), (5000, 50000));
      expect((await db.orderExtraOf(id))!.discountPercent, 0);
      await db.setOrderDiscount(id);
      o = await db.watchOrder(id).first;
      expect(o!.total, 55000);
    },
  );

  test('số khách, khách hàng; gộp bàn cộng số khách', () async {
    final a = await db.openOrderFor('Bàn 1', staffId);
    await db.setItemQuantity(a, coffee, 1);
    await db.setOrderGuests(a, 2);
    await db.setOrderCustomer(a, ' Chị Hoa ');
    final b = await db.openOrderFor('Bàn 2', staffId);
    await db.setItemQuantity(b, coffee, 1);
    await db.setOrderGuests(b, 3);
    final merged = await db.moveOrder(a, 'Bàn 2');
    expect(merged, b);
    final ex = await db.orderExtraOf(b);
    expect((ex!.guests, ex.customer), (5, 'Chị Hoa'));
  });

  test(
    'hủy đơn lưu lý do + người hủy; đơn hủy trống không hiện trong lịch sử',
    () async {
      final id = await db.openOrderFor('Bàn 3', staffId);
      await db.setItemQuantity(id, coffee, 1);
      await db.cancelOrder(id, reason: 'Khách bỏ về', staffId: staffId);
      final empty = await db.openOrderFor('Bàn 4', staffId);
      await db.cancelOrder(empty);
      final now = DateTime.now();
      final h = await db.salesHistory(
        now.subtract(const Duration(days: 1)),
        now.add(const Duration(days: 1)),
        includeCancelled: true,
      );
      expect(h.length, 1);
      expect(h.single.order.cancelReason, 'Khách bỏ về');
      expect(h.single.cancelledByName, 'An');
    },
  );

  test(
    'bàn có 2 đơn mở (2 máy cùng mở) được gộp lại, chuyển bàn mang theo hết',
    () async {
      final a = await db.openOrderFor('Bàn 1', staffId);
      await db.setItemQuantity(a, coffee, 1);
      // Giả lập đơn thứ 2 của Bàn 1 đồng bộ từ máy khác.
      final b = newId();
      await db
          .into(db.orders)
          .insert(
            OrdersCompanion.insert(
              id: b,
              code: 'X',
              staffId: staffId,
              tableLabel: const Value('Bàn 1'),
              createdAt: Value(DateTime.now().add(const Duration(seconds: 1))),
            ),
          );
      await db.setItemQuantity(b, coke, 2);
      final id = await db.openOrderFor('Bàn 1', staffId);
      expect(id, a);
      await db.moveOrder(id, 'Bàn 9');
      expect(await db.openOrderAt('Bàn 1'), isNull);
      final o = await db.watchOrder(a).first;
      expect((o!.tableLabel, o.subtotal), ('Bàn 9', 50000));
    },
  );

  test('tiền thu theo ngày tách tiền mặt / chuyển khoản', () async {
    final a = await db.openOrderFor('Bàn 1', staffId);
    await db.setItemQuantity(a, coffee, 2);
    await db.payOrder(a, paymentMethod: 'cash');
    final b = await db.openOrderFor('Bàn 2', staffId);
    await db.setItemQuantity(b, coke, 1);
    await db.payOrder(b, paymentMethod: 'transfer');
    final now = DateTime.now();
    final rows = await db.revenueByPeriod(
      now.subtract(const Duration(days: 1)),
      now.add(const Duration(days: 1)),
    );
    expect(rows.length, 1);
    expect((rows[0].cash, rows[0].transfer, rows[0].count), (40000, 15000, 2));
    final m = await db.revenueByPeriod(
      now.subtract(const Duration(days: 1)),
      now.add(const Duration(days: 1)),
      monthly: true,
    );
    expect(m.single.total, 55000);
  });

  test('nhãn mang về không trùng', () async {
    expect(await db.nextTakeawayLabel(), 'Mang về 1');
    await db.openOrderFor('Mang về 1', staffId);
    expect(await db.nextTakeawayLabel(), 'Mang về 2');
  });

  test('lịch sử bán hàng: bàn, giờ, món, số lượng, giá, nhân viên; tuỳ chọn đơn huỷ', () async {
    final a = await db.openOrderFor('Bàn 3', staffId);
    await db.addItem(a, coffee);
    await db.addItem(a, coffee);
    await db.addItem(a, coke);
    await db.payOrder(a, discount: 5000, paymentMethod: 'transfer');
    final b = await db.openOrderFor('Bàn 8', staffId);
    await db.addItem(b, coke);
    await db.cancelOrder(b);
    await db.openOrderFor('Bàn 9', staffId); // đang mở, chưa thu -> không hiện

    final today = dayOnly(DateTime.now());
    final range = (today, today.add(const Duration(days: 1)));
    final h = await db.salesHistory(range.$1, range.$2);
    expect(h, hasLength(1));
    final r = h.single;
    expect(r.order.tableLabel, 'Bàn 3');
    expect(r.staffName, 'An');
    expect(r.order.total, 50000);
    expect(r.order.paymentMethod, 'transfer');
    expect(r.itemCount, 3);
    expect(
      {for (final i in r.items) i.productName: (i.quantity, i.unitPrice)},
      {'Cà phê': (2, 20000), 'Coca': (1, 15000)},
    );

    final all = await db.salesHistory(
      range.$1,
      range.$2,
      includeCancelled: true,
    );
    expect(all.map((e) => e.order.tableLabel).toSet(), {'Bàn 3', 'Bàn 8'});
    expect(all.firstWhere((e) => e.cancelled).order.tableLabel, 'Bàn 8');

    final yesterday = await db.salesHistory(
      today.subtract(const Duration(days: 1)),
      today,
    );
    expect(yesterday, isEmpty);
  });
}
