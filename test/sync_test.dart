import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quan_cafe/auth/auth_service.dart';
import 'package:quan_cafe/data/database.dart';
import 'package:quan_cafe/sync/remote.dart';
import 'package:quan_cafe/sync/sync_engine.dart';

/// Server giả lập: giữ bản có updated_at mới hơn, tự ghi server_updated_at tăng dần.
class FakeRemote implements SyncRemote {
  final Map<String, Map<String, Map<String, dynamic>>> tables = {};
  var _clock = DateTime.utc(2026, 1, 1);
  int upsertCalls = 0;

  String _tick() {
    _clock = _clock.add(const Duration(milliseconds: 1));
    return _clock.toIso8601String();
  }

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows) async {
    upsertCalls++;
    final t = tables.putIfAbsent(table, () => {});
    for (final r in rows) {
      // giống khóa ngoại trên server: danh mục cha phải có trước
      if (table == 'categories' && r['parent_id'] != null) {
        expect(
          t.containsKey(r['parent_id']),
          isTrue,
          reason: 'cha phải được đẩy trước',
        );
      }
      final old = t[r['id']];
      if (old != null &&
          DateTime.parse(r['updated_at'])
              .isBefore(DateTime.parse(old['updated_at']))) {
        continue;
      }
      t[r['id']] = {...r, 'server_updated_at': _tick()};
    }
  }

  @override
  Future<List<Map<String, dynamic>>> fetchChanges(
    String table,
    String shopId,
    String? since,
    int limit,
  ) async {
    final rows =
        (tables[table]?.values ?? const <Map<String, dynamic>>[])
            .where((r) => r['shop_id'] == shopId)
            .where(
              (r) =>
                  since == null ||
                  (r['server_updated_at'] as String).compareTo(since) >= 0,
            )
            .toList()
          ..sort(
            (a, b) => (a['server_updated_at'] as String).compareTo(
              b['server_updated_at'],
            ),
          );
    return rows.take(limit).map((r) => {...r}).toList();
  }
}

void main() {
  late FakeRemote server;
  late AppDatabase a;
  late AppDatabase b;
  const shop = 'shop-1';

  setUp(() {
    server = FakeRemote();
    a = AppDatabase(NativeDatabase.memory());
    b = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  Future<Product> product(AppDatabase db, String name) async =>
      (await (db.select(
        db.products,
      )..where((p) => p.name.equals(name))).getSingle());

  test('máy A tạo dữ liệu, máy B kéo về và đăng nhập được', () async {
    final authA = AuthService(a);
    final owner = await authA.createStaff(
      name: 'Lâm',
      pin: '1234',
      role: Role.owner,
    );
    final drinks = (await a.rootCategories()).first;
    final coffee = await a.addCategory('Cà phê', parentId: drinks.id);
    await a.addCategory('Pha máy', parentId: coffee);
    await a.saveProduct(categoryId: coffee, name: 'Cà phê sữa', price: 25000);

    final r1 = await SyncEngine(a, server, shop).run();
    expect(r1.pushed, greaterThan(5));
    expect(
      await a.customSelect('SELECT * FROM products WHERE synced = 0').get(),
      isEmpty,
    );

    await SyncEngine(b, server, shop).run();
    expect((await product(b, 'Cà phê sữa')).price, 25000);
    expect(await b.hasOwner(), isTrue);
    expect(await AuthService(b).login(owner.id, '1234'), isTrue);
    // B không bị trùng mục Cha / ca mặc định
    expect((await b.rootCategories()).map((c) => c.name), [
      'Đồ uống',
      'Cơm',
      'Đồ ăn vặt',
    ]);
    expect(await b.watchShifts().first, hasLength(3));
    expect(
      (await b.watchCategories().first).where((c) => c.name == 'Pha máy'),
      hasLength(1),
    );
    await SyncEngine(b, server, shop).run();
    expect(server.tables['categories']!.length, 5);
  });

  test('2 máy cùng bán: tồn kho cộng dồn đúng, không bị ghi đè', () async {
    final owner = await AuthService(a)
        .createStaff(name: 'Lâm', pin: '1234', role: Role.owner);
    final snacks = (await a.rootCategories())[2];
    final pid = await a.saveProduct(
      categoryId: snacks.id,
      name: 'Snack',
      price: 10000,
      trackStock: true,
      stockQty: 20,
    );
    await SyncEngine(a, server, shop).run();
    await SyncEngine(b, server, shop).run();
    expect((await product(b, 'Snack')).stockQty, 20);

    await a.checkout(
      staffId: owner.id,
      lines: [
        CheckoutLine(
          productId: pid,
          name: 'Snack',
          unitPrice: 10000,
          quantity: 3,
        ),
      ],
    );
    await b.checkout(
      staffId: owner.id,
      lines: [
        CheckoutLine(
          productId: pid,
          name: 'Snack',
          unitPrice: 10000,
          quantity: 5,
        ),
      ],
    );
    await b.addStock(productId: pid, quantity: 10);

    await SyncEngine(a, server, shop).run();
    await SyncEngine(b, server, shop).run();
    await SyncEngine(a, server, shop).run();

    expect((await product(a, 'Snack')).stockQty, 22); // 20 - 3 - 5 + 10
    expect((await product(b, 'Snack')).stockQty, 22);
    expect(await a.select(a.orders).get(), hasLength(2));
  });

  test('sửa cùng một món: bản sửa sau thắng', () async {
    final drinks = (await a.rootCategories()).first;
    final pid = await a.saveProduct(
      categoryId: drinks.id,
      name: 'Trà',
      price: 15000,
    );
    await SyncEngine(a, server, shop).run();
    await SyncEngine(b, server, shop).run();

    await a.saveProduct(
      id: pid,
      categoryId: drinks.id,
      name: 'Trà',
      price: 18000,
    );
    await Future.delayed(
      const Duration(milliseconds: 1100),
    ); // updated_at lưu theo giây
    await b.saveProduct(
      id: pid,
      categoryId: drinks.id,
      name: 'Trà',
      price: 20000,
    );

    await SyncEngine(b, server, shop).run();
    await SyncEngine(a, server, shop).run();
    await SyncEngine(b, server, shop).run();
    expect((await product(a, 'Trà')).price, 20000);
    expect((await product(b, 'Trà')).price, 20000);
  });

  test('đồng bộ lại khi không có gì mới thì không đẩy gì', () async {
    await SyncEngine(a, server, shop).run();
    final calls = server.upsertCalls;
    final r = await SyncEngine(a, server, shop).run();
    expect(r.pushed, 0);
    expect(server.upsertCalls, calls);
  });

  test('quán khác không thấy dữ liệu', () async {
    await SyncEngine(a, server, shop).run();
    final c = AppDatabase(NativeDatabase.memory());
    final r = await SyncEngine(c, server, 'shop-2').run();
    expect(
      r.pulled,
      3 + 3,
    ); // chỉ thấy dữ liệu mặc định của chính nó vừa đẩy lên
    await c.close();
  });

  test(
    'đồng bộ nhanh: ghi thẳng dòng realtime, chỉ kéo bảng vừa đổi',
    () async {
      final auth = AuthService(a);
      final chu = await auth.createStaff(
        name: 'Chủ',
        pin: '1234',
        role: Role.owner,
      );
      await SyncEngine(a, server, shop).run();
      await SyncEngine(b, server, shop).run();
      // Máy A mở bàn, gọi món, chỉ đẩy lên.
      final cat = (await a.rootCategories()).first;
      final pid = await a.saveProduct(
        categoryId: cat.id,
        name: 'Bạc xỉu',
        price: 25000,
      );
      final p = await (a.select(
        a.products,
      )..where((t) => t.id.equals(pid))).getSingle();
      final o = await a.openOrderFor('Bàn 4', chu.id);
      await a.addVariant(o, p);
      final calls = server.upsertCalls;
      final r = await SyncEngine(a, server, shop).run(pushOnly: true);
      expect(r.pushed, greaterThan(0));
      expect(r.pulled, 0);
      expect(server.upsertCalls, greaterThan(calls));
      // Máy B nhận realtime: ghi thẳng đơn (chưa có món nên món sẽ lỗi khóa ngoại -> false).
      final eng = SyncEngine(b, server, shop);
      final item = server.tables['order_items']!.values.first;
      expect(await eng.applyRow('order_items', {...item}), isFalse);
      final ord = server.tables['orders']![o]!;
      expect(await eng.applyRow('orders', {...ord}), isTrue);
      expect((await b.watchOpenOrders().first).single.tableLabel, 'Bàn 4');
      expect(
        await eng.applyRow('orders', {...ord, 'shop_id': 'khac'}),
        isFalse,
      );
      // Kéo riêng vài bảng thì món về đủ.
      await eng.run(pullOnly: {'products', 'orders', 'order_items'});
      expect(await b.watchOrderItems(o).first, hasLength(1));
    },
  );
}
